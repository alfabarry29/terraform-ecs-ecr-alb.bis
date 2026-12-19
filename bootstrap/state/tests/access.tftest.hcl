mock_provider "aws" {}
variables {
  owner   = "123456789012"
  buckets = { nonproduction = "saliou-tfstate-training-example" }
  roles   = { for e in ["dev", "test", "staging"] : e => "arn:aws:iam::123456789012:role/SaliouTfStateWriter-${e}" }
}
run "inert_default" {
  command = plan
  assert {
    condition     = length(aws_iam_role.training) == 0 && length(aws_iam_role_policy.training) == 0 && length(aws_s3_bucket.state) == 1
    error_message = "Opt-in required."
  }
}
run "same_account" {
  command = plan
  variables {
    training_access = { operator_arn = "arn:aws:iam::123456789012:user/Example", backup_bucket = "saliou-tfbackup-training-example" }
  }
  assert {
    condition = (
      join(",", keys(aws_s3_bucket.state)) == "backup,nonproduction" &&
      join(",", keys(output.backend_settings)) == "dev,staging,test" &&
      !aws_s3_bucket.state["backup"].force_destroy &&
      one(aws_s3_bucket_versioning.state["backup"].versioning_configuration).status == "Enabled" &&
      one(aws_s3_bucket_ownership_controls.state["backup"].rule).object_ownership == "BucketOwnerEnforced" &&
      aws_s3_bucket_public_access_block.state["backup"].block_public_acls && aws_s3_bucket_public_access_block.state["backup"].ignore_public_acls &&
      aws_s3_bucket_public_access_block.state["backup"].block_public_policy && aws_s3_bucket_public_access_block.state["backup"].restrict_public_buckets &&
      one(one(aws_s3_bucket_server_side_encryption_configuration.state["backup"].rule).apply_server_side_encryption_by_default).sse_algorithm == "AES256" &&
      one(jsondecode(aws_s3_bucket_policy.state["backup"].policy).Statement).Effect == "Deny" &&
      one(jsondecode(aws_s3_bucket_policy.state["backup"].policy).Statement).Condition.Bool["aws:SecureTransport"] == "false"
    )
    error_message = "Backup isolation or bucket controls changed."
  }
  assert {
    condition = (
      length(aws_iam_role.training) == 5 && length(aws_iam_role_policy.training) == 5 &&
      alltrue([for r in aws_iam_role.training : one(jsondecode(r.assume_role_policy).Statement).Principal.AWS == var.training_access.operator_arn && tostring(one(jsondecode(r.assume_role_policy).Statement).Condition.Bool["aws:MultiFactorAuthPresent"]) == "true" && one(jsondecode(r.assume_role_policy).Statement).Action == "sts:AssumeRole"]) &&
      alltrue([for e in ["dev", "test", "staging"] : aws_iam_role.training[e].name == "SaliouTfStateWriter-${e}" && !strcontains(aws_iam_role_policy.training[e].policy, "tfbackup") && jsondecode(aws_iam_role_policy.training[e].policy).Statement[1].Resource == "arn:aws:s3:::${var.buckets.nonproduction}/terraform-project-4/${e}/terraform.tfstate" && jsondecode(aws_iam_role_policy.training[e].policy).Statement[2].Resource == "arn:aws:s3:::${var.buckets.nonproduction}/terraform-project-4/${e}/terraform.tfstate.tflock"])
    )
    error_message = "MFA trust or writer isolation changed."
  }
  assert {
    condition = (
      join(",", flatten([one(jsondecode(aws_iam_role_policy.training["upload"].policy).Statement).Action])) == "s3:PutObject" &&
      one(jsondecode(aws_iam_role_policy.training["upload"].policy).Statement).Resource == "arn:aws:s3:::${var.training_access.backup_bucket}/terraform-project-4/bootstrap/terraform.tfstate" &&
      join(",", sort(flatten([for s in jsondecode(aws_iam_role_policy.training["recovery"].policy).Statement : s.Action]))) == "s3:GetObjectVersion,s3:ListBucketVersions" &&
      !strcontains(aws_iam_role_policy.training["recovery"].policy, "tfstate-training-example")
    )
    error_message = "Upload and recovery must remain separate."
  }
}

run "foreign" {
  command = plan
  variables {
    training_access = { operator_arn = "arn:aws:iam::999999999999:user/Example", backup_bucket = "saliou-tfbackup-demo" }
  }
  expect_failures = [var.training_access]
}

run "wildcard" {
  command = plan
  variables {
    training_access = { operator_arn = "*", backup_bucket = "saliou-tfbackup-demo" }
  }
  expect_failures = [var.training_access]
}

run "shared" {
  command = plan
  variables {
    training_access = { operator_arn = "arn:aws:iam::123456789012:user/Example", backup_bucket = "saliou-tfstate-training-example" }
  }
  expect_failures = [var.training_access]
}

run "bad_name" {
  command = plan
  variables {
    training_access = { operator_arn = "arn:aws:iam::123456789012:user/Example", backup_bucket = "saliou-tfbackup-bad--name" }
  }
  expect_failures = [var.training_access]
}
