variable "owner" {
  type     = string
  nullable = false
  validation {
    condition     = can(regex("^[0-9]{12}$", var.owner))
    error_message = "Specify the twelve digit backend account."
  }
}

variable "buckets" {
  type     = object({ production = string, nonproduction = string })
  nullable = false
  validation {
    condition = try(var.buckets.production != var.buckets.nonproduction && alltrue([
      for n in values(var.buckets) : can(regex("^saliou-tfstate-[a-z0-9-]{2,47}[a-z0-9]$", n)) && !strcontains(n, "--") && !endswith(n, "-s3alias")
    ]), false)
    error_message = "Use distinct saliou-tfstate- bucket names with simple lowercase suffixes."
  }
}
variable "production_key" {
  type     = string
  nullable = false
  validation {
    condition     = can(regex("^arn:aws:kms:us-east-1:${var.owner}:key/[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$", var.production_key))
    error_message = "Production requires a regional KMS key ARN in the backend account."
  }
}
variable "roles" {
  type     = map(string)
  nullable = false
  validation {
    condition     = length(var.roles) == 4 && alltrue([for env in ["dev", "test", "staging", "prod"] : can(regex("^arn:aws:iam::${var.owner}:role/[A-Za-z0-9+=,.@_-]{1,64}$", var.roles[env]))]) && length(distinct([for arn in values(var.roles) : try(lower(arn), "")])) == 4
    error_message = "Use four distinct (case-insensitive) backend-account role ARNs for dev, test, staging and prod."
  }
}
