
##############################################
# Data Sources
##############################################

# Get current AWS account details
data "aws_caller_identity" "current" {}

# Get region details
data "aws_region" "current" {}