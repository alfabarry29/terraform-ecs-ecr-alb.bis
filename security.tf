variable "certificate" {
  description = "Explicit disabled (training), existing ACM, or managed ACM with public Route 53 validation."
  type = object({
    mode     = string
    hostname = optional(string, "")
    arn      = optional(string, "")
    sans     = optional(set(string), [])
    zone_id  = optional(string, "")
    alias    = optional(bool, false)
  })
  nullable = false
  validation {
    condition     = try(contains(["disabled", "existing", "managed"], var.certificate.mode), false)
    error_message = "Choose disabled, existing or managed certificate mode."
  }
}

variable "tls_policy" {
  type     = string
  default  = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  nullable = false
  validation {
    condition     = var.tls_policy == "ELBSecurityPolicy-TLS13-1-2-2021-06"
    error_message = "Use the approved ALB TLS 1.2 and 1.3 policy."
  }
}

variable "secret_mode" {
  description = "Staging and production require required or disabled. Optional is for dev and test."
  type        = string
  default     = "optional"
  nullable    = false
  validation {
    condition     = contains(["optional", "required", "disabled"], var.secret_mode)
    error_message = "Choose optional, required or disabled secret mode."
  }
}

variable "input_profile" {
  description = "Environment an explicitly selected settings file was written for (dev.tfvars sets dev). Null when no profile file is used."
  type        = string
  default     = null
  validation {
    condition     = var.input_profile == null || try(contains(["dev", "test", "staging", "prod"], var.input_profile), false)
    error_message = "input_profile must be null or one of dev, test, staging or prod."
  }
}

variable "secret_key_arn" {
  description = "Existing customer-managed key for the injected secret. Empty uses service defaults."
  type        = string
  default     = ""
  nullable    = false
}

locals {
  # Automatically loaded definition files outrank TF_VAR_* and can silently
  # select another environment. Only a comment-only terraform.tfvars is allowed.
  automatic_inputs = setunion(
    fileset(path.root, "*.auto.tfvars"),
    fileset(path.root, "*.auto.tfvars.json"),
    fileset(path.root, "terraform.tfvars.json"),
    toset([for f in fileset(path.root, "terraform.tfvars") : f
      if !alltrue([for line in split("\n", file("${path.root}/${f}")) :
        trimspace(line) == "" || startswith(trimspace(line), "#") || startswith(trimspace(line), "//")
      ])
    ])
  )
  protected_env    = contains(["staging", "prod"], var.environment)
  cert             = var.certificate
  https            = local.cert.mode != "disabled"
  managed_cert     = local.cert.mode == "managed"
  zone_needed      = local.managed_cert || local.cert.alias
  account          = data.aws_caller_identity.current.account_id
  uuid             = "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"
  secret_region    = try(split(":", var.app_secret_arn)[3], "")
  secret_account   = try(split(":", var.app_secret_arn)[4], "")
  names            = setunion(toset([local.cert.hostname]), local.cert.sans)
  validation_names = toset([for n in local.names : trimprefix(n, "*.")])
  domain_pattern   = "^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?[.])+[a-z]{2,63}$"
}

# These gates precede both the load balancer and any certificate request.
resource "terraform_data" "security" {
  lifecycle {
    precondition {
      condition     = length(local.automatic_inputs) == 0
      error_message = "Automatically loaded variable files are not allowed. Keep terraform.tfvars comment-only and pass settings with -var-file."
    }
    precondition {
      condition     = var.input_profile == null || var.input_profile == var.environment
      error_message = "The selected settings file was written for a different environment. Pass a matching environment or profile file."
    }
    precondition {
      condition     = can(regex("^[0-9]{12}$", local.account))
      error_message = "The deployment account identity must be a known 12-digit AWS account."
    }
    precondition {
      # Cross-account secrets are outside the approved architecture.
      condition     = !local.has_secret_arn || local.secret_account == local.account
      error_message = "The application secret must belong to the deployment account. Cross-account secrets are not supported."
    }
    precondition {
      condition     = !local.protected_env || local.https
      error_message = "Staging and production require HTTPS."
    }
    precondition {
      condition = (!local.protected_env || var.secret_mode != "optional") && (
      var.secret_mode == "optional" || (var.secret_mode == "required") == local.has_secret_arn)
      error_message = "Select an explicit protected secret policy and match the secret ARN to the mode."
    }
    precondition {
      condition = var.secret_key_arn == "" || (local.has_secret_arn && can(regex(
        "^arn:aws:kms:${local.secret_region}:${local.account}:key/(${local.uuid}|mrk-[a-f0-9]{32})$", var.secret_key_arn
      )))
      error_message = "A secret key requires a secret and a deployment-account KMS key ARN in its region."
    }
    precondition {
      condition = local.https ? (
        can(regex(local.domain_pattern, local.cert.hostname)) && length(local.cert.hostname) <= 253 &&
        alltrue([for n in local.cert.sans : length(n) <= 253 && can(regex(local.domain_pattern, trimprefix(n, "*.")))]) &&
        !contains(local.cert.sans, local.cert.hostname)
      ) : local.cert.hostname == "" && !local.cert.alias
      error_message = "Supply a canonical application hostname only for HTTPS and distinct valid SANs."
    }
    precondition {
      condition = local.cert.mode == "existing" ? can(regex(
        "^arn:aws:acm:${var.region}:${local.account}:certificate/${local.uuid}$", local.cert.arn
      )) && data.aws_acm_certificate.existing[0].arn == local.cert.arn : local.cert.arn == ""
      error_message = "Existing certificates require the regional deployment-account ACM ARN. Other modes forbid it."
    }
    precondition {
      condition = (local.managed_cert ? length(local.cert.hostname) <= 64 : length(local.cert.sans) == 0) && (
      local.zone_needed ? can(regex("^Z[A-Z0-9]{1,31}$", local.cert.zone_id)) : local.cert.zone_id == "")
      error_message = "Managed ACM requires a short primary name. Specify a zone only for managed validation or an alias."
    }
  }
}
