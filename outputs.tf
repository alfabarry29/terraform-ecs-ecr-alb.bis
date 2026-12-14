##############################################
# Outputs
##############################################

output "ecr_repository_url" {
  description = "ECR Repository URL"
  value       = aws_ecr_repository.app_repo.repository_url
}

output "ecs_cluster_name" {
  description = "ECS Cluster name"
  value       = aws_ecs_cluster.app_cluster.name
}

output "alb_dns_name" {
  description = "ALB DNS name"
  value       = aws_lb.app_alb.dns_name
}

output "service_name" {
  description = "ECS Service name"
  value       = aws_ecs_service.app_service.name
}

output "task_role_arn" {
  description = "Task Execution Role ARN"
  value       = aws_iam_role.ecs_task_execution_role.arn
}

# Capture these fields before a rollout. They can be passed back as rollback_release.
output "frontend_release" {
  description = "Selected ECR release. Registry digest is distinct from a local Docker ID."
  value = {
    repository_url  = local.repository_url
    tag             = local.release_tag
    registry_digest = local.release_digest
    platform        = local.docker_platform
  }
  depends_on = [null_resource.verified_frontend]
}
