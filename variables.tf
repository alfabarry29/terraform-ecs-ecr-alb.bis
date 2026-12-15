##############################################
# Variables
##############################################

variable "region" {
  description = "Commercial AWS deployment region listed in regions.tf"
  nullable    = false
  type        = string
}


variable "environment" {
  nullable = false
  validation {
    condition     = contains(["dev", "test", "staging", "prod"], var.environment)
    error_message = "Use dev, test, staging or prod."
  }
  type = string
}

variable "cpu_architecture" {
  description = "Linux CPU architecture for both the Fargate task and its frontend image."
  type        = string
  default     = "X86_64"
  nullable    = false

  validation {
    condition     = contains(["X86_64", "ARM64"], var.cpu_architecture)
    error_message = "cpu_architecture must be X86_64 or ARM64."
  }
}

variable "app_cpu" {
  description = "CPU units for the ECS task definition"
  type        = number
  default     = 256
}

variable "app_memory" {
  description = "Memory in MB for the ECS task definition"
  type        = number
  default     = 512
}

variable "authorized_publication" {
  description = "One-run opt-in for the exact repository:tag shown by the release identity. Leave null for verification only."
  type        = string
  default     = null

  validation {
    condition     = var.authorized_publication == null || can(regex("^[0-9]{12}[.]dkr[.]ecr[.][a-z0-9-]+[.]amazonaws[.]com/[a-z0-9._/-]+:frontend-(amd64|arm64)-[0-9a-f]{64}$", var.authorized_publication))
    error_message = "Publication requires an exact private ECR repository URL and full source-based release tag."
  }
}

variable "rollback_release" {
  description = "Previously verified release to recheck and deploy without building. Supply the matching cpu_architecture."
  type = object({
    repository_url  = string
    tag             = string
    registry_digest = string
  })
  default = null

  validation {
    condition = var.rollback_release == null ? true : (
      can(regex("^frontend-(amd64|arm64)-[0-9a-f]{64}$", var.rollback_release.tag)) &&
      can(regex("^sha256:[0-9a-f]{64}$", var.rollback_release.registry_digest)) &&
      can(regex("^[0-9]{12}[.]dkr[.]ecr[.][a-z0-9-]+[.]amazonaws[.]com/[a-z0-9._/-]+$", var.rollback_release.repository_url))
    )
    error_message = "Rollback requires a private ECR URL, architecture-specific release tag and lowercase SHA-256 registry digest."
  }
}

variable "app_secret_arn" {
  description = "ARN of the AWS Secrets Manager secret for environment variables"
  type        = string
  default     = ""
  sensitive   = true
  nullable    = false

  # This stack uses commercial AWS endpoints and IAM ARNs. Accept full
  # Secrets Manager ARNs, not names, partial ARNs or JSON key selectors.
  validation {
    condition = var.app_secret_arn == "" || can(regex(
      "^arn:aws:secretsmanager:(af|ap|ca|eu|il|me|mx|sa|us)-(central|north|northeast|northwest|south|southeast|southwest|east|west)-[1-9][0-9]*:[0-9]{12}:secret:[A-Za-z0-9/_+=.@-]{1,512}-[A-Za-z0-9]{6}$",
      var.app_secret_arn
    ))
    error_message = "Supply an empty string or a full commercial Secrets Manager ARN with a 12-digit account, region and six-character secret suffix."
  }
}

variable "desired_count" {
  description = "Desired number of ECS tasks"
  type        = number
  default     = 1
}
