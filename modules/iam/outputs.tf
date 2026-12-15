output "execution_role_arn" {
  description = "ECS task execution role, distinct from an application task role."
  value       = aws_iam_role.ecs_task_execution_role.arn
}

output "permissions_ready" {
  description = "Attachment ordering and expected grant counts. IAM propagation requires a separate operational check."
  value = (
    length(aws_iam_policy.ecs_task_secrets_policy) == (var.secret_enabled ? 1 : 0) &&
    length(aws_iam_role_policy_attachment.ecs_task_secrets_attach) == (var.secret_enabled ? 1 : 0)
  )
  depends_on = [
    aws_iam_role_policy_attachment.ecs_task_execution_role_policy,
    aws_iam_role_policy_attachment.ecs_task_secrets_attach
  ]
}
