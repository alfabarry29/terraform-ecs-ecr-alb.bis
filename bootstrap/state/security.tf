resource "aws_s3_bucket_ownership_controls" "state" {
  for_each = local.stores
  bucket   = aws_s3_bucket.state[each.key].id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}
resource "aws_s3_bucket_public_access_block" "state" {
  for_each                = local.stores
  bucket                  = aws_s3_bucket.state[each.key].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  for_each = local.stores
  bucket   = aws_s3_bucket.state[each.key].id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = each.key == "production" ? "aws:kms" : "AES256"
      kms_master_key_id = each.key == "production" ? var.production_key : null
    }
  }
}
locals {
  deny_tls = { for g, arn in local.arns : g => {
    Sid       = "DenyInsecureTransport", Effect = "Deny", Principal = "*", Action = "s3:*", Resource = [arn, "${arn}/*"]
    Condition = { Bool = { "aws:SecureTransport" = "false" } }
  } }
  enforce_key = {
    Sid       = "RequireProductionKey", Effect = "Deny", Principal = "*", Action = "s3:PutObject", Resource = "${lookup(local.arns, "production", "")}/*"
    Condition = { StringNotEquals = { "s3:x-amz-server-side-encryption-aws-kms-key-id" = var.production_key } }
  }
}
resource "aws_s3_bucket_policy" "state" {
  for_each   = local.stores
  bucket     = aws_s3_bucket.state[each.key].id
  depends_on = [aws_s3_bucket_public_access_block.state, aws_s3_bucket_ownership_controls.state]
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = concat([local.deny_tls[each.key]], each.key == "production" ? [local.enforce_key] : [])
  })
}
