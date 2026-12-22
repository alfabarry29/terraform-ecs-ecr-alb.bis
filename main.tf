##############################################
# ECS Fargate Service with ALB + ECR + Secrets
# Project 3 — Tech Apricate Terraform Series
##############################################

#---------------------------------------------
# 1. ECR Repository
#---------------------------------------------
module "ecr" {
  source          = "./modules/ecr"
  repository_name = local.repository_name
  kms_key_arn     = var.ecr_kms_key_arn
  tags = merge(local.common_tags, {
    Name = "ecr-webapp-${local.env_suffix}"
  })
}

#---------------------------------------------
# 7. CloudWatch Log Group for ECS (create before task)
#---------------------------------------------
module "cloudwatch" {
  source            = "./modules/cloudwatch"
  log_group_name    = "/ecs/webapp-${local.env_suffix}"
  kms_key_arn       = var.cloudwatch_kms_key_arn
  retention_in_days = 7
  tags              = local.common_tags
}

#---------------------------------------------
# 4. ALB + Target Group + Listener
#---------------------------------------------
module "edge" {
  source                = "./modules/edge"
  name_suffix           = local.env_suffix
  alb_security_group_id = module.networking.alb_security_group_id
  public_subnet_ids     = module.networking.public_subnets
  vpc_id                = module.networking.vpc_id
  deletion_protection   = local.protected_env
  https_enabled         = local.https
  certificate_arn       = local.managed_cert ? aws_acm_certificate_validation.app[0].certificate_arn : local.cert.arn
  tls_policy            = var.tls_policy
  tags                  = local.common_tags
  security_guard_id     = terraform_data.security.id
}

module "ecs" {
  source = "./modules/ecs"

  environment              = local.env_suffix
  region                   = var.region
  cpu                      = var.app_cpu
  memory                   = var.app_memory
  cpu_architecture         = var.cpu_architecture
  desired_count            = var.desired_count
  image                    = local.verified_image
  app_secret_arn           = var.app_secret_arn
  secret_enabled           = local.has_secret_arn
  execution_role_arn       = module.iam.execution_role_arn
  log_group_name           = module.cloudwatch.log_group_name
  private_subnet_ids       = module.networking.private_subnets
  task_security_group_id   = module.networking.task_security_group_id
  target_group_arn         = module.edge.target_group_arn
  permissions_ready        = module.iam.permissions_ready
  listeners_ready          = module.edge.listeners_ready
  frontend_verification_id = null_resource.verified_frontend.id
  tags                     = local.common_tags
}
