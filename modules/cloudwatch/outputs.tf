output "log_group_name" {
  description = "Log group name for ECS and execution role permissions."
  value       = aws_cloudwatch_log_group.ecs_log_group.name
}
