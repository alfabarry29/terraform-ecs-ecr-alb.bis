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
