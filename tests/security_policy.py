"""Run with python3 tests/security_policy.py after provider installation.

Compare complete mocked permission inventories, then prove the check detects
changes in isolated copies. Exit nonzero for any test infrastructure failure.
"""
from collections import Counter
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
ALB, TASK, ENDPOINT = "sg-12345678", "sg-22222222", "sg-33333333"
S3, INTERNET = "pl-12345678", "0.0.0.0/0"
TARGETS = ("cidr_ipv4", "cidr_ipv6", "referenced_security_group_id", "prefix_list_id")


class Violation(Exception):
    """Only explicit policy violations count as detected mutations."""


class Incomplete(Exception):
    """Unknown values or an unsupported plan cannot establish compliance."""


# Only Terraform test -json -verbose test_plan events are supported. These use
# flattened changes (including module/count/for_each addresses), not show JSON.
PASSIVE = set("""
aws_ecr_repository aws_cloudwatch_log_group aws_iam_role aws_iam_role_policy_attachment
aws_iam_policy aws_ecs_cluster aws_lb_target_group aws_lb_listener aws_ecs_task_definition
aws_vpc aws_internet_gateway aws_subnet aws_route_table aws_route_table_association
aws_route aws_eip aws_nat_gateway null_resource terraform_data
""".split())


def unknown(marker):
    if isinstance(marker, dict):
        return any(map(unknown, marker.values()))
    if isinstance(marker, list):
        return any(map(unknown, marker))
    if type(marker) is not bool:
        raise Incomplete("invalid unknown mask")
    return marker


def check(plan, private, secret=False):
    try:
        if (plan["plan_format_version"] != "1.2" or "format_version" in plan
                or not plan["provider_schemas"] or not isinstance(plan["resource_changes"], list)):
            raise Incomplete("unsupported native test plan")
        inventory(plan["resource_changes"], private, secret)
    except (TypeError, KeyError, IndexError, AttributeError, ValueError) as error:
        raise Incomplete("malformed test plan") from error


def inventory(changes, private, secret):
    groups = {"aws_security_group.alb_sg": ALB, "aws_security_group.app_task_sg": TASK}
    if private:
        groups["aws_security_group.endpoint[0]"] = ENDPOINT
    expected = [
        ("ingress", ALB, "tcp", 80, 80, "cidr_ipv4", INTERNET),
        ("egress", ALB, "tcp", 80, 80, TARGETS[2], TASK),
        ("ingress", TASK, "tcp", 80, 80, TARGETS[2], ALB),
    ]
    if private:
        expected += [
            ("egress", TASK, "tcp", 443, 443, TARGETS[2], ENDPOINT),
            ("egress", TASK, "tcp", 443, 443, "prefix_list_id", S3),
            ("ingress", ENDPOINT, "tcp", 443, 443, TARGETS[2], TASK),
        ]
    else:
        expected.append(("egress", TASK, "tcp", 443, 443, "cidr_ipv4", INTERNET))

    actual, seen = [], {}
    required = {"aws_lb.app_alb", "aws_ecs_service.app_service"}
    if private:
        services = ["logs", "ecr.api", "ecr.dkr"] + (["secretsmanager"] if secret else [])
        required.update(f'aws_vpc_endpoint.interface["{s}"]' for s in services)
        required.add("aws_vpc_endpoint.s3[0]")
    addresses = set()
    for item in changes:
        if item["mode"] == "data":
            if not re.search(r'(^|\.)data\.', item["address"]):
                raise Incomplete("invalid data address")
            continue
        kind, addr, change = item["type"], item["address"], item["change"]
        if (item["mode"] != "managed" or addr in addresses or change["actions"] != ["create"]
                or not re.search(r"(^|\.)" + re.escape(kind) + r"\.", addr)):
            raise Incomplete("unsupported resource change")
        addresses.add(addr)
        fields, mask = change["after"], change["after_unknown"]
        if not isinstance(fields, dict) or not isinstance(mask, dict):
            raise Incomplete("missing resource values")

        def known(*keys):
            for key in keys:
                if unknown(mask.get(key, False)) or key not in fields:
                    raise Incomplete("unknown " + key)

        if kind == "aws_security_group":
            if addr not in groups:
                raise Violation("unexpected security group")
            known("id", "ingress", "egress")
            seen[addr] = fields["id"]
            if any(fields[key] not in (None, []) for key in ("ingress", "egress")):
                raise Violation("inline rules")
        elif kind in ("aws_vpc_security_group_ingress_rule", "aws_vpc_security_group_egress_rule"):
            keys = ["security_group_id", "ip_protocol", "from_port", "to_port", *TARGETS]
            known(*keys)
            targets = [k for k in TARGETS if fields[k] is not None]
            if len(targets) != 1:
                raise Violation("ambiguous target")
            actual.append((kind.split("_")[-2], *(fields[k] for k in keys[:4]),
                           targets[0], fields[targets[0]]))
        elif kind in ("aws_lb", "aws_alb"):
            known("security_groups")
            if fields["security_groups"] != [ALB]:
                raise Violation("ALB groups")
            if addr != "aws_lb.app_alb":
                raise Violation("unapproved load balancer identity")
        elif kind == "aws_ecs_service":
            known("network_configuration")
            config, = fields["network_configuration"]
            if addr != "aws_ecs_service.app_service" or config["security_groups"] != [TASK]:
                raise Violation("task groups")
        elif kind == "aws_vpc_endpoint":
            known("vpc_endpoint_type")
            if addr not in required:
                raise Violation("unexpected endpoint")
            if addr == "aws_vpc_endpoint.s3[0]":
                if fields["vpc_endpoint_type"] != "Gateway":
                    raise Violation("expected gateway")
            else:
                known("security_group_ids")
                if fields["vpc_endpoint_type"] != "Interface" or fields["security_group_ids"] != [ENDPOINT]:
                    raise Violation("endpoint groups")
        elif kind.startswith("aws_network_interface"):
            # No independently owned ENIs or attachments are approved.
            if kind == "aws_network_interface_sg_attachment":
                known("network_interface_id", "security_group_id")
            elif kind == "aws_network_interface":
                known("security_groups")
            raise Violation("unauthorized ENI resource")
        elif "security_group" in kind:
            raise Violation("unapproved SG resource")
        elif kind not in PASSIVE:
            raise Incomplete("unsupported managed resource type")
    if not required <= addresses or not groups.keys() <= addresses:
        raise Incomplete("missing protected resources")
    if seen != groups:
        raise Violation("group inventory")
    if Counter(actual) != Counter(expected):
        raise Violation("permission inventory")


def fixture(folder, mode, secret=False, stage="mock", arch="X86_64"):
    from review_policy import pin
    base = "existing" if mode == "existing" else "network"
    header = (ROOT / f"tests/{base}.tftest.hcl").read_text().split('\nrun "')[0]
    if not all(f'mock_provider "{p}"' in header for p in ("aws", "null")):
        raise RuntimeError("Missing provider mocks")
    if mode == "existing":
        path = folder / "tests/mock-network.json"
        record = json.loads((ROOT / "tests/mock-network.json").read_text())
        record["network"]["environment"] = stage
        header = re.sub(r'sha256 = "[0-9a-f]{64}"', f'sha256 = "{pin(record, path)}"', header)
        for name, value in (("alb_sg", ALB), ("app_task_sg", TASK)):
            header += f'\noverride_resource {{\n target=aws_security_group.{name}\n override_during=plan\n values={{id="{value}"}}\n}}\n'
    arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture-abc123" if secret else ""
    header += f'\nrun "inventory" {{\n command=plan\n variables {{\n environment="{stage}"\n cpu_architecture="{arch}"\n outbound_mode="{mode}"\n app_secret_arn="{arn}"\n }}\n}}\n'
    (folder / "tests/inventory.tftest.hcl").write_text(header)


def execute(folder, env, *args):
    result = subprocess.run(["terraform", *args], cwd=folder, env=env,
                            capture_output=True, text=True, timeout=120)
    if result.returncode:
        raise RuntimeError(f"Terraform {args[0]} failed independently of the policy check")
    return result.stdout


def decode(output):
    try:
        events = [json.loads(line) for line in output.splitlines()]
        event, = [e for e in events if e["type"] == "test_plan"]
        summary, = [e["test_summary"] for e in events if e["type"] == "test_summary"]
        if (event["@testrun"] != "inventory" or summary != dict(
                status="pass", passed=1, failed=0, errored=0, skipped=0)):
            raise Incomplete("unsuccessful inventory run")
        return event["test_plan"]
    except (TypeError, ValueError, KeyError, AttributeError) as error:
        raise Incomplete("invalid Terraform test event stream") from error


def inspect(folder, env, mode, secret=False, stage="mock", arch="X86_64"):
    fixture(folder, mode, secret, stage, arch)
    output = execute(folder, env, "test", "-json", "-verbose", "-filter=tests/inventory.tftest.hcl")
    plan = decode(output)
    check(plan, mode == "endpoints", secret)
    return plan


def mutations(text):
    def extra(name, direction, target, port, group="app_task_sg"):
        ports = "" if port is None else f"from_port={port}\n to_port={port}"
        protocol = "-1" if port is None else "tcp"
        return text + f'''
resource "aws_vpc_security_group_{direction}_rule" "{name}" {{
  security_group_id = aws_security_group.{group}.id
  ip_protocol = "{protocol}"
  {ports}
  {target}
}}
'''
    public = 'cidr_ipv4="0.0.0.0/0"'
    yield "unrestricted_ipv4", extra("extra", "egress", public, 443)
    yield "unrestricted_ipv6", extra("extra", "egress", 'cidr_ipv6="::/0"', 443)
    yield "all_protocols", extra("probe_extra", "egress", public, None)
    yield "public_ecs", extra("extra", "ingress", public, 80)
    yield "ssh", extra("extra", "ingress", public, 22)
    yield "admin", extra("extra", "ingress", public, 3389)
    backend = re.search(r'resource "aws_vpc_security_group_egress_rule" "backend" [^}]+}', text)[0]
    yield "backend_port", text.replace(backend, backend.replace("80", "8080"))
    endpoint = re.search(r'resource "aws_vpc_security_group_ingress_rule" "endpoint" [^}]+}', text)[0]
    yield "endpoint_source", text.replace(endpoint, endpoint.replace("app_task_sg", "alb_sg"))
    yield "public_endpoint", text.replace(endpoint, re.sub(r'referenced_security_group_id.*', public, endpoint))
    yield "duplicate", text + "\n" + backend.replace('"backend"', '"duplicate"')
    yield "inline", text.replace('resource "aws_security_group" "app_task_sg" {', '''resource "aws_security_group" "app_task_sg" {
  egress {
    from_port = 0
    to_port = 0
    protocol = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }''')
    yield "extra_standalone", extra("extra", "egress", 'cidr_ipv4="10.0.0.0/16"', 8443)
    yield "nat_all_protocols", extra("extra", "egress", public, None)
    yield "s3_wrong_prefix", text.replace("aws_vpc_endpoint.s3[0].prefix_list_id", '"pl-99999999"')


def sandbox(root):
    tmp = str(root)
    env = dict(PATH=os.environ["PATH"], HOME=tmp, TF_DATA_DIR=str(root / "providers"),
               CHECKPOINT_DISABLE="1", AWS_EC2_METADATA_DISABLED="true",
               AWS_SHARED_CREDENTIALS_FILE=os.devnull, AWS_CONFIG_FILE=os.devnull)
    base = root / "base"
    (base / "tests").mkdir(parents=True)
    for src in [*ROOT.glob("*.tf"), *ROOT.glob("*.tf.json"), ROOT / ".terraform.lock.hcl"]:
        shutil.copy2(src, base)
    for name in ("frontend", "scripts", "modules"):
        shutil.copytree(ROOT / name, base / name)
    shutil.copy2(ROOT / "tests/mock-network.json", base / "tests")
    mirror = ROOT / ".terraform/providers"
    execute(base, env, "init", "-backend=false", "-input=false", "-lockfile=readonly",
            f"-plugin-dir={mirror}")
    return base, env


def main():
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        base, env = sandbox(root)
        for mode in ("existing", "single_nat", "nat_per_az", "endpoints"):
            inspect(base, env, mode)
            print("PASS inventory", mode)
        inspect(base, env, "endpoints", secret=True)
        print("PASS inventory endpoints with secret")
        from itertools import product
        for stage, mode, secret, arch in product(
                ("dev", "test", "staging", "prod"),
                ("existing", "single_nat", "nat_per_az", "endpoints"),
                (False, True), ("X86_64", "ARM64")):
            inspect(base, env, mode, secret, stage, arch)
            print("PASS matrix", stage, mode, secret, arch)
        source = (base / "network_security.tf").read_text()
        for name, modified in mutations(source):
            if modified == source:
                raise RuntimeError(f"Mutation did not change source: {name}")
            copy = root / name
            shutil.copytree(base, copy)
            (copy / "network_security.tf").write_text(modified)
            try:
                inspect(copy, env, "single_nat" if name.startswith("nat_") else "endpoints")
            except Violation as error:
                print("DETECTED", name, error)
            else:
                raise RuntimeError(f"Undetected mutation: {name}")


if __name__ == "__main__":
    import sys
    try:
        main()
    except Violation as error:
        sys.exit("VIOLATION " + str(error))
    except Incomplete as error:
        print("INCOMPLETE", error, file=sys.stderr)
        sys.exit(2)
    except Exception as error:
        print("INFRASTRUCTURE", type(error).__name__, file=sys.stderr)
        sys.exit(3)
