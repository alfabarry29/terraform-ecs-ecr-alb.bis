"""Run python3 tests/iam_module.py after readonly provider installation.

Compare native mocked create plans to the approved Git tree. Only hashes,
addresses and classifications are reported. Never reads deployed state.
"""
import argparse
from copy import deepcopy
import hashlib
import io
import json
from pathlib import Path
import re
import subprocess
import tarfile
import tempfile
from graphlib import TopologicalSorter

import security_policy as sp

BASE = "f2ce042d6886164f1eafe0ab3d99f154f0b9694a"
TREE = "19f917c244bc4cdb1dfd6822d687974fd6ca81d5"
ROLE = "aws_iam_role.ecs_task_execution_role"
POLICY = "aws_iam_policy.execution"
ATTACH = "aws_iam_role_policy_attachment.ecs_task_execution_role_policy"
SECRET = "aws_iam_policy.ecs_task_secrets_policy"
GRANT = "aws_iam_role_policy_attachment.ecs_task_secrets_attach"
MOVES = {key: "module.iam." + key for key in (ROLE, POLICY, ATTACH, SECRET, GRANT)}
NETWORK = (
    "aws_vpc.app",
    "aws_internet_gateway.app",
    "aws_subnet.public",
    "aws_route_table.public",
    "aws_route_table_association.public",
    "aws_subnet.private",
    "aws_route_table.private",
    "aws_route_table_association.private",
    "aws_route.public",
    "aws_eip.nat",
    "aws_nat_gateway.app",
    "aws_route.nat",
    "aws_vpc_endpoint.interface",
    "aws_vpc_endpoint.s3",
    "aws_security_group.alb_sg",
    "aws_security_group.app_task_sg",
    "aws_security_group.endpoint",
    "aws_vpc_security_group_ingress_rule.http",
    "aws_vpc_security_group_egress_rule.backend",
    "aws_vpc_security_group_ingress_rule.allow_alb_to_tasks",
    "aws_vpc_security_group_ingress_rule.endpoint",
    "aws_vpc_security_group_egress_rule.https",
    "aws_vpc_security_group_egress_rule.s3",
    "aws_vpc_security_group_ingress_rule.https",
)
NETWORK_DATA = (
    "data.aws_availability_zones.regional",
    "data.aws_internet_gateway.existing",
    "data.aws_nat_gateway.existing",
    "data.aws_route_table.effective",
    "data.aws_route_tables.blackhole",
    "data.aws_route_tables.edge",
    "data.aws_route_tables.explicit",
    "data.aws_route_tables.unsupported",
    "data.aws_subnet.selected",
    "data.aws_vpc.existing",
)
MOVES.update({key: "module.networking." + key for key in NETWORK})
EDGE = ('aws_lb.app_alb', 'aws_lb_target_group.app_tg', 'aws_lb_listener.app_listener', 'aws_lb_listener.https')
MOVES.update({key: "module.edge." + key for key in EDGE})
ECS = ("aws_ecs_cluster.app_cluster", "aws_ecs_task_definition.app_task", "aws_ecs_service.app_service")
MOVES.update({key: "module.ecs." + key for key in ECS})
MOVES["aws_ecr_repository.app_repo"] = "module.ecr.aws_ecr_repository.app_repo"
MOVES["aws_cloudwatch_log_group.ecs_log_group"] = "module.cloudwatch.aws_cloudwatch_log_group.ecs_log_group"
RENAMES = {**MOVES, **{key: "module.networking." + key for key in NETWORK_DATA}}

# stage, secret decision, KMS, outbound, architecture, certificate
CASES = [
    ("dev", "disabled", False, "single_nat", "X86_64", "disabled"),
    ("dev", "optional", False, "endpoints", "ARM64", "existing"),
    ("staging", "required", False, "nat_per_az", "X86_64", "managed"),
    ("prod", "disabled", False, "existing", "ARM64", "existing_alias"),
    ("prod", "required", False, "endpoints", "X86_64", "existing"),
    ("prod", "required", True, "endpoints", "ARM64", "managed_alias"),
    ("test", "optional", True, "single_nat", "X86_64", "disabled"),
]


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def rejected(fn, outcome, message):
    try:
        fn()
    except outcome as error:
        require(str(error) == message, f"unexpected diagnostic: {error}")
        return outcome.__name__ + " " + message
    raise AssertionError("undetected: " + message)


def baseline(repo, folder, env):
    def git(*args):
        return subprocess.check_output(["git", *args], cwd=repo)

    require(git("rev-parse", BASE + "^{tree}").decode().strip() == TREE, "baseline tree")
    with tarfile.open(fileobj=io.BytesIO(git("archive", BASE))) as archive:
        archive.extractall(folder, filter="data")
    # Use the same two-platform checksums in the temporary historical fixture.
    lock = folder / ".terraform.lock.hcl"
    require(hashlib.sha256(lock.read_bytes()).hexdigest() ==
            "fc33c42f71187fb5a8089bdb614413448af12f30f3cf4dab5e396d3e2107e78b",
            "historical provider lock")
    qualified = (sp.ROOT / lock.name).read_bytes()
    require(hashlib.sha256(qualified).hexdigest() ==
            "fd8343a7123841ce108603e12245a4c522c54226f82046cc068affcd96f8c1fa",
            "reviewed darwin_arm64 and linux_amd64 provider lock")
    lock.write_bytes(qualified)
    sp.execute(folder, env, "init", "-backend=false", "-input=false", "-lockfile=readonly",
               "-plugin-dir=" + str(sp.ROOT / ".terraform/providers"))


def verify_moves(pairs):
    require(len(set(b for _, b in pairs)) == len(pairs), "duplicate move destination")
    require(len(pairs) == len(MOVES) and dict(pairs) == MOVES, "missing or incorrect move")


def graph(dot):
    nodes = set(re.findall(r'"([^"]+)" \[label=', dot))
    edges = set(re.findall(r'"([^"]+)" -> "([^"]+)"', dot))
    sorter = TopologicalSorter()
    for a, b in edges:
        sorter.add(a, b)
    list(sorter.static_order())
    return nodes, edges


def verify_addresses(before, after):
    require(len(before) == 45 and {MOVES.get(k, k) for k in before} == after, "address drift")


def paths(nodes, edges):
    deps = {node: set() for node in nodes}
    for a, b in edges:
        deps[a].add(b)
    for node in TopologicalSorter(deps).static_order():
        for parent in list(deps[node]):
            deps[node].update(deps[parent])
    return {(node, parent) for node in deps for parent in deps[node]}


def migration(old, new, old_env, env):
    text = "\n".join(p.read_text() for p in new.rglob("*.tf"))
    pairs = re.findall(r'moved\s*\{\s*from\s*=\s*(\S+)\s+to\s*=\s*(\S+)\s*\}', text)
    verify_moves(pairs)
    require(len(re.findall(r'(?m)^\s*moved\s*\{', text)) == len(MOVES) == 38, "extra move")
    tests = [
        rejected(lambda: verify_moves(pairs[:-1]), AssertionError, "missing or incorrect move"),
        rejected(lambda: verify_moves(pairs + pairs[:1]), AssertionError, "duplicate move destination"),
    ]
    original, edges = graph(sp.execute(old, old_env, "graph"))
    current, actual = graph(sp.execute(new, env, "graph"))
    before = {x for x in original if not x.startswith("data.") and ".data." not in x}
    after = {x for x in current if not x.startswith("data.") and ".data." not in x}
    verify_addresses(before, after)
    tests.append(rejected(lambda: verify_addresses(before, after - {MOVES["aws_lb.app_alb"]}),
                          AssertionError, "address drift"))
    require({RENAMES.get(x, x) for x in original} == current, "data source drift")
    prior = {(RENAMES.get(a, a), RENAMES.get(b, b)) for a, b in paths(original, edges)}
    approved = {(MOVES[lb], "module.networking.aws_vpc_security_group_ingress_rule.https")
                for lb in ("aws_lb.app_alb", "aws_lb_listener.https")}
    # CloudWatch and ECR key validation bind to the workload account.
    # The publication helper also consumes the validated ECR key.
    identity_paths = {
        ("module.cloudwatch.aws_cloudwatch_log_group.ecs_log_group", "data.aws_caller_identity.current"),
        ("module.ecr.aws_ecr_repository.app_repo", "data.aws_caller_identity.current"),
        ("null_resource.frontend_image", "data.aws_caller_identity.current"),
    }
    approved |= identity_paths

    def verify_paths(observed):
        require(observed == prior | approved and not prior & approved, "dependency drift")

    observed = paths(current, actual)
    verify_paths(observed)
    for pair in sorted(identity_paths):
        tests.append(rejected(lambda: verify_paths(observed - {pair}), AssertionError, "dependency drift"))
    unexpected = ("null_resource.frontend_image", "data.aws_caller_identity.unreviewed")
    tests.append(rejected(lambda: verify_paths(observed | {unexpected}), AssertionError, "dependency drift"))
    for filename in ("network.tf", "network_existing.tf", "network_security.tf", "review.tf"):
        expected = (old / filename).read_text()
        if filename == "review.tf":
            expected = expected.removeprefix((new / filename).read_text()).lstrip("\n")
            expected = expected.replace("module.review_context.", "var.review_context.")
        expected = expected.replace("data.aws_caller_identity.current.account_id", "var.account_id")
        if filename == "network_security.tf":
            # PR 19 added only these descriptions. Compare the entire resulting file.
            descriptions = {
                ("ingress", "http"): "Public HTTP to the ALB for redirect or training",
                ("egress", "backend"): "HTTP from the ALB to application tasks",
                ("ingress", "endpoint"): "HTTPS from application tasks to interface endpoints",
                ("egress", "https"): "Task HTTPS to interface endpoints or configured external destinations",
                ("egress", "s3"): "Task HTTPS to S3 via the gateway endpoint",
                ("ingress", "https"): "Public HTTPS to the ALB",
            }
            for (direction, rule_name), note in descriptions.items():
                anchor = f'resource "aws_vpc_security_group_{direction}_rule" "{rule_name}" {{\n'
                require(expected.count(anchor) == 1, "missing or duplicate network rule")
                column = expected.split(anchor, 1)[1].splitlines()[0].index("=")
                line = "  description".ljust(column) + f'= "{note}"\n'
                expected = expected.replace(anchor, anchor + line, 1)
        require(expected == (new / "modules/networking" / filename).read_text(), "network drift " + filename)
    for attachment, policy in ((ATTACH, POLICY), (GRANT, SECRET)):
        require((MOVES[attachment], MOVES[ROLE]) in actual and (MOVES[attachment], MOVES[policy]) in actual
                and ("module.ecs.aws_ecs_service.app_service", MOVES[attachment]) in actual, "attachment readiness")
    for name in ("delivery.tf", "locals.tf", "network_inputs.tf",
                 "tls.tf", "security.tf", ".terraform.lock.hcl",
                 "versions.tf", "providers.tf", "variables.tf", "scripts", "frontend", "modules/review_context"):
        path = old / name
        for f in path.rglob("*") if path.is_dir() else [path]:
            if f.is_file():
                expected_bytes = f.read_bytes()
                if name == "tls.tf":
                    original_tls = expected_bytes.decode()
                    start = original_tls.index('resource "aws_lb_listener" "https" {')
                    end = original_tls.index('\n}', start) + 2
                    revised = original_tls[:start].rstrip() + "\n\n" + original_tls[end:].lstrip()
                    revised = revised.replace("aws_lb.app_alb.dns_name", "module.edge.dns_name").replace("aws_lb.app_alb.zone_id", "module.edge.zone_id")
                    revised = revised.replace("aws_ecs_service.app_service", "module.ecs")
                    expected_bytes = revised.encode()
                if name == "delivery.tf":
                    # Only the singleton repository URL reference moved into module.ecr.
                    old_url = b"aws_ecr_repository.app_repo.repository_url"
                    require(expected_bytes.count(old_url) == 1, "unexpected delivery URL reference count")
                    expected_bytes = expected_bytes.replace(old_url, b"module.ecr.repository_url", 1)
                # Pin both sides of the reviewed release and ECR key wiring changes.
                reviewed = {
                    "scripts/release.py": (
                        "cd9e1097e1e23d418bdaac7e1782520954f312825c510e06ff02af6bcd1d92dd",
                        "0e97366bffc5837a7c273fdd510c35c7742af1f8769e3a14419bcb762241ac36",
                    ),
                    "delivery.tf": (
                        "30edbd31a5cee30f594bd31ce316408569dcf57376b5071c1a518b31a44c72c0",
                        "68011f1fc85ffd7a519626929d2f482c12f126e8923353058b0f1a88c826b8d5",
                    ),
                }
                relative = f.relative_to(old)
                if relative.as_posix() in reviewed:
                    prior_hash, current_hash = reviewed[relative.as_posix()]
                    require(hashlib.sha256(expected_bytes).hexdigest() == prior_hash, "historical " + str(relative))
                    require(hashlib.sha256((new / relative).read_bytes()).hexdigest() == current_hash, "protected " + str(relative))
                    continue
                if name == "versions.tf":
                    # Phase 7.2 raised the root CLI minimum for native S3 locking.
                    old_cli = b'required_version = ">= 1.6.0"'
                    new_cli = b'required_version = ">= 1.10.0"'
                    require(expected_bytes.count(old_cli) == 1, "unexpected historical CLI constraint")
                    expected_bytes = expected_bytes.replace(old_cli, new_cli, 1)
                require(expected_bytes == (new / f.relative_to(old)).read_bytes(), "protected file " + name)
    return dict(addresses={k: MOVES.get(k, k) for k in sorted(before)}, edges=len(edges),
                vertices=len(current), controls=tests)


def mock(folder, env, case, original):
    stage, decision, kms, mode, arch, cert = case
    secret = decision != "disabled"
    sp.fixture(folder, mode, secret, stage, arch, kms, cert)
    test = folder / "tests/inventory.tftest.hcl"
    source = test.read_text()
    if decision == "optional":
        require('secret_mode="required"' in source, "inactive optional mode")
        source = source.replace('secret_mode="required"', 'secret_mode="optional"')
    if original:
        source = re.sub(r"(\btarget\s*=\s*)module\.(?:iam|networking|edge)\.", r"\1", source)
    test.write_text(source)
    plan = sp.decode(sp.execute(folder, env, "test", "-json", "-verbose", "-filter=tests/inventory.tftest.hcl"))
    if not original:
        sp.check(plan, mode == "endpoints", secret, stage, kms, cert, mode)
    return plan


def projection(plan, original):
    result = {}
    for item in plan["resource_changes"]:
        if not item["type"].startswith("aws_iam_") or item["mode"] != "managed":
            continue
        key = item["address"]
        if original:
            base, sep, suffix = key.partition("[")
            key = MOVES[base] + sep + suffix
        require(key not in result, "duplicate IAM address")
        change = item["change"]
        require(change["actions"] == ["create"], "unexpected action")
        values = dict(change["after"])
        # Provider-generated identifiers and timestamps are random under mocks.
        # Policy ARNs and the role ARN are pinned by overrides and remain compared.
        for field in ("id", "unique_id", "policy_id", "create_date"):
            values.pop(field, None)
        if key == MOVES[POLICY]:
            require(values.get("name_prefix"), "missing policy prefix")
            values.pop("name", None)  # provider-generated suffix
        elif key in (MOVES[ROLE], MOVES[SECRET] + "[0]"):
            # An explicit name excludes name_prefix. The mock fills the
            # unused Optional+Computed counterpart with a random string.
            require(values.get("name"), "missing physical name")
            values.pop("name_prefix", None)
        for field in values:
            require(not sp.unknown(change["after_unknown"].get(field, False)), "unknown " + field)
            if field in ("assume_role_policy", "policy"):
                values[field] = json.loads(values[field])
        result[key] = values
    return result


def mutations(plan):
    def check(candidate):
        sp.check(candidate, True, True, "prod", True, "managed_alias")

    check(plan)
    results = {}
    for label, address, outcome, message in [
        ("missing attachment", ATTACH, sp.Violation, "IAM inventory"),
        ("duplicate", ROLE, sp.Malformed, "duplicate resource identity"),
        ("outside module", POLICY, sp.Violation, "IAM inventory"),
        ("nested role", ROLE, sp.Violation, "unexpected role"),
        ("nested grant", GRANT, sp.Violation, "IAM inventory"),
        ("repository", POLICY, sp.Violation, MOVES[POLICY]),
        ("logs", POLICY, sp.Violation, MOVES[POLICY]),
        ("unknown trust", ROLE, sp.Unknown, "unknown " + MOVES[ROLE] + " assume_role_policy"),
    ]:
        candidate = deepcopy(plan)
        changes = candidate["resource_changes"]
        item, = [x for x in changes if x["address"] == MOVES[address] + ("[0]" if address == GRANT else "")]
        if label == "missing attachment":
            changes.remove(item)
        elif label == "duplicate":
            changes.append(deepcopy(item))
        elif label == "outside module":
            item.pop("module_address", None)
            item["address"] = address
        elif label.startswith("nested"):
            extra = deepcopy(item)
            owner = 'module.iam.module.other["a.b"].module.child[0]'
            extra.update(module_address=owner, address=owner + "." + address + ("[0]" if address == GRANT else ""))
            changes.append(extra)
        elif label == "unknown trust":
            item["change"]["after_unknown"]["assume_role_policy"] = True
        else:
            values = item["change"]["after"]
            document = json.loads(values["policy"])
            document["Statement"][1 if label == "repository" else 2]["Resource"] += "-wrong"
            values["policy"] = json.dumps(document)
        require(candidate != plan, "inactive " + label)
        results[label] = rejected(lambda: check(candidate), outcome, message)
    return results


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo", type=Path, default=sp.ROOT, help="Git repository containing the approved tree")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        new, env = sp.sandbox(root)
        old = root / "original"
        old_env = dict(env, TF_DATA_DIR=str(root / "original-providers"))
        baseline(args.repo, old, old_env)
        report = dict(baseline=BASE, migration=migration(old, new, old_env, env), cases=[])
        for case in CASES:
            left = projection(mock(old, old_env, case, True), True)
            candidate = mock(new, env, case, False)
            right = projection(candidate, False)
            require(len(left) == (3 if case[1] == "disabled" else 5), "conditional IAM count")
            for key in left:
                fields = set(left[key]) | set(right[key])
                different = sorted(k for k in fields if left[key].get(k) != right[key].get(k))
                require(not different and left[key] == right[key], f"{key} drift {different}")
            require(left == right, "IAM inventory drift")
            digest = hashlib.sha256(json.dumps(left, sort_keys=True).encode()).hexdigest()
            report["cases"].append(dict(inputs=case, addresses=sorted(left), normalized_sha256=digest,
                                        equivalent=True))
            if case[0] == "prod" and case[2]:
                report["mutations"] = mutations(candidate)
        require(len(report["mutations"]) == 8, "missing controls")
        print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
