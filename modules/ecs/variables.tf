variable "environment" {
  description = "Validated environment suffix used in ECS names and container environment."
  type        = string
  nullable    = false
}

variable "region" {
  description = "AWS region used by the task log configuration."
  type        = string
  nullable    = false
}

variable "cpu" {
  description = "Fargate task CPU units."
  type        = number
  nullable    = false
}

variable "memory" {
  description = "Fargate task memory in MiB."
  type        = number
  nullable    = false
}

variable "cpu_architecture" {
  description = "Linux CPU architecture for the Fargate task."
  type        = string
  nullable    = false
}

variable "desired_count" {
  description = "Desired number of Fargate tasks."
  type        = number
  nullable    = false

  validation {
    condition     = var.desired_count >= 0 && floor(var.desired_count) == var.desired_count
    error_message = "Desired count must be a nonnegative integer."
  }
}

variable "image" {
  description = "Verified ECR image reference pinned to its registry digest."
  type        = string
  nullable    = false
}

variable "app_secret_arn" {
  description = "Secrets Manager secret ARN, or empty when no secret is configured."
  type        = string
  sensitive   = true
  nullable    = false
}

variable "secret_enabled" {
  description = "Whether the task receives the configured application secret."
  type        = bool
  nullable    = false
}

variable "execution_role_arn" {
  description = "IAM execution role ARN for image pulls, logs, and secret retrieval."
  type        = string
  nullable    = false
}

variable "log_group_name" {
  description = "Root-owned CloudWatch log group for the task."
  type        = string
  nullable    = false
}

variable "private_subnet_ids" {
  description = "Private subnet IDs used for Fargate task placement."
  type        = list(string)
  nullable    = false

  validation {
    condition     = length(var.private_subnet_ids) > 0 && alltrue([for id in var.private_subnet_ids : try(length(trimspace(id)) > 0, false)])
    error_message = "Private subnet IDs must be provided and nonblank."
  }
}

variable "task_security_group_id" {
  description = "Security group attached to Fargate tasks."
  type        = string
  nullable    = false

  validation {
    condition     = length(trimspace(var.task_security_group_id)) > 0
    error_message = "Task security group ID must be nonblank."
  }
}

variable "target_group_arn" {
  description = "Edge module target group associated with the ECS service."
  type        = string
  nullable    = false
}

variable "permissions_ready" {
  description = "IAM module readiness signal for execution and optional secret grants."
  type        = bool
  nullable    = false
}

variable "listeners_ready" {
  description = "Edge module readiness signal for listeners and task security rules."
  type        = bool
  nullable    = false
}

variable "frontend_verification_id" {
  description = "Dependency token from verification of the selected frontend image."
  type        = string
  nullable    = false

  validation {
    condition     = length(trimspace(var.frontend_verification_id)) > 0
    error_message = "Frontend verification ID must be nonblank."
  }
}

variable "tags" {
  description = "Common workload tags."
  type        = map(string)
  nullable    = false
}
