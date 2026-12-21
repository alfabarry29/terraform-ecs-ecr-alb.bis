variable "cloudwatch_kms_key_arn" {
  description = "Optional existing symmetric KMS key ARN for ECS logs. Verify the regional CloudWatch Logs key policy before use. Null retains service encryption."
  type        = string
  default     = null

  validation {
    condition = var.cloudwatch_kms_key_arn == null ? true : startswith(
      var.cloudwatch_kms_key_arn,
      "arn:aws:kms:${var.region}:${data.aws_caller_identity.current.account_id}:key/"
    )
    error_message = "Use a KMS key in the workload account and region."
  }
}
