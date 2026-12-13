##############################################
# Variables
##############################################

variable "region" {
  description = "AWS region to deploy resources"
  type        = string
}


variable "environment" {
  description = "Deployment environment name (e.g. dev, stage, prod)"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID for ECS and ALB resources. Leave empty to use the default VPC."
  type        = string
  default     = ""
}

variable "public_subnets" {
  description = "List of public subnet IDs for ALB. Leave empty to use subnets from the selected VPC."
  type        = list(string)
  default     = []
}

variable "alb_sg_id" {
  description = "Security group ID for ALB"
  type        = string
  default     = ""
}

variable "app_sg_id" {
  description = "Security group ID for ECS tasks"
  type        = string
  default     = ""
}

variable "cpu_architecture" {
  description = "Linux CPU architecture for both the Fargate task and its frontend image."
  type        = string
  default     = "X86_64"
  nullable    = false

  validation {
    condition     = contains(["X86_64", "ARM64"], var.cpu_architecture)
    error_message = "cpu_architecture must be X86_64 or ARM64."
  }
}

variable "app_cpu" {
  description = "CPU units for the ECS task definition"
  type        = number
  default     = 256
}

variable "app_memory" {
  description = "Memory in MB for the ECS task definition"
  type        = number
  default     = 512
}

variable "image_tag" {
  description = "Image tag to deploy from ECR"
  type        = string
  default     = "latest"
}

variable "app_secret_arn" {
  description = "ARN of the AWS Secrets Manager secret for environment variables"
  type        = string
  default     = ""
  sensitive   = true
}

variable "desired_count" {
  description = "Desired number of ECS tasks"
  type        = number
  default     = 1
}