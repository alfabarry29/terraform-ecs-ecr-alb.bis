variable "training_access" {
  description = "Optional same-account nonproduction roles and independent backup bucket."
  type        = object({ operator_arn = string, backup_bucket = string })
  default     = null
  validation {
    condition = var.training_access == null ? true : try(
      can(regex("^arn:aws:iam::${var.owner}:user/[a-zA-Z0-9+=,.@_-]{1,64}$", var.training_access.operator_arn)) &&
      can(regex("^saliou-tfbackup-[a-z0-9-]{2,47}[a-z0-9]$", var.training_access.backup_bucket)) &&
      !strcontains(var.training_access.backup_bucket, "--") &&
      !endswith(var.training_access.backup_bucket, "-s3alias") &&
      !contains(values(var.buckets), var.training_access.backup_bucket) &&
      alltrue([for e in ["dev", "test", "staging"] : var.roles[e] == "arn:aws:iam::${var.owner}:role/SaliouTfStateWriter-${e}"]) &&
    alltrue([for arn in values(var.roles) : !contains(["salioutfbackupupload", "salioutfbackuprecovery"], lower(element(split("/", arn), 1)))]), false)
    error_message = "Use one same-account IAM user, a distinct backup bucket, and the three named nonproduction writer roles."
  }
}

locals {
  backup_store  = var.training_access == null ? {} : { backup = var.training_access.backup_bucket }
  backup_object = "arn:aws:s3:::${try(var.training_access.backup_bucket, "disabled")}/terraform-project-4/bootstrap/terraform.tfstate"
  writer_names  = { for e in ["dev", "test", "staging"] : e => "SaliouTfStateWriter-${e}" }
  access_names = var.training_access == null ? {} : merge(local.writer_names, {
    upload   = "SaliouTfBackupUpload"
    recovery = "SaliouTfBackupRecovery"
  })
  access_docs = merge({ for e in keys(local.writer_names) : e => jsonencode(local.grants[e]) }, {
    upload = jsonencode({
      Version   = "2012-10-17"
      Statement = [{ Effect = "Allow", Action = ["s3:PutObject"], Resource = local.backup_object }]
    })
    recovery = jsonencode({
      Version = "2012-10-17"
      Statement = [
        { Effect = "Allow", Action = ["s3:GetObjectVersion"], Resource = local.backup_object },
        { Effect = "Allow", Action = ["s3:ListBucketVersions"], Resource = lookup(local.arns, "backup", ""), Condition = { StringEquals = { "s3:prefix" = "terraform-project-4/bootstrap/terraform.tfstate" } } }
      ]
    })
  })
}

resource "aws_iam_role" "training" {
  for_each             = local.access_names
  name                 = each.value
  max_session_duration = 3600
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = var.training_access.operator_arn }
      Action    = "sts:AssumeRole"
      Condition = { Bool = { "aws:MultiFactorAuthPresent" = "true" } }
    }]
  })
}

resource "aws_iam_role_policy" "training" {
  for_each   = local.access_names
  name       = "SaliouTrainingAccess"
  role       = aws_iam_role.training[each.key].name
  policy     = local.access_docs[each.key]
  depends_on = [aws_s3_bucket_policy.state, aws_s3_bucket_versioning.state, aws_s3_bucket_server_side_encryption_configuration.state]
}
