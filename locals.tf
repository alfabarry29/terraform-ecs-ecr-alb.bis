##############################################
# Locals
##############################################

locals {
  environment              = var.environment
  env_suffix               = lower(var.environment)
  effective_vpc_id         = var.vpc_id != "" ? var.vpc_id : data.aws_vpc.default.id
  effective_public_subnets = length(var.public_subnets) > 0 ? var.public_subnets : data.aws_subnets.public.ids
  has_secret_arn           = trimspace(var.app_secret_arn) != ""

  docker_platform = {
    X86_64 = "linux/amd64"
    ARM64  = "linux/arm64"
  }[var.cpu_architecture]

  common_tags = {
    Project     = "ECS-Fargate-ALB"
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}
