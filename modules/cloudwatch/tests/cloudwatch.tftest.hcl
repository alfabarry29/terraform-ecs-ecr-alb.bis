mock_provider "aws" {}

variables {
  log_group_name    = "/ecs/webapp-test"
  retention_in_days = 7
  tags              = { Environment = "test", Application = "webapp" }
}

run "preserve_group" {
  command = plan
  assert {
    condition     = aws_cloudwatch_log_group.ecs_log_group.kms_key_id == null
    error_message = "The default must omit the KMS key."
  }
  assert {
    condition     = aws_cloudwatch_log_group.ecs_log_group.name == "/ecs/webapp-test" && output.log_group_name == aws_cloudwatch_log_group.ecs_log_group.name
    error_message = "The group and output must retain the supplied name."
  }
  assert {
    condition     = aws_cloudwatch_log_group.ecs_log_group.retention_in_days == 7 && aws_cloudwatch_log_group.ecs_log_group.tags == var.tags
    error_message = "Retention or tags changed."
  }
}

run "alternate_inputs" {
  command = plan
  variables {
    log_group_name    = "/ecs/webapp-staging"
    kms_key_arn       = "arn:aws:kms:us-east-1:123456789012:key/11111111-1111-1111-1111-111111111111"
    retention_in_days = 14
    tags              = { Environment = "staging" }
  }
  assert {
    condition     = aws_cloudwatch_log_group.ecs_log_group.kms_key_id == var.kms_key_arn && var.kms_key_arn != null
    error_message = "The requested key must reach the log group."
  }
  assert {
    condition     = output.log_group_name == "/ecs/webapp-staging" && aws_cloudwatch_log_group.ecs_log_group.retention_in_days == 14 && aws_cloudwatch_log_group.ecs_log_group.tags == var.tags
    error_message = "The child must use caller inputs."
  }
}

run "empty" {
  command = plan
  variables {
    log_group_name = ""
  }
  expect_failures = [var.log_group_name]
}

run "blank" {
  command = plan
  variables {
    log_group_name = "  "
  }
  expect_failures = [var.log_group_name]
}

run "padded" {
  command = plan
  variables {
    log_group_name = " /ecs/example"
  }
  expect_failures = [var.log_group_name]
}

run "zero" {
  command = plan
  variables {
    retention_in_days = 0
  }
  expect_failures = [var.retention_in_days]
}

run "negative" {
  command = plan
  variables {
    retention_in_days = -1
  }
  expect_failures = [var.retention_in_days]
}

run "fractional" {
  command = plan
  variables {
    retention_in_days = 1.5
  }
  expect_failures = [var.retention_in_days]
}
