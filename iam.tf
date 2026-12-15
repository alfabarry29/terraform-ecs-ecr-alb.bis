locals {
  execution_trust = {
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = { "aws:SourceAccount" = local.account }
        ArnLike      = { "aws:SourceArn" = "arn:aws:ecs:${var.region}:${local.account}:*" }
      }
    }]
  }
  execution_access = {
    Version = "2012-10-17"
    Statement = [
      # ECR tokens do not support repository-level resource constraints.
      { Effect = "Allow", Action = ["ecr:GetAuthorizationToken"], Resource = "*" },
      { Effect = "Allow", Action = ["ecr:BatchCheckLayerAvailability", "ecr:GetDownloadUrlForLayer", "ecr:BatchGetImage"], Resource = "arn:aws:ecr:${var.region}:${local.account}:repository/${local.repository_name}" },
      { Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "arn:aws:logs:${var.region}:${local.account}:log-group:${aws_cloudwatch_log_group.ecs_log_group.name}:log-stream:ecs/webapp/*" }
    ]
  }
  secret_access = {
    Version = "2012-10-17"
    Statement = concat([
      { Effect = "Allow", Action = ["secretsmanager:GetSecretValue"], Resource = var.app_secret_arn }
      ], var.secret_key_arn == "" ? [] : [{
        Effect   = "Allow"
        Action   = ["kms:Decrypt"]
        Resource = var.secret_key_arn
        Condition = { StringEquals = {
          "kms:ViaService"                  = "secretsmanager.${local.secret_region}.amazonaws.com"
          "kms:EncryptionContext:SecretARN" = var.app_secret_arn
        } }
    }])
  }
}

resource "aws_iam_policy" "execution" {
  name_prefix = "webapp-execution-${local.env_suffix}-"
  policy      = jsonencode(local.execution_access)
  tags        = local.common_tags
}
