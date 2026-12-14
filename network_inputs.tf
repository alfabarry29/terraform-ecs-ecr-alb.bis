variable "network_mode" {
  type        = string
  nullable    = false
  description = "Required. Existing reads a non-default VPC. Managed creates a dedicated VPC."
  validation {
    condition     = contains(["existing", "managed"], var.network_mode)
    error_message = "Choose existing or managed networking."
  }
}

variable "outbound_mode" {
  type        = string
  nullable    = false
  description = "Use existing for an external public NAT path. Managed options incur hourly charges."
  validation {
    condition     = contains(["existing", "endpoints", "single_nat", "nat_per_az"], var.outbound_mode)
    error_message = "Choose existing, endpoints, single_nat or nat_per_az."
  }
}

variable "vpc_id" {
  type        = string
  nullable    = false
  default     = ""
  description = "Explicit non-default VPC ID for existing networking only."
  validation {
    condition     = var.vpc_id == "" || can(regex("^vpc-([0-9a-f]{8}|[0-9a-f]{17})$", var.vpc_id))
    error_message = "Expected an AWS VPC ID."
  }
}

variable "managed_zone_ids" {
  type        = list(string)
  nullable    = false
  default     = []
  description = "Two ordered regional AZ IDs for managed networking. The first hosts a single NAT."
  validation {
    condition     = length(var.managed_zone_ids) == 0 || (length(distinct(var.managed_zone_ids)) == 2 && length(var.managed_zone_ids) == 2 && alltrue([for id in var.managed_zone_ids : can(regex("^[a-z0-9]+-az[0-9]+$", id))]))
    error_message = "Supply two distinct AZ IDs, not account-specific zone names."
  }
}

variable "public_subnets" {
  type        = list(string)
  nullable    = false
  default     = []
  description = "Two explicit public subnet IDs in the existing VPC, one per AZ."
  validation {
    condition     = length(var.public_subnets) == 0 || (length(var.public_subnets) == 2 && length(distinct(var.public_subnets)) == 2 && alltrue([for id in var.public_subnets : can(regex("^subnet-([0-9a-f]{8}|[0-9a-f]{17})$", id))]))
    error_message = "Provide exactly two distinct public subnet IDs."
  }
}

variable "private_subnets" {
  type        = list(string)
  nullable    = false
  default     = []
  description = "Two explicit private subnet IDs in the existing VPC, one per AZ."
  validation {
    condition     = length(var.private_subnets) == 0 || (length(var.private_subnets) == 2 && length(distinct(var.private_subnets)) == 2 && alltrue([for id in var.private_subnets : can(regex("^subnet-([0-9a-f]{8}|[0-9a-f]{17})$", id))]))
    error_message = "Provide exactly two distinct private subnet IDs."
  }
}

variable "managed_cidrs" {
  description = "Canonical IPv4 networks for a dedicated VPC. Confirm availability before deployment."
  type = object({
    vpc     = string
    public  = tuple([string, string])
    private = tuple([string, string])
  })
  nullable = false
  default = {
    vpc     = "10.0.0.0/16"
    public  = ["10.0.1.0/24", "10.0.2.0/24"]
    private = ["10.0.11.0/24", "10.0.12.0/24"]
  }
  validation {
    condition = try(alltrue([for c in concat([var.managed_cidrs.vpc], var.managed_cidrs.public, var.managed_cidrs.private) :
      can(cidrnetmask(c)) && split("/", c)[0] == cidrhost(c, 0) && can(regex("/(1[6-9]|2[0-8])$", c))
    ]), false)
    error_message = "Use aligned IPv4 CIDRs with /16 through /28 prefixes."
  }

  # Every supported prefix is /16 or longer. Compare its network to the
  # enclosing reserved block, including subnet-sized portions of multicast.
  validation {
    condition = try(alltrue([for reserved in ["0.0.0.0/8", "127.0.0.0/8", "169.254.0.0/16", "224.0.0.0/4"] :
      cidrhost(format("%s/%s", split("/", var.managed_cidrs.vpc)[0], split("/", reserved)[1]), 0) != cidrhost(reserved, 0)
    ]), false)
    error_message = "The VPC overlaps an AWS-prohibited IPv4 range."
  }
}

variable "existing_network_review" {
  description = "External network review JSON path and its independently approved SHA-256. Required for existing mode. Verify provenance and freshness separately."
  type        = object({ path = string, sha256 = string })
  default     = null
}
