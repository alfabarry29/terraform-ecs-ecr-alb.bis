locals {
  execution_trust = {
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = { "aws:SourceAccount" = var.account_id }
        ArnLike      = { "aws:SourceArn" = "arn:aws:ecs:${var.region}:${var.account_id}:*" }
      }
    }]
  }
  execution_access = {
    Version = "2012-10-17"
    Statement = [
      # ECR tokens do not support repository-level resource constraints.
      { Effect = "Allow", Action = ["ecr:GetAuthorizationToken"], Resource = "*" },
      { Effect = "Allow", Action = ["ecr:BatchCheckLayerAvailability", "ecr:GetDownloadUrlForLayer", "ecr:BatchGetImage"], Resource = "arn:aws:ecr:${var.region}:${var.account_id}:repository/${var.repository_name}" },
      { Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "arn:aws:logs:${var.region}:${var.account_id}:log-group:${var.log_group_name}:log-stream:ecs/${var.application}/*" }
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
          "kms:ViaService"                  = "secretsmanager.${var.secret_region}.amazonaws.com"
          "kms:EncryptionContext:SecretARN" = var.app_secret_arn
        } }
    }])
  }
}

resource "aws_iam_policy" "execution" {
  name_prefix = "${var.application}-execution-${var.environment}-"
  policy      = jsonencode(local.execution_access)
  tags        = var.tags
}

resource "aws_iam_role" "ecs_task_execution_role" {
  name               = "ecsTaskExecutionRole-${var.environment}"
  assume_role_policy = jsonencode(local.execution_trust)
  tags               = var.tags
}

resource "aws_iam_role_policy_attachment" "ecs_task_execution_role_policy" {
  role       = aws_iam_role.ecs_task_execution_role.name
  policy_arn = aws_iam_policy.execution.arn
}

resource "aws_iam_policy" "ecs_task_secrets_policy" {
  count = var.secret_enabled ? 1 : 0

  name   = "ecsTaskSecretsPolicy-${var.environment}"
  policy = jsonencode(local.secret_access)
}

resource "aws_iam_role_policy_attachment" "ecs_task_secrets_attach" {
  count = var.secret_enabled ? 1 : 0

  role       = aws_iam_role.ecs_task_execution_role.name
  policy_arn = aws_iam_policy.ecs_task_secrets_policy[0].arn
}
