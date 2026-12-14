##############################################
# Variables
##############################################

variable "region" {
  description = "AWS region to deploy resources"
  type        = string
}


variable "environment" {
  description = "Deployment environment name (e.g. dev, stage, prod)"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID for ECS and ALB resources. Leave empty to use the default VPC."
  type        = string
  default     = ""
}

variable "public_subnets" {
  description = "List of public subnet IDs for ALB. Leave empty to use subnets from the selected VPC."
  type        = list(string)
  default     = []
}

variable "alb_sg_id" {
  description = "Security group ID for ALB"
  type        = string
  default     = ""
}

variable "app_sg_id" {
  description = "Security group ID for ECS tasks"
  type        = string
  default     = ""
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
}

variable "desired_count" {
  description = "Desired number of ECS tasks"
  type        = number
  default     = 1
}