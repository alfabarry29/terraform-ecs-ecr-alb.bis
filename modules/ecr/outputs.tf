output "repository_url" {
  description = "Registry URL of the repository."
  value       = aws_ecr_repository.app_repo.repository_url
}

output "repository_arn" {
  description = "ARN of the repository."
  value       = aws_ecr_repository.app_repo.arn
}
