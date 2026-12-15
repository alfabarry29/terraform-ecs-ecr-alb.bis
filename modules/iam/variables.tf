variable "application" {
  description = "Container name and execution policy prefix."
  type        = string
  nullable    = false
}

variable "environment" {
  description = "Validated deployment suffix."
  type        = string
  nullable    = false
}

variable "account_id" {
  description = "Deployment account from the root caller identity."
  type        = string
  nullable    = false
}

variable "region" {
  description = "Commercial AWS region for ECS, ECR and CloudWatch."
  type        = string
  nullable    = false
}

variable "repository_name" {
  description = "Exact ECR repository name used for pulls."
  type        = string
  nullable    = false
}

variable "log_group_name" {
  description = "Name of the root-owned ECS log group."
  type        = string
  nullable    = false
}

variable "secret_enabled" {
  description = "Non-sensitive presence flag derived from the selected secret."
  type        = bool
  nullable    = false
}

variable "app_secret_arn" {
  description = "Validated secret reference, or empty when disabled."
  type        = string
  nullable    = false
  sensitive   = true
}

variable "secret_region" {
  description = "Region of the selected secret for the KMS service condition."
  type        = string
  nullable    = false
}

variable "secret_key_arn" {
  description = "Optional customer key ARN in the secret region."
  type        = string
  nullable    = false
}

variable "tags" {
  description = "Common workload tags."
  type        = map(string)
  nullable    = false
}
