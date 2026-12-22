variable "ecr_kms_key_arn" {
  description = "Optional existing key ARN for a new ECR repository. Keep null for AES256. Never change encryption on a retained repository."
  type        = string
  default     = null

  validation {
    condition = var.ecr_kms_key_arn == null ? true : startswith(
      var.ecr_kms_key_arn,
      "arn:aws:kms:${var.region}:${data.aws_caller_identity.current.account_id}:key/"
    )
    error_message = "Use an ECR key in the workload account and region."
  }

  validation {
    condition     = var.environment != "dev" || var.ecr_kms_key_arn == null
    error_message = "The retained dev repository must stay on AES256."
  }
}
