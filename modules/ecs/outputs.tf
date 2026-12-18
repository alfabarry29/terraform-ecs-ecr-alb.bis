output "cluster_name" {
  description = "ECS cluster name."
  value       = aws_ecs_cluster.app_cluster.name
}

output "service_name" {
  description = "ECS service name."
  value       = aws_ecs_service.app_service.name
}

output "task_definition_arn" {
  description = "Registered task definition ARN used by the service."
  value       = aws_ecs_task_definition.app_task.arn
}
