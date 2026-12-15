# Plan only. Fixture account and digest values are synthetic.
mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = { zone_ids = ["use1-az1", "use1-az2", "use1-az3"] }
  }
  override_during = plan
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
  mock_resource "aws_ecr_repository" {
    defaults = { repository_url = "123456789012.dkr.ecr.us-east-1.amazonaws.com/webapp-mock" }
  }
  mock_data "aws_ecr_image" {
    defaults = { image_digest = "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" }
  }
}
mock_provider "null" {}

variables {
  certificate            = { mode = "disabled" }
  region                 = "us-east-1"
  environment            = "test"
  network_mode           = "managed"
  outbound_mode          = "endpoints"
  managed_zone_ids       = ["use1-az1", "use1-az2"]
  app_secret_arn         = ""
  authorized_publication = null
  rollback_release       = null
}

run "read_only" {
  command = plan
  assert {
    condition = (
      !local.publish && length(data.aws_ecr_image.published) == 0 &&
      null_resource.frontend_image.triggers.publish == "false" &&
      aws_ecr_repository.app_repo.image_tag_mutability == "IMMUTABLE" &&
      !aws_ecr_repository.app_repo.force_delete &&
      aws_ecr_repository.app_repo.image_scanning_configuration[0].scan_on_push &&
      aws_ecr_repository.app_repo.encryption_configuration[0].encryption_type == "AES256"
    )
    error_message = "Default delivery must only read an existing immutable release."
  }
  assert {
    condition = (
      aws_ecs_task_definition.app_task.runtime_platform[0].cpu_architecture == "X86_64" &&
      local.release_tag == "frontend-amd64-${local.source_sha256}" &&
      null_resource.verified_frontend.triggers.digest == local.release_digest &&
      jsondecode(aws_ecs_task_definition.app_task.container_definitions)[0].image == "${local.repository_url}@${local.release_digest}"
    )
    error_message = "The task must use the checked registry digest."
  }
}

run "explicit_x86" {
  command = plan
  variables {
    cpu_architecture = "X86_64"
    desired_count    = 3
  }
  assert {
    condition     = null_resource.frontend_image.triggers.tag == run.read_only.frontend_release.tag
    error_message = "Scaling the service must not change the release."
  }
}

run "arm" {
  command = plan
  variables { cpu_architecture = "ARM64" }
  assert {
    condition = (
      aws_ecs_task_definition.app_task.runtime_platform[0].cpu_architecture == "ARM64" &&
      null_resource.frontend_image.triggers.platform == "linux/arm64" &&
      local.release_tag == "frontend-arm64-${local.source_sha256}" &&
      local.source_sha256 != trimprefix(run.read_only.frontend_release.tag, "frontend-amd64-")
    )
    error_message = "The release hash and Buildx platform must follow ECS."
  }
}

run "unsupported" {
  command = plan
  variables { cpu_architecture = "RISCV64" }
  expect_failures = [var.cpu_architecture]
}

run "authorized" {
  command = plan
  variables {
    authorized_publication = "${run.read_only.frontend_release.repository_url}:${run.read_only.frontend_release.tag}"
  }
  assert {
    condition     = length(data.aws_ecr_image.existing) == 0 && length(data.aws_ecr_image.published) == 1 && null_resource.frontend_image.triggers.publish == "true"
    error_message = "Only the authorized path can defer the image lookup."
  }
}

run "stale_approval" {
  command = plan
  variables {
    authorized_publication = "${run.arm.frontend_release.repository_url}:${run.arm.frontend_release.tag}"
  }
  expect_failures = [null_resource.frontend_image]
}

run "missing_digest" {
  command = plan
  override_data {
    target          = data.aws_ecr_image.existing[0]
    override_during = plan
    values          = { image_digest = "" }
  }
  expect_failures = [null_resource.verified_frontend]
}

run "rollback" {
  command = plan
  variables { rollback_release = run.read_only.frontend_release }
  assert {
    condition     = !local.publish && local.release_digest == run.read_only.frontend_release.registry_digest
    error_message = "Rollback must recheck the prior digest without publishing."
  }
}

run "replaced_tag" {
  command = plan
  variables { rollback_release = run.read_only.frontend_release }
  override_data {
    target          = data.aws_ecr_image.existing[0]
    override_during = plan
    values          = { image_digest = "sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" }
  }
  expect_failures = [null_resource.verified_frontend]
}
