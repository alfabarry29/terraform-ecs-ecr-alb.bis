# Preserve all existing instances, including conditional secret grants.
moved {
  from = aws_iam_policy.execution
  to   = module.iam.aws_iam_policy.execution
}

moved {
  from = aws_iam_role.ecs_task_execution_role
  to   = module.iam.aws_iam_role.ecs_task_execution_role
}

moved {
  from = aws_iam_role_policy_attachment.ecs_task_execution_role_policy
  to   = module.iam.aws_iam_role_policy_attachment.ecs_task_execution_role_policy
}

moved {
  from = aws_iam_policy.ecs_task_secrets_policy
  to   = module.iam.aws_iam_policy.ecs_task_secrets_policy
}

moved {
  from = aws_iam_role_policy_attachment.ecs_task_secrets_attach
  to   = module.iam.aws_iam_role_policy_attachment.ecs_task_secrets_attach
}
