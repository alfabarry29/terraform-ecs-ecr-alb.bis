mock_provider "aws" {}
variables {
  owner   = "123456789012"
  buckets = { nonproduction = "saliou-tfstate-training-example" }
  roles   = { for e in ["dev", "test", "staging"] : e => "arn:aws:iam::123456789012:role/example-${e}" }
}
run "training_default" {
  command = plan
  assert {
    condition = (
      !var.enable_production && var.production_key == null &&
      join(",", keys(aws_s3_bucket.state)) == "nonproduction" &&
      !aws_s3_bucket.state["nonproduction"].force_destroy &&
      one(aws_s3_bucket_versioning.state["nonproduction"].versioning_configuration).status == "Enabled" &&
      one(aws_s3_bucket_ownership_controls.state["nonproduction"].rule).object_ownership == "BucketOwnerEnforced" &&
      alltrue([for b in aws_s3_bucket_public_access_block.state : b.block_public_acls && b.block_public_policy && b.ignore_public_acls && b.restrict_public_buckets]) &&
      one(one(aws_s3_bucket_server_side_encryption_configuration.state["nonproduction"].rule).apply_server_side_encryption_by_default).sse_algorithm == "AES256" &&
      one(jsondecode(aws_s3_bucket_policy.state["nonproduction"].policy).Statement).Condition.Bool["aws:SecureTransport"] == "false"
    )
    error_message = "Expected one private, versioned training bucket with TLS and AES256."
  }
  assert {
    condition = (
      join(",", keys(output.backend_settings)) == "dev,staging,test" &&
      join(",", keys(output.writer_templates)) == "dev,staging,test" &&
      alltrue([for e, b in output.backend_settings : b.bucket == var.buckets.nonproduction && b.encrypt && b.use_lockfile && b.kms_key_id == null && b.key == "terraform-project-4/${e}/terraform.tfstate" && b.assume_role.role_arn == var.roles[e]]) &&
      alltrue([for e, w in output.writer_templates : length(jsondecode(w.policy).Statement) == 3 && !strcontains(w.policy, "kms:") && !strcontains(w.policy, "/prod/") && jsondecode(w.policy).Statement[2].Resource == "arn:aws:s3:::${var.buckets.nonproduction}/${output.backend_settings[e].key}.tflock"])
    )
    error_message = "Expected only dev, test and staging templates without KMS grants."
  }
}

run "extra_bucket" {
  command = plan
  variables {
    buckets = { nonproduction = "saliou-tfstate-training-example", production = "saliou-tfstate-prod-example" }
  }
  expect_failures = [var.buckets]
}

run "extra_role" {
  command = plan
  variables {
    roles = { for e in ["dev", "test", "staging", "prod"] : e => "arn:aws:iam::123456789012:role/example-${e}" }
  }
  expect_failures = [var.roles]
}

run "extra_key" {
  command = plan
  variables {
    production_key = "arn:aws:kms:us-east-1:123456789012:key/11111111-2222-3333-4444-555555555555"
  }
  expect_failures = [var.production_key]
}

run "collision" {
  command = plan
  variables {
    roles = { dev = "arn:aws:iam::123456789012:role/Writer", test = "arn:aws:iam::123456789012:role/writer", staging = "arn:aws:iam::123456789012:role/Stage" }
  }
  expect_failures = [var.roles]
}
