variable "network_mode" {
  type     = string
  nullable = false
}

variable "outbound_mode" {
  type     = string
  nullable = false
}

variable "vpc_id" {
  type     = string
  nullable = false
}

variable "cpu_architecture" {
  type     = string
  nullable = false
}

variable "app_secret_arn" {
  type      = string
  sensitive = true
  nullable  = false
}

variable "region" {
  type     = string
  nullable = false
}

variable "environment" {
  type     = string
  nullable = false
}

variable "account_id" {
  type     = string
  nullable = false
}

variable "managed_zone_ids" {
  type     = list(string)
  nullable = false
}

variable "public_subnets" {
  type     = list(string)
  nullable = false
}

variable "private_subnets" {
  type     = list(string)
  nullable = false
}

variable "managed_cidrs" {
  type     = object({ vpc = string, public = tuple([string, string]), private = tuple([string, string]) })
  nullable = false
}

variable "existing_network_review" {
  type = object({ path = string, sha256 = string })
}

variable "desired_count" {
  type     = number
  nullable = false
}

variable "common_tags" {
  type     = map(string)
  nullable = false
}

variable "https" {
  type     = bool
  nullable = false
}

variable "secrets_regions" {
  type     = set(string)
  nullable = false
}

variable "review_context" {
  type     = object({ now = string, purpose = string })
  nullable = false
}
