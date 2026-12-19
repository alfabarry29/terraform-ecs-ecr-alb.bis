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


class Unknown(Incomplete):
    """A security-relevant value is unknown at plan time. Messages start with "unknown "."""


class Unsupported(Incomplete):
    """A representation the checker does not model. Never accepted."""


class Malformed(Incomplete):
    """The plan or event stream does not have the expected structure."""


# Every IAM resource type in AWS provider v5.100.0 that can grant permissions to
# a role. Any instance of these beyond the approved addresses is unauthorized.
IAM_GRANTS = {
    "aws_iam_role_policy", "aws_iam_policy_attachment", "aws_iam_role_policies_exclusive",
    "aws_iam_role_policy_attachments_exclusive", "aws_iam_user_policy", "aws_iam_user_policy_attachment",
    "aws_iam_group_policy", "aws_iam_group_policy_attachment", "aws_iam_instance_profile",
}
ROUTING = {"aws_alb_listener", "aws_lb_listener_rule", "aws_alb_listener_rule", "aws_lb_listener_certificate",
           "aws_alb_listener_certificate", "aws_alb_target_group", "aws_lb_target_group_attachment",
           "aws_alb_target_group_attachment"}


# Only Terraform test -json -verbose test_plan events are supported. These use
# flattened changes (including module/count/for_each addresses), not show JSON.
PASSIVE = set("""
aws_ecr_repository aws_cloudwatch_log_group aws_iam_role aws_iam_role_policy_attachment
aws_iam_policy aws_ecs_cluster aws_lb_target_group aws_lb_listener aws_ecs_task_definition
aws_acm_certificate aws_acm_certificate_validation aws_route53_record
aws_vpc aws_internet_gateway aws_subnet aws_route_table aws_route_table_association
aws_route aws_eip aws_nat_gateway null_resource terraform_data
""".split())


def unknown(marker):
    if isinstance(marker, dict):
        return any(map(unknown, marker.values()))
    if isinstance(marker, list):
        return any(map(unknown, marker))
    if type(marker) is not bool:
        raise Malformed("invalid unknown mask")
    return marker


def default_profile(stage):
    return "existing" if stage in ("staging", "prod") else "disabled"


def check(plan, private, secret=False, stage="test", kms=False, profile=None, mode=None):
    """Raise Violation, Unknown, Unsupported or Malformed; return None when approved.

    The expected TLS and DNS shape comes from the fixture's certificate profile,
    never from the environment name or the plan under test (S-05).
    """
    profile = profile or default_profile(stage)
    try:
        if (plan["plan_format_version"] != "1.2" or "format_version" in plan
                or not plan["provider_schemas"] or not isinstance(plan["resource_changes"], list)):
            raise Malformed("unsupported native test plan")
        if "child_modules" in plan or "root_module" in plan:
            raise Unsupported("mixed plan representations")
        inventory(plan["resource_changes"], private, secret, profile)
        transport_and_iam(plan["resource_changes"], stage, secret, kms, profile, mode)
    except (TypeError, KeyError, IndexError, AttributeError, ValueError) as error:
        raise Malformed("malformed test plan") from error


# Native test_plan.resource_changes is flat at every module depth. Parse the
# entire path (including quoted keys) without dropping any owner or index.
_INDEX = r'(?:\[(?:[0-9]+|"(?:[^"\\]|\\.)*")\])?'
_MODULE = re.compile(r'module\.[\w-]+' + _INDEX + r'\.')


def validate_path(item):
    address = item["address"]
    rest = address
    while match := _MODULE.match(rest):
        rest = rest[match.end():]
    owner = address[:len(address) - len(rest)].rstrip(".")
    if item.get("module_address", owner) != owner:
        raise Malformed("inconsistent module identity")
    prefix = "data." if item["mode"] == "data" else ""
    if not re.fullmatch(re.escape(prefix + item["type"]) + r'\.[\w-]+' + _INDEX, rest):
        raise Malformed("invalid resource identity")


def inventory(changes, private, secret, profile):
    groups = {"module.networking.aws_security_group.alb_sg": ALB, "module.networking.aws_security_group.app_task_sg": TASK}
    if private:
        groups["module.networking.aws_security_group.endpoint[0]"] = ENDPOINT
    expected = [
        ("ingress", ALB, "tcp", 80, 80, "cidr_ipv4", INTERNET),
        ("egress", ALB, "tcp", 80, 80, TARGETS[2], TASK),
        ("ingress", TASK, "tcp", 80, 80, TARGETS[2], ALB),
    ]
    if certificate_input(profile)["mode"] != "disabled":
        expected.append(("ingress", ALB, "tcp", 443, 443, "cidr_ipv4", INTERNET))
    if private:
        expected += [
            ("egress", TASK, "tcp", 443, 443, TARGETS[2], ENDPOINT),
            ("egress", TASK, "tcp", 443, 443, "prefix_list_id", S3),
            ("ingress", ENDPOINT, "tcp", 443, 443, TARGETS[2], TASK),
        ]
    else:
        expected.append(("egress", TASK, "tcp", 443, 443, "cidr_ipv4", INTERNET))

    actual, seen = [], {}
    required = {"module.edge.aws_lb.app_alb", "module.ecs.aws_ecs_service.app_service"}
    if private:
        services = ["logs", "ecr.api", "ecr.dkr"] + (["secretsmanager"] if secret else [])
        required.update(f'module.networking.aws_vpc_endpoint.interface["{s}"]' for s in services)
        required.add("module.networking.aws_vpc_endpoint.s3[0]")
    addresses = set()
    for item in changes:
        validate_path(item)
        if item["address"] in addresses:
            raise Malformed("duplicate resource identity")
        addresses.add(item["address"])
        if item["mode"] == "data":
            if not re.search(r'(^|\.)data\.', item["address"]):
                raise Malformed("invalid data address")
            continue
        kind, addr, change = item["type"], item["address"], item["change"]
        if (item["mode"] != "managed" or change["actions"] != ["create"]
                or not re.search(r"(^|\.)" + re.escape(kind) + r"\.", addr)):
            raise Unsupported("unsupported resource change")
        fields, mask = change["after"], change["after_unknown"]
        if not isinstance(fields, dict) or not isinstance(mask, dict):
            raise Malformed("missing resource values")

        def known(*keys):
            for key in keys:
                if unknown(mask.get(key, False)) or key not in fields:
                    raise Unknown("unknown " + key)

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
            if addr != "module.edge.aws_lb.app_alb":
                raise Violation("unapproved load balancer identity")
        elif kind == "aws_ecs_service":
            known("network_configuration")
            config, = fields["network_configuration"]
            if addr != "module.ecs.aws_ecs_service.app_service" or config["security_groups"] != [TASK]:
                raise Violation("task groups")
            if config.get("assign_public_ip") is not False:
                raise Violation("public task placement")
            known("load_balancer")
            if len(fields["load_balancer"]) != 1:
                raise Violation("service load balancer association")
        elif kind == "aws_iam_role":
            if addr != "module.iam.aws_iam_role.ecs_task_execution_role":
                raise Violation("unexpected role")
            for key in ("inline_policy", "managed_policy_arns"):
                # A known non-empty collection is unauthorized whatever its
                # (possibly unknown) contents. Only a wholly unknown one is unknown.
                if fields.get(key) not in (None, []):
                    raise Violation("role-embedded permissions")
                if unknown(mask.get(key, False)):
                    raise Unknown("unknown role-embedded " + key)
        elif kind in IAM_GRANTS:
            raise Violation("unapproved IAM attachment")
        elif kind.startswith("aws_iam_") and kind not in ("aws_iam_policy", "aws_iam_role_policy_attachment"):
            raise Unsupported("unsupported IAM representation " + kind)
        elif kind in ROUTING:
            raise Violation("unapproved routing resource")
        elif kind == "aws_lb_listener":
            masks = mask.get("default_action", [])
            if masks is True or (isinstance(masks, list) and any(
                    unknown({k: v for k, v in m.items() if k != "order"}) for m in masks)):
                raise Unknown("unknown listener action")
        elif kind == "aws_vpc_endpoint":
            known("vpc_endpoint_type")
            if addr not in required:
                raise Violation("unexpected endpoint")
            if addr == "module.networking.aws_vpc_endpoint.s3[0]":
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
            raise Unsupported("unsupported managed resource type")
    if not required <= addresses or not groups.keys() <= addresses:
        raise Malformed("missing protected resources")
    if seen != groups:
        raise Violation("group inventory")
    if Counter(actual) != Counter(expected):
        raise Violation("permission inventory")


ACCOUNT = "123456789012"
CERT = f"arn:aws:acm:us-east-1:{ACCOUNT}:certificate/11111111-1111-1111-1111-111111111111"
KEY = f"arn:aws:kms:us-east-1:{ACCOUNT}:key/22222222-2222-2222-2222-222222222222"
SECRET = f"arn:aws:secretsmanager:us-east-1:{ACCOUNT}:secret:fixture-abc123"
IAM = f"arn:aws:iam::{ACCOUNT}:"
TG = f"arn:aws:elasticloadbalancing:us-east-1:{ACCOUNT}:targetgroup/app/1234567890123456"


LB = f"arn:aws:elasticloadbalancing:us-east-1:{ACCOUNT}:loadbalancer/app/mock/1234567890123456"
TASK_ARN = f"arn:aws:ecs:us-east-1:{ACCOUNT}:task-definition/webapp:1"
ZONE = "Z123456789"
DNS = "mock-alb.example.test"
IMAGE = f"{ACCOUNT}.dkr.ecr.us-east-1.amazonaws.com/webapp-mock@sha256:" + "a" * 64
VPC = "vpc-12345678"
PUBLIC = ["subnet-11111111", "subnet-22222222"]
PRIVATE = ["subnet-33333333", "subnet-44444444"]
PROFILES = ("disabled", "existing", "existing_alias", "managed", "managed_alias")


def certificate_input(profile):
    """Expected certificate input, taken from the test case, never from the plan."""
    if profile not in PROFILES:
        raise Unsupported("unsupported certificate fixture")
    cert = {"mode": profile.split("_")[0]}
    if cert["mode"] == "managed":
        cert.update(hostname="example.test", sans=["*.example.test", "api.example.test"], zone_id=ZONE)
    elif cert["mode"] == "existing":
        cert.update(hostname="app.example.test", arn=CERT)
    if profile.endswith("_alias"):
        cert.update(alias=True, zone_id=ZONE)
    return cert


def transport_and_iam(changes, stage, secret, kms, profile=None, mode=None):
    """Independent exact expectations for the isolated inventory fixture."""
    resources = {i["address"]: i["change"]["after"] for i in changes if i["mode"] == "managed"}
    masks = {i["address"]: i["change"]["after_unknown"] for i in changes if i["mode"] == "managed"}
    cert = certificate_input(profile or default_profile(stage))
    secure = cert["mode"] != "disabled"
    protected = stage in ("staging", "prod")
    if protected and not secure:
        raise Violation("protected environment downgrade")

    def require(condition, label):
        if not condition:
            raise Violation(label)

    def compare(address, field, expected):
        if address not in resources:
            raise Malformed("missing " + address)
        if unknown(masks[address].get(field, False)):
            raise Unknown("unknown " + field)
        if field not in resources[address]:
            raise Malformed("missing " + field)
        require(resources[address][field] == expected, field)

    lb, tg, service = "module.edge.aws_lb.app_alb", "module.edge.aws_lb_target_group.app_tg", "module.ecs.aws_ecs_service.app_service"
    task = "module.ecs.aws_ecs_task_definition.app_task"
    compare(lb, "enable_deletion_protection", protected)
    # S-04: one approved ALB, target group, service and task definition, all bound together.
    require({a for a in resources if ".aws_lb_target_group." in "." + a} == {tg},
            "target group inventory")
    require({a for a in resources if "aws_ecs_service." in a} == {service}, "service inventory")
    require({a for a in resources if "aws_ecs_task_definition." in a} == {task}, "task definition inventory")
    compare(lb, "arn", LB)
    compare(lb, "internal", False)
    compare(lb, "load_balancer_type", "application")
    compare(lb, "subnets", PUBLIC)
    compare(tg, "vpc_id", VPC)
    for key, value in {"arn": TG, "protocol": "HTTP", "target_type": "ip", "port": 80}.items():
        compare(tg, key, value)
    compare(service, "load_balancer", [{"container_name": "webapp", "container_port": 80,
                                        "elb_name": None, "target_group_arn": TG}])
    config, = resources[service]["network_configuration"]
    require(config["assign_public_ip"] is False, "public task placement")
    require(config["subnets"] == PRIVATE, "task subnets")
    compare(service, "task_definition", TASK_ARN)
    compare(task, "arn", TASK_ARN)
    check_dns(resources, masks, compare, cert)

    expected = {"module.edge.aws_lb_listener.app_listener"}
    if secure:
        expected.add("module.edge.aws_lb_listener.https[0]")
    require({a for a in resources if "aws_lb_listener." in a} == expected, "listener inventory")
    for address in expected:
        compare(address, "load_balancer_arn", LB)
        tls = address.endswith("[0]")
        compare(address, "port", 443 if tls else 80)
        compare(address, "protocol", "HTTPS" if tls else "HTTP")
        if tls:
            compare(address, "certificate_arn", CERT)
            compare(address, "ssl_policy", "ELBSecurityPolicy-TLS13-1-2-2021-06")
        action, = resources[address]["default_action"]
        if secure and not tls:
            require(action["type"] == "redirect" and action["redirect"] == [{
                "host": "#{host}", "path": "/#{path}", "query": "#{query}",
                "protocol": "HTTPS", "port": "443", "status_code": "HTTP_301"}], "redirect")
        else:
            require(action["type"] == "forward", "forward")
            action_mask, = masks[address]["default_action"]
            if unknown(action_mask.get("target_group_arn", False)):
                raise Unknown("unknown listener target")
            require(action["target_group_arn"] == TG, "forward")

    check_iam(resources, masks, compare, require, stage, secret, kms)
    compare(task, "execution_role_arn", IAM + "role/execution")
    compare(task, "task_role_arn", None)
    if unknown(masks[task].get("container_definitions", False)):
        raise Unknown("unknown container definitions")
    check_container(resources[task]["container_definitions"], stage, secret)


def check_dns(resources, masks, compare, cert):
    """S-05/S-08: exact ACM, validation and alias inventory for the profile."""
    expected = set()
    if cert["mode"] == "managed":
        acm, waiter = "aws_acm_certificate.app[0]", "aws_acm_certificate_validation.app[0]"
        expected.update((acm, waiter))
        compare(acm, "domain_name", cert["hostname"])
        compare(acm, "validation_method", "DNS")
        compare(acm, "arn", CERT)
        if unknown(masks[acm].get("subject_alternative_names", False)):
            raise Unknown("unknown SAN inventory")
        if set(resources[acm]["subject_alternative_names"]) != set(cert["sans"]):
            raise Violation("SAN inventory")
        compare(waiter, "certificate_arn", CERT)
        fqdns = []
        for base in ("example.test", "api.example.test"):
            address = f'aws_route53_record.validation["{base}"]'
            expected.add(address)
            fqdns.append("_mock." + base)
            for field, value in {"zone_id": ZONE, "name": "_mock." + base, "type": "CNAME", "ttl": 60,
                                 "records": ["_target.acm-validations.aws."], "allow_overwrite": False}.items():
                compare(address, field, value)
        if unknown(masks[waiter].get("validation_record_fqdns", False)):
            raise Unknown("unknown validation_record_fqdns")
        if sorted(resources[waiter]["validation_record_fqdns"]) != sorted(fqdns):
            raise Violation("validation record bindings")
    if cert.get("alias"):
        address = "aws_route53_record.app[0]"
        expected.add(address)
        for field, value in {"zone_id": ZONE, "name": cert["hostname"], "type": "A", "allow_overwrite": False,
                             "alias": [{"name": DNS, "zone_id": "ZALB123", "evaluate_target_health": True}]}.items():
            compare(address, field, value)
    if {a for a in resources if ".aws_acm_" in "." + a or ".aws_route53_" in "." + a} != expected:
        raise Violation("certificate and DNS inventory")


def check_iam(resources, masks, compare, require, stage, secret, kms):
    """S-02: every permission source is enumerated; each must equal the approved one."""
    role = "module.iam.aws_iam_role.ecs_task_execution_role"
    attach = "module.iam.aws_iam_role_policy_attachment.ecs_task_execution_role_policy"
    grant = "module.iam.aws_iam_role_policy_attachment.ecs_task_secrets_attach[0]"
    execution = "module.iam.aws_iam_policy.execution"
    access = "module.iam.aws_iam_policy.ecs_task_secrets_policy[0]"
    allowed = {role, attach, execution}
    if secret:
        allowed.update([access, grant])
    require({a for a in resources if "aws_iam_" in a} == allowed, "IAM inventory")
    for key in ("inline_policy", "managed_policy_arns"):
        require(resources[role].get(key) in (None, []), "role-embedded permissions")
    compare(role, "arn", IAM + "role/execution")
    compare(role, "name", "ecsTaskExecutionRole-" + stage)
    compare(execution, "name_prefix", "webapp-execution-" + stage + "-")
    compare(execution, "arn", IAM + "policy/execution")
    if secret:
        compare(access, "name", "ecsTaskSecretsPolicy-" + stage)
        compare(access, "arn", IAM + "policy/secret")
    compare(attach, "policy_arn", IAM + "policy/execution")
    compare(attach, "role", "ecsTaskExecutionRole-" + stage)
    trust = {"Effect": "Allow", "Principal": {"Service": "ecs-tasks.amazonaws.com"},
             "Action": "sts:AssumeRole", "Condition": {"StringEquals": {"aws:SourceAccount": ACCOUNT},
             "ArnLike": {"aws:SourceArn": f"arn:aws:ecs:us-east-1:{ACCOUNT}:*"}}}

    def policy(address, statements, field="policy"):
        if unknown(masks[address].get(field, False)):
            raise Unknown("unknown " + address + " " + field)
        actual = json.loads(resources[address][field])
        require(actual == {"Version": "2012-10-17", "Statement": statements}, address)

    policy(role, [trust], "assume_role_policy")
    # Required AWS wildcards stay: ECR auth tokens are account-wide, log streams are a family.
    policy(execution, [
        {"Effect": "Allow", "Action": ["ecr:GetAuthorizationToken"], "Resource": "*"},
        {"Effect": "Allow", "Action": ["ecr:BatchCheckLayerAvailability", "ecr:GetDownloadUrlForLayer",
                                      "ecr:BatchGetImage"],
         "Resource": f"arn:aws:ecr:us-east-1:{ACCOUNT}:repository/webapp-{stage}"},
        {"Effect": "Allow", "Action": ["logs:CreateLogStream", "logs:PutLogEvents"],
         "Resource": f"arn:aws:logs:us-east-1:{ACCOUNT}:log-group:/ecs/webapp-{stage}:log-stream:ecs/webapp/*"}])
    if secret:
        compare(grant, "policy_arn", IAM + "policy/secret")
        compare(grant, "role", "ecsTaskExecutionRole-" + stage)
        statements = [{"Effect": "Allow", "Action": ["secretsmanager:GetSecretValue"], "Resource": SECRET}]
        if kms:
            statements.append({"Effect": "Allow", "Action": ["kms:Decrypt"], "Resource": KEY,
                               "Condition": {"StringEquals": {"kms:ViaService": "secretsmanager.us-east-1.amazonaws.com",
                                                             "kms:EncryptionContext:SecretARN": SECRET}}})
        policy(access, statements)


def check_container(raw, stage, secret):
    """Allowed behaviour for the static Apache workload: one essential container,
    the digest-pinned image, port 80, ENV only, valueFrom-only secret, awslogs.
    Command, entryPoint, environmentFiles, repositoryCredentials, extra keys and
    sidecars are all rejected. This is a structural allowlist, not a detector of
    arbitrary plaintext secrets."""
    containers = json.loads(raw)
    if not isinstance(containers, list) or not containers:
        raise Malformed("container definitions")
    if len(containers) != 1:
        raise Violation("additional container")
    container, = containers
    if container.get("environment") != [{"name": "ENV", "value": stage}]:
        raise Violation("environment")
    if container.get("secrets") != ([{"name": "APP_SECRET", "valueFrom": SECRET}] if secret else []):
        raise Violation("secret reference")
    expected = {
        "name": "webapp", "essential": True, "image": IMAGE,
        "portMappings": [{"containerPort": 80, "protocol": "tcp"}],
        "environment": container["environment"], "secrets": container["secrets"],
        "logConfiguration": {"logDriver": "awslogs", "options": {
            "awslogs-group": "/ecs/webapp-" + stage, "awslogs-region": "us-east-1",
            "awslogs-stream-prefix": "ecs"}},
    }
    for key in sorted(set(container) | set(expected)):
        if key not in expected or container.get(key) != expected[key]:
            raise Violation("container " + key)


def fixture(folder, mode, secret=False, stage="test", arch="X86_64", kms=False, profile=None, extra=""):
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
            header += f'\noverride_resource {{\n target=module.networking.aws_security_group.{name}\n override_during=plan\n values={{id="{value}"}}\n}}\n'
    overrides = {"module.iam.aws_iam_policy.execution": IAM + "policy/execution",
                 "module.iam.aws_iam_role.ecs_task_execution_role": IAM + "role/execution"}
    if secret:
        overrides["module.iam.aws_iam_policy.ecs_task_secrets_policy[0]"] = IAM + "policy/secret"
    if mode == "existing":
        overrides["module.edge.aws_lb_target_group.app_tg"] = TG
    for address, arn in overrides.items():
        header += f'\noverride_resource {{\n target={address}\n override_during=plan\n values={{arn="{arn}"}}\n}}\n'
    cert = certificate_input(profile or default_profile(stage))
    if cert.get("zone_id"):
        # Reuse the transport suite's synthetic public zone and ACM answers.
        mock = (ROOT / "tests/transport.tftest.hcl").read_text()
        start = mock.index('  mock_data "aws_route53_zone"')
        end = mock.index('  mock_data "aws_availability_zones"', start)
        header = header.replace('mock_provider "aws" {', 'mock_provider "aws" {\n' + mock[start:end], 1)
    fixed = {"module.edge.aws_lb.app_alb": {"arn": LB, "dns_name": DNS, "zone_id": "ZALB123"},
             "module.ecs.aws_ecs_task_definition.app_task": {"arn": TASK_ARN}}
    if cert["mode"] == "managed":
        for domain in ("example.test", "api.example.test"):
            fixed[f'aws_route53_record.validation["{domain}"]'] = {"fqdn": "_mock." + domain}
    for address, values in fixed.items():
        header += f'\noverride_resource {{\n target={address}\n override_during=plan\n values={json.dumps(values)}\n}}\n'
    header += extra
    header += f"""
run "inventory" {{
 command=plan
 variables {{
  environment="{stage}"
  certificate={json.dumps(cert)}
  secret_mode="{'required' if secret else 'disabled'}"
  secret_key_arn="{KEY if kms else ''}"
  cpu_architecture="{arch}"
  outbound_mode="{mode}"
  app_secret_arn="{SECRET if secret else ''}"
 }}
}}
"""
    (folder / "tests/inventory.tftest.hcl").write_text(header)


def execute(folder, env, *args):
    result = subprocess.run(["terraform", *args], cwd=folder, env=env,
                            capture_output=True, text=True, timeout=120)
    if result.returncode:
        raise RuntimeError(f"Terraform {args[0]} failed independently of the policy check: "+(result.stderr or result.stdout)[-1500:])
    return result.stdout


def decode(output):
    try:
        events = [json.loads(line) for line in output.splitlines()]
        event, = [e for e in events if e["type"] == "test_plan"]
        summary, = [e["test_summary"] for e in events if e["type"] == "test_summary"]
        if (event["@testrun"] != "inventory" or summary != dict(
                status="pass", passed=1, failed=0, errored=0, skipped=0)):
            raise Malformed("unsuccessful inventory run")
        return event["test_plan"]
    except (TypeError, ValueError, KeyError, AttributeError) as error:
        raise Malformed("invalid Terraform test event stream") from error


def inspect(folder, env, mode, secret=False, stage="test", arch="X86_64", kms=False, profile=None, extra=""):
    fixture(folder, mode, secret, stage, arch, kms, profile, extra)
    output = execute(folder, env, "test", "-json", "-verbose", "-filter=tests/inventory.tftest.hcl")
    plan = decode(output)
    check(plan, mode == "endpoints", secret, stage, kms, profile, mode)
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
        # Offline graph checks use local state. Never skip unrelated configuration.
        if src.name == "backend.tf":
            expected_backend = (
                b'terraform {\n'
                b'  backend "s3" {\n'
                b'    encrypt      = true\n'
                b'    use_lockfile = true\n'
                b'  }\n'
                b'}\n'
            )
            if src.read_bytes() != expected_backend:
                raise ValueError("Unexpected backend.tf in offline graph fixture")
            continue
        shutil.copy2(src, base)
    for name in ("frontend", "scripts", "modules"):
        shutil.copytree(ROOT / name, base / name)
    shutil.copy2(ROOT / "tests/mock-network.json", base / "tests")
    # Policy tests inspect the uninstrumented module.
    (base / "modules/networking/test_views.tf").unlink(missing_ok=True)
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
        # S-05: every supported certificate configuration, from the fixture's input.
        for stage, profile in [(st, pr) for st in ("dev", "test", "staging", "prod") for pr in PROFILES
                               if st in ("dev", "test") or pr != "disabled"]:
            for mode in ("existing", "endpoints"):
                secret = stage in ("staging", "prod") and mode == "endpoints"
                inspect(base, env, mode, secret, stage, profile=profile)
                print("PASS profile", stage, profile, mode, secret)
        source = (base / "modules/networking/network_security.tf").read_text()
        for name, modified in mutations(source):
            if modified == source:
                raise RuntimeError(f"Mutation did not change source: {name}")
            copy = root / name
            shutil.copytree(base, copy)
            (copy / "modules/networking/network_security.tf").write_text(modified)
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
        print("INCOMPLETE", type(error).__name__, error, file=sys.stderr)
        sys.exit(2)
    except Exception as error:
        print("INFRASTRUCTURE", type(error).__name__, file=sys.stderr)
        sys.exit(3)
