"""Run isolated production security mutations. Terraform errors never count."""
from pathlib import Path
import shutil
import tempfile

import security_policy as policy
from security_mutations import samples, rule


def missing_https_files(base):
    """Remove only the HTTPS listener in a disposable mutation fixture."""
    main = "modules/edge/main.tf"
    outputs = "modules/edge/outputs.tf"
    source = (base / main).read_text()
    values = (base / outputs).read_text()
    count = "var.https_enabled ? 1 : 0"
    arn = "var.https_enabled ? aws_lb_listener.https[0].arn : null"
    if source.count(count) != 1 or values.count(arn) != 1:
        raise RuntimeError("Unexpected listener count or ARN output")
    # A singleton yields its ARN, zero listeners yield null, duplicates still fail.
    return {main: source.replace(count, "0"),
            outputs: values.replace(arn, "one(aws_lb_listener.https[*].arn)")}


def mutations(base):
    main = (base / "main.tf").read_text()
    ecs = (base / "modules/ecs/main.tf").read_text()
    edge = (base / "modules/edge/main.tf").read_text()
    iam = (base / "modules/iam/main.tf").read_text()
    yield "public_task", {"modules/networking/extra.tf": rule("ingress", 80)}, "permission inventory"
    yield "egress", {"modules/networking/extra.tf": rule(port=None)}, "permission inventory"
    yield "no_https", missing_https_files(base), "listener inventory"
    forward = edge.replace('var.https_enabled ? "redirect" : "forward"', '"forward"').replace(
        "var.https_enabled ? null : aws_lb_target_group", "aws_lb_target_group").replace(
        "var.https_enabled ? [1] : []", "[]")
    yield "http_forward", {"modules/edge/main.tf": forward}, "redirect"
    yield "missing_validation", {"main.tf": main.replace("aws_acm_certificate_validation.app[0].certificate_arn",
                                                        "aws_acm_certificate.app[0].arn")}, "validation edge"
    yield "obsolete_tls", {"modules/edge/main.tf": edge.replace("var.tls_policy", '"ELBSecurityPolicy-2016-08"')}, "ssl_policy"
    listener = '''
resource "aws_lb_listener" "extra" {
 load_balancer_arn=aws_lb.app_alb.arn
 port=8080
 protocol="HTTP"
 default_action {
   type="forward"
   target_group_arn=aws_lb_target_group.app_tg.arn
 }
}
'''
    yield "extra_listener", {"modules/edge/extra.tf": listener, "modules/networking/extra.tf": rule("ingress", 8080, group="alb_sg")}, "permission inventory"
    yield "backend", {"modules/edge/main.tf": edge.replace("port        = 80", "port        = 8080")}, "port"
    for name, files in samples(base):
        if name in ("ecs_group", "extra_lb", "eni_attachment"):
            yield name, files, {"ecs_group": "task groups", "extra_lb": "unapproved load balancer identity",
                                "eni_attachment": "unauthorized ENI resource"}[name]
    for name, text in [("wildcard_secret", iam.replace("Resource = var.app_secret_arn", 'Resource = "*"')),
                       ("wildcard_kms", iam.replace("Resource = var.secret_key_arn", 'Resource = "*"'))]:
        yield name, {"modules/iam/main.tf": text}, "module.iam.aws_iam_policy.ecs_task_secrets_policy[0]"
    yield "admin", {"extra.tf": '''
resource "aws_iam_role_policy_attachment" "extra" {
 role="ecsTaskExecutionRole-${var.environment}"
 policy_arn="arn:aws:iam::aws:policy/AdministratorAccess"
}
'''}, "IAM inventory"
    yield "trust", {"modules/iam/main.tf": iam.replace("ecs-tasks.amazonaws.com", "ec2.amazonaws.com")}, "module.iam.aws_iam_role.ecs_task_execution_role"
    yield "plaintext", {"modules/ecs/main.tf": ecs.replace('name  = "ENV"', 'name  = "APP_SECRET"')}, "environment"
    yield "deletion", {"modules/edge/main.tf": edge.replace("enable_deletion_protection = var.deletion_protection",
                                              "enable_deletion_protection = false")}, "enable_deletion_protection"


def inspect(base, env, graph=False):
    policy.inspect(base, env, "endpoints", secret=True, stage="prod", kms=True)
    if graph:
        dot = policy.execute(base, env, "graph")
        from remediation_mutations import reachable
        if "aws_acm_certificate_validation.app" not in reachable(dot, "module.edge.aws_lb_listener.https"):
            raise policy.Violation("validation edge")


def main():
    with tempfile.TemporaryDirectory() as tmp:
        base, env = policy.sandbox(Path(tmp))
        inspect(base, env, True)
        print("PASS production HTTPS with secret and customer key")
        for name, files, reason in mutations(base):
            folder = Path(tmp) / name
            shutil.copytree(base, folder)
            for path, content in files.items():
                (folder / path).write_text(content)
            try:
                inspect(folder, env, name == "missing_validation")
            except policy.Violation as error:
                if str(error) != reason:
                    raise
                print("VIOLATION", name, reason)
            else:
                raise AssertionError("Undetected " + name)


if __name__ == "__main__":
    main()
