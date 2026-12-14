##############################################
# Dev Environment Variables
##############################################

region      = "us-east-1"
environment = "dev"

# Supply network_mode and outbound_mode explicitly with the corresponding
# zone IDs (managed) or VPC and subnet IDs (existing) in a private var-file.

# ECS Configuration
app_cpu       = 256
app_memory    = 512
desired_count = 1

# Secret (use ARN of secret in AWS Secrets Manager)

# Set a complete ARN in a private override to enable injection.
app_secret_arn = ""