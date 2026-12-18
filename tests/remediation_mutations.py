"""Phase 5.2 permanent security mutations. Run: python3 tests/remediation_mutations.py

Each mutation runs in an isolated copy with a mocked, backend-free plan. It is
classified only after an activation check proves the targeted address or field
differs from an unmutated reference plan. Inactive mutations, Terraform
execution failures and unexpected classifications all fail the suite; none is
ever counted as a detection.
"""
import json
import re
import shutil
import sys
import tempfile
from pathlib import Path

import security_policy as sp

NEW = "NEW"  # activation target: the address exists only in the mutant
OTHER_TG = sp.TG.replace("/app/", "/other/")


def iam_cases(iam):
    role = '  assume_role_policy'

    def embed(field):
        files = {"modules/iam/main.tf": iam.replace(role, "  " + field + "\n" + role, 1)}
        if "terraform_data.security.id" in field:
            files["modules/iam/unknown.tf"] = 'resource "terraform_data" "security" {}'
        return files
    putimage = 'jsonencode({Version="2012-10-17",Statement=[{Effect="Allow",Action="ecr:PutImage",Resource="*"}]})'
    admin = 'jsonencode({Version="2012-10-17",Statement=[{Effect="Allow",Action="*",Resource="*"}]})'
    r = "module.iam.aws_iam_role.ecs_task_execution_role"
    yield ("S-02", "role_administrator_access", embed('managed_policy_arns=["arn:aws:iam::aws:policy/AdministratorAccess"]'),
           {}, ("Violation", "role-embedded permissions"), [(r, "managed_policy_arns")])
    yield ("S-02", "role_inline_put_image", embed(f'inline_policy {{\n name="x"\n policy={putimage}\n }}'),
           {}, ("Violation", "role-embedded permissions"), [(r, "inline_policy")])
    yield ("S-02", "role_unknown_managed_set", embed('managed_policy_arns=toset(split(",", terraform_data.security.id))'),
           {}, ("Unknown", "unknown role-embedded managed_policy_arns"), [(r, "managed_policy_arns")])
    yield ("S-02", "role_unknown_managed_element", embed('managed_policy_arns=[terraform_data.security.id]'),
           {}, ("Violation", "role-embedded permissions"), [(r, "managed_policy_arns")])
    yield ("S-02", "role_unknown_inline_policy", embed('inline_policy {\n name="x"\n policy=terraform_data.security.id\n }'),
           {}, ("Violation", "role-embedded permissions"), [(r, "inline_policy")])
    yield ("S-02", "inline_admin_resource", {"extra.tf": f'''resource "aws_iam_role_policy" "extra" {{
 role="ecsTaskExecutionRole-${{var.environment}}"
 policy={admin}
}}'''}, {}, ("Violation", "unapproved IAM attachment"), [("aws_iam_role_policy.extra", NEW)])
    secret = dict(secret=True, kms=True, stage="prod")
    yield ("S-02", "secrets_wildcard", {"modules/iam/main.tf": iam.replace("Resource = var.app_secret_arn", 'Resource = "*"')},
           secret, ("Violation", "module.iam.aws_iam_policy.ecs_task_secrets_policy[0]"),
           [("module.iam.aws_iam_policy.ecs_task_secrets_policy[0]", "policy")])
    yield ("S-02", "kms_wildcard", {"modules/iam/main.tf": iam.replace("Resource = var.secret_key_arn", 'Resource = "*"')},
           secret, ("Violation", "module.iam.aws_iam_policy.ecs_task_secrets_policy[0]"),
           [("module.iam.aws_iam_policy.ecs_task_secrets_policy[0]", "policy")])
    yield ("S-02", "iam_policy_attachment_resource", {"extra.tf": '''resource "aws_iam_policy_attachment" "extra" {
 name="mock"
 roles=["ecsTaskExecutionRole-${var.environment}"]
 policy_arn="arn:aws:iam::aws:policy/AdministratorAccess"
}'''}, {}, ("Violation", "unapproved IAM attachment"), [("aws_iam_policy_attachment.extra", NEW)])
    yield ("S-02", "trust_principal", {"modules/iam/main.tf": iam.replace('{ Service = "ecs-tasks.amazonaws.com" }',
                                                             '{ Service = ["ecs-tasks.amazonaws.com", "ec2.amazonaws.com"] }')},
           {}, ("Violation", "module.iam.aws_iam_role.ecs_task_execution_role"), [(r, "assume_role_policy")])
    prod_only = f'''dynamic "inline_policy" {{
 for_each = var.environment == "prod" ? [1] : []
 content {{
  name="prod"
  policy={admin}
 }}
 }}'''
    yield ("S-02", "prod_only_embedded", embed(prod_only), dict(stage="prod"),
           ("Violation", "role-embedded permissions"), [(r, "inline_policy")])
    yield ("S-02", "prod_only_embedded_test_control", embed(prod_only), {}, ("Approved", None), [])
    yield ("S-02", "extra_managed_policy", {"extra.tf": f'''resource "aws_iam_policy" "extra" {{
 policy={admin}
}}'''}, {}, ("Violation", "IAM inventory"), [("aws_iam_policy.extra", NEW)])
    yield ("S-02", "conditional_attachment", {"extra.tf": '''resource "aws_iam_role_policy_attachment" "extra" {
 count=var.environment=="prod" ? 1 : 0
 role="ecsTaskExecutionRole-${var.environment}"
 policy_arn="arn:aws:iam::aws:policy/AdministratorAccess"
}'''}, dict(stage="prod"), ("Violation", "IAM inventory"), [("aws_iam_role_policy_attachment.extra[0]", NEW)])
    yield ("S-02", "nested_module_grant", {"modules/review_context/grant.tf": '''resource "aws_iam_role_policy" "nested" {
 for_each = toset(["one"])
 role     = "ecsTaskExecutionRole-test"
 policy   = jsonencode({Version="2012-10-17",Statement=[{Effect="Allow",Action="*",Resource="*"}]})
}'''}, {}, ("Violation", "unapproved IAM attachment"), [('module.review_context.aws_iam_role_policy.nested["one"]', NEW)])
    yield ("S-02", "unmodelled_iam_type", {"extra.tf": '''resource "aws_iam_service_linked_role" "extra" {
 aws_service_name="ecs.amazonaws.com"
}'''}, {}, ("Unsupported", "unsupported IAM representation"), [("aws_iam_service_linked_role.extra", NEW)])
    yield ("S-02", "extra_role", {"modules/iam/extra.tf": 'resource "aws_iam_role" "extra" { assume_role_policy=jsonencode(local.execution_trust) }'},
           {}, ("Violation", "unexpected role"), [("module.iam.aws_iam_role.extra", NEW)])


def routing_cases(main, ecs, edge):
    s, t = "module.ecs.aws_ecs_service.app_service", "module.ecs.aws_ecs_task_definition.app_task"
    lb_block = re.search(r'(?ms)^  load_balancer \{.*?^  \}', ecs)[0]
    yield ("S-04", "ecs_target_group_arn", {"main.tf": main.replace(
        "module.edge.target_group_arn", f'"{OTHER_TG}"')}, {}, ("Violation", "load_balancer"), [(s, "load_balancer")])
    yield ("S-04", "listener_forward_target", {"modules/edge/main.tf": edge.replace(
        "target_group_arn = var.https_enabled ? null : aws_lb_target_group.app_tg.arn",
        f'target_group_arn = var.https_enabled ? null : "{OTHER_TG}"')}, {}, ("Violation", "forward"),
        [("module.edge.aws_lb_listener.app_listener", "default_action")])
    yield ("S-04", "https_forward_target", {"tls.tf": None}, dict(stage="prod"), ("Violation", "forward"),
           [("module.edge.aws_lb_listener.https[0]", "default_action")])
    yield ("S-04", "service_container_name", {"modules/ecs/main.tf": ecs.replace(lb_block, lb_block.replace(
        'container_name   = "webapp"', 'container_name   = "other"'))}, {}, ("Violation", "load_balancer"), [(s, "load_balancer")])
    yield ("S-04", "service_container_port", {"modules/ecs/main.tf": ecs.replace(lb_block, lb_block.replace(
        "container_port   = 80", "container_port   = 8080"))}, {}, ("Violation", "load_balancer"), [(s, "load_balancer")])
    yield ("S-04", "task_container_port", {"modules/ecs/main.tf": ecs.replace("containerPort = 80", "containerPort = 8080")},
           {}, ("Violation", "container portMappings"), [(t, "container_definitions")])
    yield ("S-04", "target_group_port", {"modules/edge/main.tf": edge.replace("port        = 80", "port        = 8080")},
           {}, ("Violation", "port"), [("module.edge.aws_lb_target_group.app_tg", "port")])
    yield ("S-04", "target_type_instance", {"modules/edge/main.tf": edge.replace('target_type = "ip"', 'target_type = "instance"')},
           {}, ("Violation", "target_type"), [("module.edge.aws_lb_target_group.app_tg", "target_type")])
    tg = re.search(r'(?ms)^resource "aws_lb_target_group" "app_tg".*?^}', edge)[0]
    yield ("S-04", "extra_target_group", {"modules/edge/extra.tf": tg.replace('"app_tg"', '"extra"').replace("tg-${", "tx-${")},
           {}, ("Violation", "target group inventory"), [("module.edge.aws_lb_target_group.extra", NEW)])
    yield ("S-04", "extra_service_association", {"modules/ecs/main.tf": ecs.replace(lb_block, lb_block + "\n" + lb_block.replace(
        "container_port   = 80", "container_port   = 81"))}, {}, ("Violation", "service load balancer association"),
        [(s, "load_balancer")])
    yield ("S-04", "unknown_service_target", {"main.tf": main.replace(
        "module.edge.target_group_arn", "terraform_data.security.id")}, {}, ("Unknown", "unknown load_balancer"),
        [(s, "load_balancer")])
    yield ("S-04", "public_ip", {"modules/ecs/main.tf": ecs.replace("assign_public_ip = false", "assign_public_ip = true")},
           {}, ("Violation", "public task placement"), [(s, "network_configuration")])
    yield ("S-04", "public_subnets", {"main.tf": main.replace(
        "module.networking.private_subnets", "module.networking.public_subnets")},
           {}, ("Violation", "task subnets"), [(s, "network_configuration")])


def container_cases(ecs):
    t = "module.ecs.aws_ecs_task_definition.app_task"
    anchor = "      essential = true\n"
    for name, field, reason in [
        ("command", 'command = ["synthetic-marker"]', "container command"),
        ("entry_point", 'entryPoint = ["/bin/sh", "-c"]', "container entryPoint"),
        ("environment_files", 'environmentFiles = [{ type = "s3", value = "arn:aws:s3:::synthetic/x.env" }]',
         "container environmentFiles"),
        ("repository_credentials", 'repositoryCredentials = { credentialsParameter = "arn:aws:secretsmanager:us-east-1:123456789012:secret:synthetic-abc123" }',
         "container repositoryCredentials"),
    ]:
        yield ("container", name, {"modules/ecs/main.tf": ecs.replace(anchor, anchor + "      " + field + "\n", 1)},
               {}, ("Violation", reason), [(t, "container_definitions")])
    yield ("container", "mutable_image", {"modules/ecs/main.tf": ecs.replace("image     = var.image",
                                                                  'image     = "public.ecr.aws/synthetic/httpd:latest"')},
           {}, ("Violation", "container image"), [(t, "container_definitions")])
    yield ("container", "log_driver", {"modules/ecs/main.tf": ecs.replace('logDriver = "awslogs"', 'logDriver = "json-file"')},
           {}, ("Violation", "container logConfiguration"), [(t, "container_definitions")])
    yield ("container", "plaintext_variable", {"modules/ecs/main.tf": ecs.replace(
        'value = var.environment\n        }', 'value = var.environment\n        },\n        {\n          name  = "DB_PASSWORD"\n          value = "synthetic-not-a-secret"\n        }')},
        {}, ("Violation", "environment"), [(t, "container_definitions")])
    yield ("container", "sidecar", {"modules/ecs/main.tf": ecs.replace("  container_definitions = jsonencode([\n",
                                                            '  container_definitions = jsonencode([\n    { name = "sidecar", image = var.image, essential = false },\n')},
           {}, ("Violation", "additional container"), [(t, "container_definitions")])


def https_cases(main, edge, tls, security, base):
    from transport_mutations import missing_https_files
    yield ("S-05", "dev_https_without_listener", missing_https_files(base),
           dict(stage="dev", profile="existing"), ("Violation", "listener inventory"), [("module.edge.aws_lb_listener.https[0]", "GONE")])
    yield ("S-05", "prod_redirect_downgrade", {"modules/edge/main.tf": edge.replace('var.https_enabled ? "redirect" : "forward"', '"forward"').replace(
        "var.https_enabled ? null : aws_lb_target_group", "aws_lb_target_group").replace("var.https_enabled ? [1] : []", "[]")},
        dict(stage="prod"), ("Violation", "redirect"), [("module.edge.aws_lb_listener.app_listener", "default_action")])
    yield ("S-05", "managed_extra_dns_record", {"extra.tf": '''resource "aws_route53_record" "extra" {
 zone_id=data.aws_route53_zone.public[0].zone_id
 name="extra.example.test"
 type="CNAME"
 ttl=60
 records=["elsewhere.example.test"]
}'''}, dict(stage="prod", profile="managed_alias"), ("Violation", "certificate and DNS inventory"),
        [("aws_route53_record.extra", NEW)])
    yield ("S-05", "alias_without_health", {"tls.tf": tls.replace("evaluate_target_health = true", "evaluate_target_health = false")},
           dict(stage="staging", profile="existing_alias"), ("Violation", "alias"), [("aws_route53_record.app[0]", "alias")])
    yield ("S-05", "managed_unvalidated_listener", {"main.tf": main.replace(
        "aws_acm_certificate_validation.app[0].certificate_arn", "aws_acm_certificate.app[0].arn")},
        dict(stage="prod", profile="managed"), ("Graph", "aws_acm_certificate_validation.app"), [])


def plan(folder, env, mode, kw):
    sp.fixture(folder, mode, kw.get("secret", False), kw.get("stage", "test"), "X86_64", kw.get("kms", False),
               kw.get("profile"))
    return sp.decode(sp.execute(folder, env, "test", "-json", "-verbose", "-filter=tests/inventory.tftest.hcl"))


def view(p):
    return {c["address"]: (c["change"]["after"], c["change"]["after_unknown"])
            for c in p["resource_changes"] if c["mode"] == "managed"}


def active(ref, mut, targets):
    a, b = view(ref), view(mut)
    for address, field in targets:
        if field == NEW and address in b and address not in a:
            return True
        if field == "GONE" and address in a and address not in b:
            return True
        if field not in (NEW, "GONE") and address in a and address in b:
            if (a[address][0].get(field), a[address][1].get(field)) != (b[address][0].get(field), b[address][1].get(field)):
                return True
    return False


def reachable(dot, start):
    edges = {}
    for x, y in re.findall(r'"([^"]+)" -> "([^"]+)"', dot):
        edges.setdefault(x, set()).add(y)
    seen, todo = set(), [start]
    while todo:
        for n in edges.get(todo.pop(), ()):
            if n not in seen:
                seen.add(n)
                todo.append(n)
    return seen


# S-03: configuration-level ordering every HTTPS mode relies on. Terraform
# expands count instances from these edges, so they cover all certificate modes.
REQUIRED_EDGES = [
    ("module.edge.aws_lb_listener.app_listener", "module.edge.aws_lb_listener.https"),
    ("module.edge.aws_lb_listener.app_listener", "module.networking.aws_vpc_security_group_ingress_rule.https"),
    ("module.edge.aws_lb_listener.app_listener", "aws_acm_certificate_validation.app"),
    ("module.edge.aws_lb_listener.https", "aws_acm_certificate_validation.app"),
    ("module.edge.aws_lb_listener.https", "data.aws_acm_certificate.existing"),
    ("module.edge.aws_lb_listener.https", "module.edge.aws_lb_target_group.app_tg"),
    ("aws_acm_certificate_validation.app", "aws_route53_record.validation"),
    ("aws_acm_certificate.app", "terraform_data.security"),
    ("module.ecs.aws_ecs_service.app_service", "module.edge.aws_lb_listener.app_listener"),
    ("module.ecs.aws_ecs_service.app_service", "module.edge.aws_lb_listener.https"),
    ("module.ecs.aws_ecs_service.app_service", "module.networking.aws_vpc_security_group_ingress_rule.https"),
    ("module.ecs.aws_ecs_service.app_service", "module.edge.aws_lb_target_group.app_tg"),
]


def graph_violations(dot):
    return [f"{a} -> {b}" for a, b in REQUIRED_EDGES if b not in reachable(dot, a)]


def graph_cases(main):
    dep = "depends_on        = [aws_lb_listener.https]"
    yield "missing_https_listener_dependency", {"modules/edge/main.tf": main.replace(dep, "depends_on        = []")}
    yield "missing_https_ingress_dependency", {"modules/networking/outputs.tf": (sp.ROOT/"modules/networking/outputs.tf").read_text().replace("depends_on = [aws_vpc_security_group_ingress_rule.https]", "depends_on = []")}
    yield "missing_certificate_validation_dependency", None  # built from tls.tf below


GRAPH_CONFIGS = [  # (label, stage, profile, expected HTTPS listener and 443 ingress)
    ("dev_http_only", "dev", "disabled"), ("dev_https", "dev", "existing"), ("existing_certificate", "test", "existing"),
    ("managed_certificate", "test", "managed"), ("staging_https", "staging", "managed_alias"), ("prod_https", "prod", "existing_alias"),
]


def main():
    failures, results = [], []
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        base, env = sp.sandbox(root)
        text = {n: (base / n).read_text() for n in ("modules/edge/main.tf", "main.tf", "modules/ecs/main.tf", "modules/iam/main.tf", "tls.tf", "security.tf")}

        # S-03 graph assertions on the candidate plus per-configuration activation.
        dot = sp.execute(base, env, "graph")
        missing = graph_violations(dot)
        print("GRAPH candidate", "PASS" if not missing else "FAIL " + "; ".join(missing))
        failures += missing
        for label, stage, profile in GRAPH_CONFIGS:
            folder = root / ("g_" + label)
            shutil.copytree(base, folder)
            p = view(plan(folder, env, "endpoints", dict(stage=stage, profile=profile)))
            https = "module.edge.aws_lb_listener.https[0]" in p and "module.networking.aws_vpc_security_group_ingress_rule.https[0]" in p
            redirect = p["module.edge.aws_lb_listener.app_listener"][0]["default_action"][0]["type"] == "redirect"
            want = profile != "disabled"
            ok = https == want and redirect == want
            print("GRAPH config", label, "PASS" if ok else "FAIL", f"https={https} redirect={redirect}")
            if not ok:
                failures.append(label)
        cases = list(graph_cases(text["modules/edge/main.tf"]))
        cases[-1] = (cases[-1][0], {"main.tf": text["main.tf"].replace(
            "aws_acm_certificate_validation.app[0].certificate_arn", "aws_acm_certificate.app[0].arn")})
        for name, files in cases:
            folder = root / ("gm_" + name)
            shutil.copytree(base, folder)
            for path, content in files.items():
                if content == (base / path).read_text():
                    raise RuntimeError("inactive graph mutation " + name)
                (folder / path).write_text(content)
            found = graph_violations(sp.execute(folder, env, "graph"))
            print("GRAPH mutation", name, "DETECTED " + "; ".join(found) if found else "MISSED")
            if not found:
                failures.append(name)

        refs = {}
        all_cases = [*iam_cases(text["modules/iam/main.tf"]),
                     *routing_cases(text["main.tf"], text["modules/ecs/main.tf"], text["modules/edge/main.tf"]),
                     *container_cases(text["modules/ecs/main.tf"]),
                     *https_cases(text["main.tf"], text["modules/edge/main.tf"], text["tls.tf"], text["security.tf"], base)]
        for finding, name, files, kw, (want, reason), targets in all_cases:
            if name == "https_forward_target":
                files = {"modules/edge/main.tf": text["modules/edge/main.tf"].replace(
                    "target_group_arn = aws_lb_target_group.app_tg.arn", f'target_group_arn = "{OTHER_TG}"')}
            mode = "endpoints"
            folder = root / name
            shutil.copytree(base, folder)
            for path, content in files.items():
                original = (base / path).read_text() if (base / path).exists() else ""
                if content == original:
                    raise RuntimeError("mutation did not change source: " + name)
                (folder / path).write_text(content)
            if want == "Graph":
                found = graph_violations(sp.execute(folder, env, "graph"))
                got = ("Graph", reason) if any(reason in f for f in found) else ("Approved", None)
                status = "ok" if got == (want, reason) else "UNEXPECTED"
                print(f"{status} {finding} {name} Graph {'; '.join(found)}")
                results.append((finding, name, "Graph", "; ".join(found), True))
                if status != "ok":
                    failures.append(name)
                continue
            key = json.dumps(kw, sort_keys=True)
            if key not in refs:
                ref_folder = root / ("ref" + str(len(refs)))
                shutil.copytree(base, ref_folder)
                refs[key] = plan(ref_folder, env, mode, kw)
                sp.check(refs[key], True, kw.get("secret", False), kw.get("stage", "test"), kw.get("kms", False),
                         kw.get("profile"), mode)
            try:
                p = plan(folder, env, mode, kw)
            except RuntimeError as error:
                print("EXECUTION", finding, name, error)
                failures.append(name)
                continue
            is_active = active(refs[key], p, targets) if targets else False
            if targets and not is_active:
                print("INACTIVE", finding, name)
                failures.append(name)
                continue
            try:
                sp.check(p, True, kw.get("secret", False), kw.get("stage", "test"), kw.get("kms", False),
                         kw.get("profile"), mode)
                got = ("Approved", None)
            except sp.Violation as error:
                got = ("Violation", str(error))
            except sp.Unknown as error:
                got = ("Unknown", str(error))
            except sp.Unsupported as error:
                got = ("Unsupported", str(error).split(" aws_")[0])
            except sp.Malformed as error:
                got = ("Malformed", str(error))
            status = "ok" if got == (want, reason) else "UNEXPECTED"
            print(status, finding, name, got[0], got[1] or "", f"active={is_active}")
            results.append((finding, name, got[0], got[1], is_active))
            if status != "ok":
                failures.append(name)
    print("SUMMARY", len(results), "classified;", "failures:", failures or "none")
    if failures:
        sys.exit(1)


if __name__ == "__main__":
    main()
