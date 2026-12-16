locals {
  common_tags     = var.common_tags
  env_suffix      = lower(var.environment)
  has_secret_arn  = trimspace(var.app_secret_arn) != ""
  https           = var.https
  secrets_regions = var.secrets_regions
}
