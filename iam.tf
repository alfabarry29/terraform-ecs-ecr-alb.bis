# Keep account, region, secret selection and naming at the workload boundary.
module "iam" {
  source          = "./modules/iam"
  application     = "webapp"
  environment     = local.env_suffix
  account_id      = local.account
  region          = var.region
  repository_name = local.repository_name
  log_group_name  = aws_cloudwatch_log_group.ecs_log_group.name
  secret_enabled  = nonsensitive(local.has_secret_arn)
  app_secret_arn  = var.app_secret_arn
  secret_region   = local.secret_region
  secret_key_arn  = var.secret_key_arn
  tags            = local.common_tags
}
