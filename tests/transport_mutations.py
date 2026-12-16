"""Run isolated production security mutations. Terraform errors never count."""
from pathlib import Path
import shutil
import tempfile

import security_policy as policy
from security_mutations import samples, rule


def mutations(base):
    main = (base / "main.tf").read_text()
    tls = (base / "tls.tf").read_text()
    iam = (base / "modules/iam/main.tf").read_text()
    yield "public_task", {"modules/networking/extra.tf": rule("ingress", 80)}, "permission inventory"
    yield "egress", {"modules/networking/extra.tf": rule(port=None)}, "permission inventory"
    yield "no_https", {"tls.tf": tls.replace("local.https ? 1 : 0", "0")}, "listener inventory"
    forward = main.replace('local.https ? "redirect" : "forward"', '"forward"').replace(
        "local.https ? null : aws_lb_target_group", "aws_lb_target_group").replace(
        "local.https ? [1] : []", "[]")
    yield "http_forward", {"main.tf": forward}, "redirect"
    yield "missing_validation", {"tls.tf": tls.replace("aws_acm_certificate_validation.app[0].certificate_arn",
                                                        "aws_acm_certificate.app[0].arn")}, "validation edge"
    yield "obsolete_tls", {"tls.tf": tls.replace("var.tls_policy", '"ELBSecurityPolicy-2016-08"')}, "ssl_policy"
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
    yield "extra_listener", {"extra.tf": listener, "modules/networking/extra.tf": rule("ingress", 8080, group="alb_sg")}, "permission inventory"
    yield "backend", {"main.tf": main.replace("port        = 80", "port        = 8080")}, "port"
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
    yield "plaintext", {"main.tf": main.replace('name  = "ENV"', 'name  = "APP_SECRET"')}, "environment"
    yield "deletion", {"main.tf": main.replace("enable_deletion_protection = local.protected_env",
                                              "enable_deletion_protection = false")}, "enable_deletion_protection"


def inspect(base, env, graph=False):
    policy.inspect(base, env, "endpoints", secret=True, stage="prod", kms=True)
    if graph:
        dot = policy.execute(base, env, "graph")
        if '"aws_lb_listener.https" -> "aws_acm_certificate_validation.app"' not in dot:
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
