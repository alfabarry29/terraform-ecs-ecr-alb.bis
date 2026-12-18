"""Mocked security qualification. Terraform must succeed before any verdict."""
from copy import deepcopy
import json
from pathlib import Path
import re
import shutil
import tempfile

import security_policy as policy


def rule(direction="egress", port=22, target='cidr_ipv4="0.0.0.0/0"',
         condition="", group="app_task_sg"):
    ports = f'ip_protocol="tcp"\n from_port={port}\n to_port={port}' if port else 'ip_protocol="-1"'
    return f'''resource "aws_vpc_security_group_{direction}_rule" "unexpected" {{
 {condition}
 security_group_id=aws_security_group.{group}.id
 {ports}
 {target}
}}
'''


def samples(base):
    alb = "var.alb_security_group_id"
    task = "module.networking.task_security_group_id"
    main = (base / "main.tf").read_text()
    ecs = (base / "modules/ecs/main.tf").read_text()
    security = (base / "modules/networking/network_security.tf").read_text()
    edge = (base / "modules/edge/main.tf").read_text()
    lb = re.search('(?ms)^resource "aws_lb" "app_alb".*?^}', edge)[0]
    secondary = lb.replace('"app_alb"', '"secondary"').replace('alb-${var.name_suffix}', 'secondary-${var.name_suffix}')
    alias = secondary.replace('"aws_lb"', '"aws_alb"')
    prod = 'count=var.environment=="prod" ? 1 : 0'
    future = 'resource "terraform_data" "future" { input = "sg-77777777" }\n'
    eni = '''resource "aws_network_interface_sg_attachment" "unexpected" {
 security_group_id=aws_security_group.alb_sg.id
 network_interface_id="eni-12345678"
}'''
    additions = {
        "separate_file": rule(port=8080),
        "all_protocols": rule(port=None),
        "ipv6": rule("ingress", target='cidr_ipv6="::/0"'),
        "admin": rule("ingress", 5900, group="alb_sg"),
        "endpoint": rule("ingress", 443, group="endpoint[0]"),
        "for_each": rule(condition='for_each=toset(["one","two"])'),
        "legacy": '''resource "aws_security_group_rule" "legacy" {
 type="ingress"
 protocol="tcp"
 from_port=3389
 to_port=3389
 cidr_blocks=["0.0.0.0/0"]
 security_group_id=aws_security_group.app_task_sg.id
}''',
        "eni_attachment": eni,
        "endpoint_association": '''resource "aws_vpc_endpoint_security_group_association" "unexpected" {
 security_group_id=aws_security_group.alb_sg.id
 vpc_endpoint_id=aws_vpc_endpoint.interface["logs"].id
}''',
        "prod_active": rule(condition=prod),
        "extra_alb": alias.replace(f"[{alb}]", f'[{alb},"sg-77777777"]'),
        "unknown_modern": future + rule(target="cidr_ipv4=terraform_data.future.output"),
        "extra_lb": secondary,
        "alias_secondary": alias,
        "prod_lb": secondary.replace("{", "{\n "+prod.replace('var.environment=="prod"', "var.deletion_protection"), 1),
        "prod_ingress": rule("ingress", 80, condition=prod),
        "prod_unrestricted": rule(port=None, condition=prod),
        "dev_admin": rule("ingress", 3389, condition='count=var.environment=="dev" ? 1 : 0'),
        "prod_group": 'resource "aws_security_group" "extra" { '+prod+' }',
        "staging_endpoint": rule("ingress", 443, group="endpoint[0]",
                                 condition='count=var.environment=="staging" && local.endpoints ? 1 : 0'),
        "prod_eni": eni.replace("{", "{\n "+prod, 1),
        "unknown_eni": future + eni.replace('"eni-12345678"', 'terraform_data.future.output'),
        "eni": '''resource "aws_network_interface" "unexpected" {
 for_each=toset(["a","b"])
 subnet_id="subnet-12345678"
 security_groups=["sg-77777777"]
}''',
    }
    for name, body in additions.items():
        path = "modules/edge/separate.tf" if name in ("extra_alb","extra_lb","alias_secondary","prod_lb") else "modules/networking/separate.tf"
        yield name, {path: body}
    for name, group, extra in [
        ("ecs_group", task, '"sg-77777777"'), ("alb_group", alb, '"sg-77777777"'),
        ("multiple", alb, '"sg-77777777","sg-88888888"'),
        ("unknown_lb", alb, "terraform_data.future.output"),
    ]:
        if group == task:
            path, source, selector = "modules/ecs/main.tf", ecs, "var.task_security_group_id"
        else:
            path, source, selector = "modules/edge/main.tf", edge, group
        yield name, {path: source.replace(f"[{selector}]", f"[{selector},{extra}]"),
                     "modules/edge/separate.tf": future if name == "unknown_lb" else ""}
    for name in ("alias_alb", "alias_only"):
        files = {}
        for path in (base / "modules/edge").glob("*.tf"):
            text = path.read_text().replace('aws_lb.app_alb', 'aws_alb.app_alb')
            text = text.replace('"aws_lb" "app_alb"', '"aws_alb" "app_alb"')
            if name == "alias_alb" and path.name == "main.tf":
                text = text.replace(f"[{alb}]", f'[{alb},"sg-77777777"]')
            files[str(path.relative_to(base))] = text
        yield name, files
    yield "source", {"modules/networking/network_security.tf": re.sub(
        r'(referenced_security_group_id\s*= )aws_security_group.alb_sg.id',
        r'\1aws_security_group.app_task_sg.id', security)}
    yield "prefix", {"modules/networking/network_security.tf": security.replace(
        'aws_vpc_endpoint.s3[0].prefix_list_id', '"pl-11111111"')}
    start = 'resource "aws_security_group" "app_task_sg" {'
    for name, body in [
        ("inline_dynamic", '''dynamic "ingress" {
 for_each=[22]
 content {
  protocol="tcp"
  from_port=ingress.value
  to_port=ingress.value
  cidr_blocks=["0.0.0.0/0"]
 }
}'''),
        ("unknown_inline", '''ingress {
 protocol="tcp"
 from_port=22
 to_port=22
 cidr_blocks=[terraform_data.future.output]
}'''),
    ]:
        yield name, {"modules/networking/network_security.tf": security.replace(start, start+"\n"+body),
                     "modules/networking/separate.tf": future if name == "unknown_inline" else ""}
    yield "nested_lb", {"modules/review_context/lb.tf": '''
resource "aws_lb" "nested" {
 for_each = toset(["one","two"])
 security_groups = ["sg-12345678"]
 subnets = ["subnet-11111111","subnet-22222222"]
}
'''}


def malformed(plan):
    for key in ["planned_values", "resource_changes", "plan_format_version", "provider_schemas"]:
        changed = dict(plan)
        if key == "planned_values":
            changed = {"format_version": "1.2", "resource_changes": plan["resource_changes"]}
        else:
            del changed[key]
        yield "missing_" + key, changed
    yield "version", dict(plan, plan_format_version="9")
    yield "empty_resources", dict(plan, resource_changes=[])
    for kind, keys in [
        ("aws_security_group", ["ingress", "egress"]),
        ("aws_lb", ["security_groups"]),
        ("aws_ecs_service", ["network_configuration"]),
        ("aws_vpc_security_group_ingress_rule", ["security_group_id", "ip_protocol", "from_port",
                                                 "to_port", *policy.TARGETS]),
    ]:
        for key in keys:
            items = deepcopy(plan["resource_changes"])
            change = next(r for r in items if r["type"] == kind)["change"]
            change["after_unknown"][key] = True
            change["after"].pop(key, None)
            yield key, dict(plan, resource_changes=items)
    for kind in ("aws_network_interface_sg_attachment", "aws_new_attachment"):
        item = dict(type=kind, mode="managed", address=kind+".extra",
                    change=dict(actions=["create"], after={}, after_unknown={"network_interface_id": True}))
        yield kind, dict(plan, resource_changes=plan["resource_changes"]+[item])


def main():
    with tempfile.TemporaryDirectory() as tmp:
        base, env = policy.sandbox(Path(tmp))
        clean = policy.inspect(base, env, "endpoints")
        for name, plan in malformed(clean):
            try:
                policy.check(plan, True)
            except policy.Incomplete as error:
                print("INCOMPLETE model", name, error)
            else:
                raise AssertionError(name)
        for data in ("{", "null", "{}", "[]"):
            try:
                policy.decode(data)
            except policy.Incomplete:
                print("INCOMPLETE stream", data)
            else:
                raise AssertionError("invalid stream")
        for name, files in samples(base):
            folder = Path(tmp) / name
            shutil.copytree(base, folder)
            for path, text in files.items():
                (folder / path).write_text(text)
            stage = name.split("_")[0] if name.startswith(("prod_", "dev_", "staging_")) else "test"
            mode = "single_nat" if name == "dev_admin" else "endpoints"
            print("RUN", name, stage, mode)
            try:
                policy.inspect(folder, env, mode, stage=stage)
            except policy.Incomplete as error:
                if not name.startswith("unknown_") or not str(error).startswith("unknown "):
                    raise
                print("INCOMPLETE", name, error)
            except policy.Violation as error:
                if name.startswith("unknown_"):
                    raise
                print("VIOLATION", name, error)
            else:
                raise AssertionError("Undetected mutation " + name)


if __name__ == "__main__":
    main()
