module "networking" {
  source = "./modules/networking"

  network_mode            = var.network_mode
  outbound_mode           = var.outbound_mode
  vpc_id                  = var.vpc_id
  cpu_architecture        = var.cpu_architecture
  app_secret_arn          = var.app_secret_arn
  region                  = var.region
  environment             = var.environment
  account_id              = local.account
  managed_zone_ids        = var.managed_zone_ids
  public_subnets          = var.public_subnets
  private_subnets         = var.private_subnets
  managed_cidrs           = var.managed_cidrs
  existing_network_review = var.existing_network_review
  desired_count           = var.desired_count
  common_tags             = local.common_tags
  https                   = local.https
  secrets_regions         = local.secrets_regions
  review_context          = module.review_context
}
