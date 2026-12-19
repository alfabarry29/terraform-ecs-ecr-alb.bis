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
