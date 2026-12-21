variable "log_group_name" {
  description = "Physical name of the ECS application log group."
  type        = string
  nullable    = false

  validation {
    condition     = trimspace(var.log_group_name) != "" && trimspace(var.log_group_name) == var.log_group_name
    error_message = "Supply a nonblank log group name without surrounding whitespace."
  }
}

variable "retention_in_days" {
  description = "Positive retention period in days for application logs."
  type        = number
  nullable    = false

  validation {
    condition     = var.retention_in_days > 0 && floor(var.retention_in_days) == var.retention_in_days
    error_message = "Retention must be a positive whole number of days."
  }
}

variable "tags" {
  description = "Tags supplied by the root module."
  type        = map(string)
  nullable    = false
}

variable "kms_key_arn" {
  description = "Existing symmetric KMS key ARN for log encryption, or null for service encryption."
  type        = string
  default     = null

  validation {
    condition     = var.kms_key_arn == null ? true : can(regex("^arn:aws:kms:[a-z0-9-]+:[0-9]{12}:key/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}|mrk-[0-9a-f]{32})$", var.kms_key_arn))
    error_message = "Use a full KMS key ARN. Aliases, blank values and bare key IDs are invalid."
  }
}
