# Review-only identity documents. No roles or grants are installed here.
locals {
  objects = { for env, g in local.envs : env => "${local.arns[g]}/${local.keys[env]}" }
  grants = { for env, g in local.envs : env => {
    Version = "2012-10-17"
    Statement = concat([
      { Sid = "List", Effect = "Allow", Action = ["s3:ListBucket"], Resource = local.arns[g], Condition = { StringLike = { "s3:prefix" = ["terraform-project-4/${env}/*"] } } },
      { Sid = "State", Effect = "Allow", Action = ["s3:GetObject", "s3:PutObject"], Resource = local.objects[env] },
      { Sid = "Lock", Effect = "Allow", Action = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"], Resource = "${local.objects[env]}.tflock" }
      ], env == "prod" ? [
      { Sid = "Key", Effect = "Allow", Action = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey"], Resource = var.production_key, Condition = { StringEquals = { "kms:ViaService" = "s3.us-east-1.amazonaws.com" } } }
    ] : [])
  } }
}
