# The same relative path + content framing is used by scripts/release.py.
locals {
  input_policy = jsondecode(file("${path.module}/scripts/build-inputs.json"))
  build_inputs = sort(concat([
    "scripts/build-inputs.json", "scripts/release.py",
    "scripts/deploy.sh", "scripts/build-and-push.sh"
    ], [
    for name in fileset(path.module, "frontend/**") : name
    if can(regex(local.input_policy.include, name)) && !can(regex(local.input_policy.exclude, lower(name)))
  ]))
  source_sha256 = sha256(join("\n", concat([local.docker_platform], [
    for name in local.build_inputs : "${name}:${filesha256("${path.module}/${name}")}"
  ])))
  tag_prefix      = "frontend-${trimprefix(local.docker_platform, "linux/")}-"
  source_tag      = "${local.tag_prefix}${local.source_sha256}"
  release_tag     = var.rollback_release == null ? local.source_tag : var.rollback_release.tag
  repository_name = "webapp-${local.env_suffix}"
  repository_url  = module.ecr.repository_url
  publish         = var.authorized_publication != null
  release_digest  = local.publish ? data.aws_ecr_image.published[0].image_digest : data.aws_ecr_image.existing[0].image_digest
  verified_image  = "${local.repository_url}@${local.release_digest}"
}

# Retain the existing resource address. No credentials or write operation by default.
resource "null_resource" "frontend_image" {
  triggers = merge({
    platform   = local.docker_platform
    repository = local.repository_url
    tag        = local.release_tag
    publish    = tostring(local.publish)
  }, var.ecr_kms_key_arn == null ? {} : { ecr_key = var.ecr_kms_key_arn })

  lifecycle {
    precondition {
      condition = !local.publish || (
        var.rollback_release == null && var.authorized_publication == "${local.repository_url}:${local.source_tag}"
      )
      error_message = "Authorize the exact current repository:tag. Publication cannot be combined with rollback."
    }
    precondition {
      condition = var.rollback_release == null ? true : (
        var.rollback_release.repository_url == local.repository_url && startswith(local.release_tag, local.tag_prefix)
      )
      error_message = "Rollback repository and platform must match this service."
    }
  }

  provisioner "local-exec" {
    command = local.publish ? "bash scripts/build-and-push.sh publish --platform \"$PLATFORM\" --repository \"$REPOSITORY\" --tag \"$TAG\" --authorize \"$APPROVAL\" $${ECR_KEY:+--expected-ecr-kms-key-arn \"$ECR_KEY\"}" : "true"
    environment = {
      ECR_KEY    = var.ecr_kms_key_arn == null ? "" : var.ecr_kms_key_arn
      PLATFORM   = self.triggers.platform
      REPOSITORY = self.triggers.repository
      TAG        = self.triggers.tag
      APPROVAL   = local.publish ? var.authorized_publication : ""
    }
  }
}

# Default and rollback plans must find an existing release before applying.
data "aws_ecr_image" "existing" {
  count           = local.publish ? 0 : 1
  repository_name = local.repository_name
  registry_id     = data.aws_caller_identity.current.account_id
  image_tag       = local.release_tag
}

# Only an explicitly approved publication can defer the lookup until after push.
data "aws_ecr_image" "published" {
  count           = local.publish ? 1 : 0
  repository_name = local.repository_name
  registry_id     = data.aws_caller_identity.current.account_id
  image_tag       = local.release_tag
  depends_on      = [null_resource.frontend_image]
}

# Bind verification to the exact manifest ECS will consume, including on rollback.
resource "null_resource" "verified_frontend" {
  triggers = merge({
    repository = local.repository_url
    tag        = local.release_tag
    platform   = local.docker_platform
    digest     = local.release_digest
  }, var.ecr_kms_key_arn == null ? {} : { ecr_key = var.ecr_kms_key_arn })

  depends_on = [null_resource.frontend_image]

  lifecycle {
    precondition {
      condition = can(regex("^sha256:[0-9a-f]{64}$", local.release_digest)) && (
        var.rollback_release == null ? true : local.release_digest == var.rollback_release.registry_digest
      )
      error_message = "ECR must return a valid registry manifest digest matching any rollback pin."
    }
  }

  provisioner "local-exec" {
    command = "bash scripts/build-and-push.sh verify --platform \"$PLATFORM\" --repository \"$REPOSITORY\" --tag \"$TAG\" --digest \"$DIGEST\" $${ECR_KEY:+--expected-ecr-kms-key-arn \"$ECR_KEY\"}"
    environment = {
      ECR_KEY    = var.ecr_kms_key_arn == null ? "" : var.ecr_kms_key_arn
      PLATFORM   = self.triggers.platform
      REPOSITORY = self.triggers.repository
      TAG        = self.triggers.tag
      DIGEST     = self.triggers.digest
    }
  }
}
