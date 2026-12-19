locals {
  stores = merge(tomap(var.buckets), local.backup_store)
  envs   = merge({ dev = "nonproduction", test = "nonproduction", staging = "nonproduction" }, var.enable_production ? { prod = "production" } : {})
  keys   = { for env, group in local.envs : env => "terraform-project-4/${env}/terraform.tfstate" }
  arns   = { for group, name in local.stores : group => "arn:aws:s3:::${name}" }
}
resource "aws_s3_bucket" "state" {
  for_each      = local.stores
  bucket        = each.value
  force_destroy = false
  tags          = { Project = "terraform-project-4", Boundary = each.key }
  lifecycle {
    prevent_destroy = true
  }
}
resource "aws_s3_bucket_versioning" "state" {
  for_each = local.stores
  bucket   = aws_s3_bucket.state[each.key].id
  versioning_configuration {
    status = "Enabled"
  }
}
