variable "repository_name" {
  description = "Environment-specific repository name."
  type        = string
  nullable    = false

  validation {
    condition     = trimspace(var.repository_name) != "" && trimspace(var.repository_name) == var.repository_name
    error_message = "Supply a nonblank repository name without surrounding whitespace."
  }
}

variable "tags" {
  description = "Complete repository tags, including Name."
  type        = map(string)
  nullable    = false
}

variable "kms_key_arn" {
  description = "Creation-only key ARN for a new repository. Keep null for AES256. Verify the key, region and grants before creation. Never change encryption on an existing repository."
  type        = string
  default     = null

  validation {
    condition     = var.kms_key_arn == null ? true : can(regex("^arn:aws:kms:[a-z0-9-]+:[0-9]{12}:key/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}|mrk-[0-9a-f]{32})$", var.kms_key_arn))
    error_message = "Supply a full KMS key ARN or null."
  }

  validation {
    condition     = var.repository_name != "webapp-dev" || var.kms_key_arn == null
    error_message = "The retained webapp-dev repository must remain on AES256."
  }
}
