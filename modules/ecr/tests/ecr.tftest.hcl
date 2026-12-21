mock_provider "aws" {
  override_during = plan
  mock_resource "aws_ecr_repository" {
    defaults = {
      repository_url = "123456789012.dkr.ecr.us-east-1.amazonaws.com/webapp-test"
      arn            = "arn:aws:ecr:us-east-1:123456789012:repository/webapp-test"
    }
  }
}

variables {
  repository_name = "webapp-test"
  tags            = { Name = "ecr-webapp-test", Environment = "test" }
}

run "repository_contract" {
  command = plan
  assert {
    condition     = aws_ecr_repository.app_repo.name == var.repository_name && aws_ecr_repository.app_repo.tags == var.tags
    error_message = "Name or tags changed."
  }
  assert {
    condition     = aws_ecr_repository.app_repo.image_tag_mutability == "IMMUTABLE" && !aws_ecr_repository.app_repo.force_delete
    error_message = "Repository protections changed."
  }
  assert {
    condition     = aws_ecr_repository.app_repo.image_scanning_configuration[0].scan_on_push && aws_ecr_repository.app_repo.encryption_configuration[0].encryption_type == "AES256"
    error_message = "Scanning or encryption changed."
  }
  assert {
    condition     = output.repository_url == "123456789012.dkr.ecr.us-east-1.amazonaws.com/webapp-test" && output.repository_arn == "arn:aws:ecr:us-east-1:123456789012:repository/webapp-test"
    error_message = "Repository identity outputs changed."
  }
}

run "empty" {
  command = plan
  variables {
    repository_name = ""
  }
  expect_failures = [var.repository_name]
}

run "blank" {
  command = plan
  variables {
    repository_name = "  "
  }
  expect_failures = [var.repository_name]
}

run "padded" {
  command = plan
  variables {
    repository_name = " webapp-test"
  }
  expect_failures = [var.repository_name]
}

run "dev_retains_aes" {
  command = plan
  variables {
    repository_name = "webapp-dev"
  }
  assert {
    condition     = aws_ecr_repository.app_repo.encryption_configuration[0].encryption_type == "AES256" && var.kms_key_arn == null
    error_message = "Dev must retain AES256."
  }
}

run "dev_rejects_kms" {
  command = plan
  variables {
    repository_name = "webapp-dev"
    kms_key_arn     = "arn:aws:kms:us-east-1:123456789012:key/22222222-2222-2222-2222-222222222222"
  }
  expect_failures = [var.kms_key_arn]
}

run "new_repo_explicit_key" {
  command = plan
  variables {
    kms_key_arn = "arn:aws:kms:us-east-1:123456789012:key/22222222-2222-2222-2222-222222222222"
  }
  assert {
    condition     = aws_ecr_repository.app_repo.encryption_configuration[0].encryption_type == "KMS" && aws_ecr_repository.app_repo.encryption_configuration[0].kms_key == var.kms_key_arn
    error_message = "KMS must use the exact supplied key."
  }
  assert {
    condition     = aws_ecr_repository.app_repo.image_tag_mutability == "IMMUTABLE" && !aws_ecr_repository.app_repo.force_delete && aws_ecr_repository.app_repo.image_scanning_configuration[0].scan_on_push
    error_message = "KMS must preserve repository protections."
  }
}

run "short_key_rejected" {
  command = plan
  variables {
    kms_key_arn = "arn:aws:kms:us-east-1:123456789012:key/22222222-2222-2222-222222222222"
  }
  expect_failures = [var.kms_key_arn]
}

run "alias_rejected" {
  command = plan
  variables {
    kms_key_arn = "arn:aws:kms:us-east-1:123456789012:alias/aws/ecr"
  }
  expect_failures = [var.kms_key_arn]
}
