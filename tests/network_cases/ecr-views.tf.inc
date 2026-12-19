output "repository_contract" {
  value = {
    image_tag_mutability         = aws_ecr_repository.app_repo.image_tag_mutability
    force_delete                 = aws_ecr_repository.app_repo.force_delete
    image_scanning_configuration = aws_ecr_repository.app_repo.image_scanning_configuration
    encryption_configuration     = aws_ecr_repository.app_repo.encryption_configuration
  }
}
