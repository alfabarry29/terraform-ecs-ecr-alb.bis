# Intentionally comment-only. Terraform loads this file automatically and its
# values outrank TF_VAR_* environment variables, so it must never select an
# environment, certificate, secret or protection setting. Any assignment here,
# and any *.auto.tfvars or terraform.tfvars.json file, is rejected at plan.
#
# Local training: terraform plan -var environment=dev -var-file=dev.tfvars \
#   -var-file=<private network inputs>.private.tfvars
