"""Check policy boundaries against one successful native, mocked production plan."""
from copy import deepcopy
import json
from pathlib import Path
import tempfile

import security_policy as policy


def check(plan):
    # Deliberately omit mode. Network bindings are mandatory for every caller.
    policy.check(plan, True, True, "prod", True, "managed_alias")


def cases():
    role = "module.iam.aws_iam_role.ecs_task_execution_role"
    task = "module.ecs.aws_ecs_task_definition.app_task"
    target = "module.edge.aws_lb_target_group.app_tg"
    yield role, "after_unknown", "inline_policy", True, policy.Unknown
    yield role, "after_unknown", "managed_policy_arns", [True], policy.Unknown
    yield role, "after_unknown", "assume_role_policy", True, policy.Unknown
    yield role, "after", "name", "other-role", policy.Violation
    yield "module.iam.aws_iam_policy.execution", "after", "arn", policy.IAM + "policy/alternate", policy.Violation
    yield "module.iam.aws_iam_policy.execution", "after", "policy", "{", policy.Malformed
    yield "module.iam.aws_iam_policy.execution", "after_unknown", "policy", True, policy.Unknown
    yield task, "after_unknown", "container_definitions", True, policy.Unknown
    yield target, "after", "vpc_id", "vpc-87654321", policy.Violation
    yield target, "after_unknown", "arn", True, policy.Unknown
    yield "aws_acm_certificate.app[0]", "after_unknown", "subject_alternative_names", True, policy.Unknown


def main():
    with tempfile.TemporaryDirectory() as tmp:
        base, env = policy.sandbox(Path(tmp))
        clean = policy.inspect(base, env, "endpoints", True, "prod", kms=True, profile="managed_alias")
    check(clean)
    for address, section, field, value, classification in cases():
        plan = deepcopy(clean)
        change, = [c["change"] for c in plan["resource_changes"] if c["address"] == address]
        if change[section].get(field) == value:
            raise AssertionError("Inactive " + field)
        change[section][field] = value
        expect(plan, field, classification)

    plan = deepcopy(clean)
    group, = [c for c in plan["resource_changes"] if c["type"] == "aws_lb_target_group"]
    plan["resource_changes"].append(dict(group, module_address="module.extra", address='module.extra.aws_lb_target_group.other["one"]'))
    expect(plan, "nested target", policy.Violation)
    for key, value in [("command", None), ("secrets", [])]:
        plan = deepcopy(clean)
        task, = [c["change"]["after"] for c in plan["resource_changes"] if c["type"] == "aws_ecs_task_definition"]
        container, = json.loads(task["container_definitions"])
        if key in container and container[key] == value:
            raise AssertionError("Inactive " + key)
        container[key] = value
        task["container_definitions"] = json.dumps([container])
        expect(plan, key, policy.Violation)


def expect(plan, field, classification):
    try:
        check(plan)
    except classification as error:
        print("PASS", field, type(error).__name__)
    else:
        raise AssertionError("Accepted " + field)


if __name__ == "__main__":
    main()
