mock_provider "aws" {}

variables {
  environment     = "prod"
  application     = "webapp"
  account_id      = "123456789012"
  region          = "us-east-1"
  repository_name = "webapp-prod"
  log_group_name  = "/ecs/webapp-prod"
  secret_enabled  = false
  app_secret_arn  = ""
  secret_key_arn  = ""
  secret_region   = ""
  tags            = { Environment = "prod" }
}

override_resource {
  target          = aws_iam_role.ecs_task_execution_role
  override_during = plan
  values          = { arn = "arn:aws:iam::123456789012:role/ecsTaskExecutionRole-prod" }
}

override_resource {
  target          = aws_iam_policy.execution
  override_during = plan
  values          = { arn = "arn:aws:iam::123456789012:policy/execution" }
}

run "trust_and_binding" {
  command = plan
  assert {
    condition = (
      aws_iam_role.ecs_task_execution_role.name == "ecsTaskExecutionRole-prod" &&
      output.execution_role_arn == "arn:aws:iam::123456789012:role/ecsTaskExecutionRole-prod" &&
      jsondecode(aws_iam_role.ecs_task_execution_role.assume_role_policy).Statement[0].Condition.StringEquals["aws:SourceAccount"] == "123456789012" &&
      aws_iam_role_policy_attachment.ecs_task_execution_role_policy.role == aws_iam_role.ecs_task_execution_role.name &&
      aws_iam_role_policy_attachment.ecs_task_execution_role_policy.policy_arn == "arn:aws:iam::123456789012:policy/execution"
    )
    error_message = "Execution identity, trust or attachment changed."
  }
  assert {
    condition = (
      output.permissions_ready && length(aws_iam_policy.ecs_task_secrets_policy) == 0 &&
      length(aws_iam_role_policy_attachment.ecs_task_secrets_attach) == 0
    )
    error_message = "Disabled mode must omit both secret resources."
  }
}

run "limited_logs_token" {
  command = plan
  assert {
    condition = (
      length(jsondecode(aws_iam_policy.execution.policy).Statement) == 3 &&
      jsondecode(aws_iam_policy.execution.policy).Statement[1].Resource == "arn:aws:ecr:us-east-1:123456789012:repository/webapp-prod" &&
      jsondecode(aws_iam_policy.execution.policy).Statement[2].Resource == "arn:aws:logs:us-east-1:123456789012:log-group:/ecs/webapp-prod:log-stream:ecs/webapp/*" &&
      jsondecode(aws_iam_policy.execution.policy).Statement[0].Resource == "*" &&
      jsondecode(aws_iam_policy.execution.policy).Statement[0].Action[0] == "ecr:GetAuthorizationToken"
    )
    error_message = "Pull, log stream or token permissions changed."
  }
}

run "narrow_secret_default_key" {
  command = plan
  variables {
    secret_enabled = true
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture-abc123"
    secret_region  = "us-east-1"
  }
  assert {
    condition = (
      output.permissions_ready && length(aws_iam_policy.ecs_task_secrets_policy) == 1 &&
      length(aws_iam_role_policy_attachment.ecs_task_secrets_attach) == 1 &&
      length(jsondecode(aws_iam_policy.ecs_task_secrets_policy[0].policy).Statement) == 1 &&
      jsondecode(aws_iam_policy.ecs_task_secrets_policy[0].policy).Statement[0].Resource == var.app_secret_arn
    )
    error_message = "Secret-only mode must grant exactly the selected ARN."
  }
}

run "same_account_secret_decrypt" {
  command = plan
  variables {
    secret_enabled = true
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture-abc123"
    secret_region  = "us-east-1"
    secret_key_arn = "arn:aws:kms:us-east-1:123456789012:key/22222222-2222-2222-2222-222222222222"
  }
  assert {
    condition = (
      output.permissions_ready &&
      jsondecode(aws_iam_policy.ecs_task_secrets_policy[0].policy).Statement[0].Resource == "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture-abc123" &&
      jsondecode(aws_iam_policy.ecs_task_secrets_policy[0].policy).Statement[1].Resource == var.secret_key_arn &&
      jsondecode(aws_iam_policy.ecs_task_secrets_policy[0].policy).Statement[1].Action[0] == "kms:Decrypt" &&
      local.secret_access.Statement[1].Condition.StringEquals["kms:ViaService"] == "secretsmanager.us-east-1.amazonaws.com" &&
      local.secret_access.Statement[1].Condition.StringEquals["kms:EncryptionContext:SecretARN"] == var.app_secret_arn
    )
    error_message = "Decryption must be bound to the selected key, service and secret."
  }
}
