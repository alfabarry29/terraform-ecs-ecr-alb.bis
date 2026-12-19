variable "owner" {
  type     = string
  nullable = false
  validation {
    condition     = can(regex("^[0-9]{12}$", var.owner))
    error_message = "Specify the twelve digit backend account."
  }
}

variable "enable_production" {
  type     = bool
  default  = false
  nullable = false
}

variable "buckets" {
  type     = map(string)
  nullable = false
  validation {
    condition = try(
      toset(keys(var.buckets)) == toset(var.enable_production ? ["nonproduction", "production"] : ["nonproduction"]) &&
      length(distinct(values(var.buckets))) == length(var.buckets) &&
    alltrue([for n in values(var.buckets) : can(regex("^saliou-tfstate-[a-z0-9-]{2,47}[a-z0-9]$", n)) && !strcontains(n, "--") && !endswith(n, "-s3alias")]), false)
    error_message = "Supply distinct valid bucket names for exactly the enabled stores."
  }
}

variable "production_key" {
  type    = string
  default = null
  validation {
    condition     = var.enable_production ? can(regex("^arn:aws:kms:us-east-1:${var.owner}:key/[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$", var.production_key)) : var.production_key == null
    error_message = "Supply a regional backend-account KMS key ARN only when production is enabled."
  }
}

variable "roles" {
  type     = map(string)
  nullable = false
  validation {
    condition = (
      toset(keys(var.roles)) == toset(var.enable_production ? ["dev", "test", "staging", "prod"] : ["dev", "test", "staging"]) &&
      alltrue([for arn in values(var.roles) : can(regex("^arn:aws:iam::${var.owner}:role/[A-Za-z0-9+=,.@_-]{1,64}$", arn))]) &&
      length(distinct([for arn in values(var.roles) : try(lower(arn), "")])) == length(var.roles)
    )
    error_message = "Use case-insensitively distinct backend account roles for exactly the enabled environments."
  }
}
