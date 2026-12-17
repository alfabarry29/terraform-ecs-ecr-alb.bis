variable "name_suffix" {
  type     = string
  nullable = false
}

variable "alb_security_group_id" {
  type     = string
  nullable = false
}

variable "public_subnet_ids" {
  type     = list(string)
  nullable = false
}

variable "vpc_id" {
  type     = string
  nullable = false
}

variable "deletion_protection" {
  type     = bool
  nullable = false
}

variable "https_enabled" {
  type     = bool
  nullable = false
}

variable "certificate_arn" {
  type     = string
  nullable = false
}

variable "tls_policy" {
  type     = string
  nullable = false
}

variable "tags" {
  type     = map(string)
  nullable = false
}

variable "security_guard_id" {
  description = "ID of the root security guard used only by the load balancer."
  type        = string
  nullable    = false
}
