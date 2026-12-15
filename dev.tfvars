##############################################
# Dev Environment Variables
##############################################

# Development settings only. This file deliberately does not choose the
# deployment environment: pass -var environment=dev (or TF_VAR_environment=dev).
# input_profile binds these settings to dev, so selecting this file together
# with any other environment is rejected instead of silently downgrading it.
input_profile = "dev"

region = "us-east-1"

# Supply network_mode and outbound_mode explicitly with the corresponding
# zone IDs (managed) or VPC and subnet IDs (existing) in a private var-file.

# ECS Configuration
app_cpu       = 256
app_memory    = 512
desired_count = 1

# Secret (use ARN of secret in AWS Secrets Manager)

# Set a complete ARN in a private override to enable injection.
app_secret_arn = ""

# Explicit HTTP training mode. Override for HTTPS.
certificate = { mode = "disabled" }
