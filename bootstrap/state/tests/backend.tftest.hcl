mock_provider "aws" {}
variables {
  enable_production = true
  owner             = "123456789012"
  buckets           = { production = "saliou-tfstate-prod-example", nonproduction = "saliou-tfstate-training-example" }
  production_key    = "arn:aws:kms:us-east-1:123456789012:key/11111111-2222-3333-4444-555555555555"
  roles             = { for e in ["dev", "test", "staging", "prod"] : e => "arn:aws:iam::123456789012:role/example-${e}" }
}
run "private_versioned" {
  command = plan
  assert {
    condition     = length(aws_s3_bucket.state) == 2 && alltrue([for g, b in aws_s3_bucket.state : b.bucket == var.buckets[g] && b.force_destroy == false && one(aws_s3_bucket_versioning.state[g].versioning_configuration).status == "Enabled" && one(aws_s3_bucket_ownership_controls.state[g].rule).object_ownership == "BucketOwnerEnforced"])
    error_message = "Versioning, ownership or destruction setting changed."
  }
  assert {
    condition     = length(aws_s3_bucket_public_access_block.state) == 2 && alltrue([for b in aws_s3_bucket_public_access_block.state : b.block_public_acls && b.block_public_policy && b.ignore_public_acls && b.restrict_public_buckets])
    error_message = "Every bucket needs all public access blocks."
  }
}
run "encryption" {
  command = plan
  assert {
    condition     = one(one(aws_s3_bucket_server_side_encryption_configuration.state["production"].rule).apply_server_side_encryption_by_default).sse_algorithm == "aws:kms" && one(one(aws_s3_bucket_server_side_encryption_configuration.state["production"].rule).apply_server_side_encryption_by_default).kms_master_key_id == var.production_key && one(one(aws_s3_bucket_server_side_encryption_configuration.state["nonproduction"].rule).apply_server_side_encryption_by_default).sse_algorithm == "AES256"
    error_message = "Wrong bucket encryption."
  }
}
run "deny_insecure" {
  command = plan
  assert {
    condition     = alltrue([for g, p in aws_s3_bucket_policy.state : jsondecode(p.policy).Statement[0].Effect == "Deny" && jsondecode(p.policy).Statement[0].Condition.Bool["aws:SecureTransport"] == "false" && contains(jsondecode(p.policy).Statement[0].Resource, "arn:aws:s3:::${var.buckets[g]}/*")]) && jsondecode(aws_s3_bucket_policy.state["production"].policy).Statement[1].Condition.StringNotEquals["s3:x-amz-server-side-encryption-aws-kms-key-id"] == var.production_key
    error_message = "Missing transport or KMS requirement."
  }
}
run "bindings" {
  command = plan
  assert {
    condition     = length(output.backend_settings) == 4 && alltrue([for e, b in output.backend_settings : b.use_lockfile && b.encrypt && b.key == "terraform-project-4/${e}/terraform.tfstate" && b.bucket == (e == "prod" ? var.buckets.production : var.buckets.nonproduction) && b.assume_role.role_arn == var.roles[e] && b.kms_key_id == (e == "prod" ? var.production_key : null)])
    error_message = "Backend binding changed."
  }
}
run "permissions" {
  command = plan
  assert {
    condition     = length(output.writer_templates) == 4 && alltrue([for e, v in output.writer_templates : v.role == var.roles[e] && length(jsondecode(v.policy).Statement) == (e == "prod" ? 4 : 3) && jsondecode(v.policy).Statement[1].Resource == "arn:aws:s3:::${output.backend_settings[e].bucket}/terraform-project-4/${e}/terraform.tfstate" && join(",", jsondecode(v.policy).Statement[1].Action) == "s3:GetObject,s3:PutObject" && jsondecode(v.policy).Statement[2].Resource == "${jsondecode(v.policy).Statement[1].Resource}.tflock" && join(",", jsondecode(v.policy).Statement[2].Action) == "s3:GetObject,s3:PutObject,s3:DeleteObject"]) && jsondecode(output.writer_templates["prod"].policy).Statement[3].Resource == var.production_key
    error_message = "Review role scope, lock permissions and state deletion."
  }
}
run "duplicate" {
  command = plan
  variables {
    buckets = { production = "saliou-tfstate-same", nonproduction = "saliou-tfstate-same" }
  }
  expect_failures = [var.buckets]
}
run "uppercase" {
  command = plan
  variables {
    buckets = { production = "INVALID", nonproduction = "saliou-tfstate-demo" }
  }
  expect_failures = [var.buckets]
}
run "wrong_region" {
  command = plan
  variables {
    production_key = "arn:aws:kms:us-west-2:123456789012:key/11111111-2222-3333-4444-555555555555"
  }
  expect_failures = [var.production_key]
}
run "foreign_key" {
  command = plan
  variables {
    production_key = "arn:aws:kms:us-east-1:999999999999:key/11111111-2222-3333-4444-555555555555"
  }
  expect_failures = [var.production_key]
}
run "alias" {
  command = plan
  variables {
    production_key = "arn:aws:kms:us-east-1:123456789012:alias/demo"
  }
  expect_failures = [var.production_key]
}
run "blank" {
  command = plan
  variables {
    production_key = ""
  }
  expect_failures = [var.production_key]
}
run "missing_role" {
  command = plan
  variables {
    roles = {}
  }
  expect_failures = [var.roles]
}
run "shared_role" {
  command = plan
  variables {
    roles = { for e in ["dev", "test", "staging", "prod"] : e => "arn:aws:iam::123456789012:role/shared" }
  }
  expect_failures = [var.roles]
}
run "foreign_role" {
  command = plan
  variables {
    roles = { for e in ["dev", "test", "staging", "prod"] : e => "arn:aws:iam::999999999999:role/${e}" }
  }
  expect_failures = [var.roles]
}

run "case_collision" {
  command = plan
  variables {
    roles = {
      dev     = "arn:aws:iam::123456789012:role/StateWriter"
      test    = "arn:aws:iam::123456789012:role/WriterTest"
      staging = "arn:aws:iam::123456789012:role/WriterStaging"
      prod    = "arn:aws:iam::123456789012:role/statewriter"
    }
  }
  expect_failures = [var.roles]
}
