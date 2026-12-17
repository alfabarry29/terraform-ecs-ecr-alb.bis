# Phase 5.2 S-06/S-07/S-08 regressions. Plan only; synthetic identities.
mock_provider "aws" {
  mock_data "aws_acm_certificate" {
    defaults = { arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
  }
  mock_data "aws_route53_zone" {
    defaults = { name = "example.test.", private_zone = false, zone_id = "Z123456789" }
  }
  mock_resource "aws_acm_certificate" {
    defaults = {
      arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111"
      domain_validation_options = [
        for n in ["example.test", "*.example.test", "api.example.test"] : {
          domain_name           = n
          resource_record_type  = "CNAME"
          resource_record_name  = "_mock.${n == "*.example.test" ? "example.test" : n}"
          resource_record_value = "_target.acm-validations.aws."
        }
      ]
    }
  }
  mock_data "aws_availability_zones" {
    defaults = { zone_ids = ["use1-az1", "use1-az2", "use1-az3"] }
  }
  override_during = plan
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
  mock_resource "aws_ecr_repository" {
    defaults = { repository_url = "123456789012.dkr.ecr.us-east-1.amazonaws.com/webapp-mock" }
  }
  mock_data "aws_ecr_image" {
    defaults = { image_digest = "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" }
  }
}
mock_provider "null" {}

variables {
  certificate            = { mode = "disabled" }
  region                 = "us-east-1"
  environment            = "test"
  network_mode           = "managed"
  outbound_mode          = "endpoints"
  managed_zone_ids       = ["use1-az1", "use1-az2"]
  app_secret_arn         = ""
  authorized_publication = null
  rollback_release       = null
}

override_resource {
  override_during = plan
  target          = module.networking.aws_vpc.app[0]
  values          = { id = "vpc-12345678" }
}
override_resource {
  override_during = plan
  target          = module.networking.aws_security_group.alb_sg
  values          = { id = "sg-12345678" }
}
override_resource {
  override_during = plan
  target          = module.networking.aws_security_group.app_task_sg
  values          = { id = "sg-22222222" }
}
override_resource {
  override_during = plan
  target          = module.networking.aws_security_group.endpoint[0]
  values          = { id = "sg-33333333" }
}
override_resource {
  override_during = plan
  target          = module.networking.aws_internet_gateway.app[0]
  values          = { id = "igw-11111111" }
}
override_resource {
  override_during = plan
  target          = module.edge.aws_lb_target_group.app_tg
  values          = { id = "tg-1", arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:targetgroup/app/1234567890123456" }
}
override_resource {
  override_during = plan
  target          = module.networking.aws_subnet.public["a"]
  values          = { id = "subnet-11111111" }
}
override_resource {
  override_during = plan
  target          = module.networking.aws_route_table.public["a"]
  values          = { id = "rtb-11111111" }
}
override_resource {
  override_during = plan
  target          = module.networking.aws_subnet.private["a"]
  values          = { id = "subnet-33333333" }
}
override_resource {
  override_during = plan
  target          = module.networking.aws_route_table.private["a"]
  values          = { id = "rtb-33333333" }
}
override_resource {
  override_during = plan
  target          = module.networking.aws_nat_gateway.app["a"]
  values          = { id = "nat-11111111" }
}
override_resource {
  override_during = plan
  target          = module.networking.aws_subnet.public["b"]
  values          = { id = "subnet-22222222" }
}
override_resource {
  override_during = plan
  target          = module.networking.aws_route_table.public["b"]
  values          = { id = "rtb-22222222" }
}
override_resource {
  override_during = plan
  target          = module.networking.aws_subnet.private["b"]
  values          = { id = "subnet-44444444" }
}
override_resource {
  override_during = plan
  target          = module.networking.aws_route_table.private["b"]
  values          = { id = "rtb-44444444" }
}
override_resource {
  override_during = plan
  target          = module.networking.aws_nat_gateway.app["b"]
  values          = { id = "nat-22222222" }
}
override_resource {
  override_during = plan
  target          = module.networking.aws_vpc_endpoint.s3[0]
  values          = { prefix_list_id = "pl-12345678" }
}


# S-07 1: valid same-account secret and key.
run "same_account_secret" {
  command = plan
  variables {
    environment    = "prod"
    certificate    = { mode = "existing", hostname = "app.example.test", arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode    = "required"
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture-abc123"
    secret_key_arn = "arn:aws:kms:us-east-1:123456789012:key/22222222-2222-2222-2222-222222222222"
  }
  assert {
    condition     = module.iam.permissions_ready && local.has_secret_arn && jsondecode(aws_ecs_task_definition.app_task.container_definitions)[0].secrets[0].valueFrom == var.app_secret_arn
    error_message = "Same-account secret must be granted exactly."
  }
}

# S-07 2: foreign-account secret.
run "foreign_account_secret" {
  command = plan
  variables {
    environment    = "prod"
    certificate    = { mode = "existing", hostname = "app.example.test", arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode    = "required"
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:999999999999:secret:fixture-abc123"
  }
  expect_failures = [terraform_data.security]
}

# S-07 3: foreign-account KMS key.
run "foreign_account_key" {
  command = plan
  variables {
    environment    = "prod"
    certificate    = { mode = "existing", hostname = "app.example.test", arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode    = "required"
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture-abc123"
    secret_key_arn = "arn:aws:kms:us-east-1:999999999999:key/22222222-2222-2222-2222-222222222222"
  }
  expect_failures = [terraform_data.security]
}

# S-07 4: unresolved deployment account identity.
run "unknown_account_identity" {
  command = plan
  variables {
    environment    = "prod"
    certificate    = { mode = "existing", hostname = "app.example.test", arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode    = "required"
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture-abc123"
  }
  override_data {
    target          = data.aws_caller_identity.current
    override_during = plan
    values          = { account_id = "unresolved" }
  }
  expect_failures = [terraform_data.security]
}

# S-07 5: same-account regional replica (NAT egress).
run "same_account_regional_replica" {
  command = plan
  variables {
    environment    = "prod"
    certificate    = { mode = "existing", hostname = "app.example.test", arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    outbound_mode  = "single_nat"
    secret_mode    = "required"
    app_secret_arn = "arn:aws:secretsmanager:us-west-2:123456789012:secret:fixture-abc123"
  }
  assert {
    condition     = (module.iam.permissions_ready && local.has_secret_arn)
    error_message = "Same-account replica in another region must be allowed outside endpoint mode."
  }
}

# S-07 6: disabled secret configuration.
run "disabled_secret" {
  command = plan
  variables {
    environment    = "prod"
    certificate    = { mode = "existing", hostname = "app.example.test", arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode    = "disabled"
    app_secret_arn = ""
  }
  assert {
    condition     = (module.iam.permissions_ready && !local.has_secret_arn) && length(jsondecode(aws_ecs_task_definition.app_task.container_definitions)[0].secrets) == 0
    error_message = "Disabled secret mode must not grant or inject."
  }
}

# S-07 7: required secret missing.
run "missing_required_secret" {
  command = plan
  variables {
    environment    = "prod"
    certificate    = { mode = "existing", hostname = "app.example.test", arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode    = "required"
    app_secret_arn = ""
  }
  expect_failures = [terraform_data.security]
}

# S-06 positive public zone. The private negative runs in remediation_policy.py (mocks cannot set private_zone).
run "public_zone" {
  command = plan
  variables {
    certificate = { mode = "managed", hostname = "example.test", sans = ["*.example.test", "api.example.test"], zone_id = "Z123456789" }
  }
  assert {
    condition     = data.aws_route53_zone.public[0].private_zone == false && length(aws_route53_record.validation) == 2
    error_message = "Public zone must validate."
  }
}

# S-08 positive: wildcard and apex share one CNAME, deterministic for_each keys.
run "wildcard_apex_shared" {
  command = plan
  variables {
    certificate = { mode = "managed", hostname = "example.test", sans = ["*.example.test", "api.example.test"], zone_id = "Z123456789" }
  }
  override_resource {
    target          = aws_acm_certificate.app[0]
    override_during = plan
    values = {
      arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111"
      domain_validation_options = [
        { domain_name = "example.test", resource_record_type = "CNAME", resource_record_name = "_mock.example.test.", resource_record_value = "_target.acm-validations.aws." },
        { domain_name = "*.example.test", resource_record_type = "CNAME", resource_record_name = "_mock.example.test.", resource_record_value = "_target.acm-validations.aws." },
        { domain_name = "api.example.test", resource_record_type = "CNAME", resource_record_name = "_mock.api.example.test.", resource_record_value = "_target.acm-validations.aws." }
      ]
    }
  }
  assert {
    condition     = keys(aws_route53_record.validation) == ["api.example.test", "example.test"] && aws_route53_record.validation["example.test"].name == "_mock.example.test." && aws_route53_record.validation["example.test"].records == toset(["_target.acm-validations.aws."])
    error_message = "Wildcard and apex must share one deterministic record."
  }
}

# S-08 negative.
run "missing_validation_record" {
  command = plan
  variables {
    certificate = { mode = "managed", hostname = "example.test", sans = ["*.example.test", "api.example.test"], zone_id = "Z123456789" }
  }
  override_resource {
    target          = aws_acm_certificate.app[0]
    override_during = plan
    values = {
      arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111"
      domain_validation_options = [
        { domain_name = "example.test", resource_record_type = "CNAME", resource_record_name = "_mock.example.test.", resource_record_value = "_target.acm-validations.aws." },
        { domain_name = "*.example.test", resource_record_type = "CNAME", resource_record_name = "_mock.example.test.", resource_record_value = "_target.acm-validations.aws." }
      ]
    }
  }
  expect_failures = [aws_route53_record.validation]
}

# S-08 negative.
run "unexpected_validation_domain" {
  command = plan
  variables {
    certificate = { mode = "managed", hostname = "example.test", sans = ["*.example.test", "api.example.test"], zone_id = "Z123456789" }
  }
  override_resource {
    target          = aws_acm_certificate.app[0]
    override_during = plan
    values = {
      arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111"
      domain_validation_options = [
        { domain_name = "example.test", resource_record_type = "CNAME", resource_record_name = "_mock.example.test.", resource_record_value = "_target.acm-validations.aws." },
        { domain_name = "*.example.test", resource_record_type = "CNAME", resource_record_name = "_mock.example.test.", resource_record_value = "_target.acm-validations.aws." },
        { domain_name = "api.example.test", resource_record_type = "CNAME", resource_record_name = "_mock.api.example.test.", resource_record_value = "_target.acm-validations.aws." },
        { domain_name = "other.example.test", resource_record_type = "CNAME", resource_record_name = "_mock.other.example.test.", resource_record_value = "_target.acm-validations.aws." }
      ]
    }
  }
  expect_failures = [aws_route53_record.validation]
}

# S-08: domain_validation_options is a provider set, so an exact duplicate
# collapses (positive). A same-domain duplicate with a different answer is a
# conflicting_* negative below.
run "duplicate_validation_record" {
  command = plan
  variables {
    certificate = { mode = "managed", hostname = "example.test", sans = ["*.example.test", "api.example.test"], zone_id = "Z123456789" }
  }
  override_resource {
    target          = aws_acm_certificate.app[0]
    override_during = plan
    values = {
      arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111"
      domain_validation_options = [
        { domain_name = "example.test", resource_record_type = "CNAME", resource_record_name = "_mock.example.test.", resource_record_value = "_target.acm-validations.aws." },
        { domain_name = "*.example.test", resource_record_type = "CNAME", resource_record_name = "_mock.example.test.", resource_record_value = "_target.acm-validations.aws." },
        { domain_name = "api.example.test", resource_record_type = "CNAME", resource_record_name = "_mock.api.example.test.", resource_record_value = "_target.acm-validations.aws." },
        { domain_name = "api.example.test", resource_record_type = "CNAME", resource_record_name = "_mock.api.example.test.", resource_record_value = "_target.acm-validations.aws." }
      ]
    }
  }
  assert {
    condition     = length(aws_acm_certificate.app[0].domain_validation_options) == 3 && length(aws_route53_record.validation) == 2
    error_message = "An exact duplicate ACM option must collapse into the same set element and record."
  }
}

# S-08 negative.
run "conflicting_wildcard_value" {
  command = plan
  variables {
    certificate = { mode = "managed", hostname = "example.test", sans = ["*.example.test", "api.example.test"], zone_id = "Z123456789" }
  }
  override_resource {
    target          = aws_acm_certificate.app[0]
    override_during = plan
    values = {
      arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111"
      domain_validation_options = [
        { domain_name = "example.test", resource_record_type = "CNAME", resource_record_name = "_mock.example.test.", resource_record_value = "_target.acm-validations.aws." },
        { domain_name = "*.example.test", resource_record_type = "CNAME", resource_record_name = "_mock.example.test.", resource_record_value = "_other.acm-validations.aws." },
        { domain_name = "api.example.test", resource_record_type = "CNAME", resource_record_name = "_mock.api.example.test.", resource_record_value = "_target.acm-validations.aws." }
      ]
    }
  }
  expect_failures = [aws_route53_record.validation]
}

# S-08 negative.
run "conflicting_wildcard_name" {
  command = plan
  variables {
    certificate = { mode = "managed", hostname = "example.test", sans = ["*.example.test", "api.example.test"], zone_id = "Z123456789" }
  }
  override_resource {
    target          = aws_acm_certificate.app[0]
    override_during = plan
    values = {
      arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111"
      domain_validation_options = [
        { domain_name = "example.test", resource_record_type = "CNAME", resource_record_name = "_mock.example.test.", resource_record_value = "_target.acm-validations.aws." },
        { domain_name = "*.example.test", resource_record_type = "CNAME", resource_record_name = "_other.example.test.", resource_record_value = "_target.acm-validations.aws." },
        { domain_name = "api.example.test", resource_record_type = "CNAME", resource_record_name = "_mock.api.example.test.", resource_record_value = "_target.acm-validations.aws." }
      ]
    }
  }
  expect_failures = [aws_route53_record.validation]
}

# S-08 negative.
run "wrong_record_type" {
  command = plan
  variables {
    certificate = { mode = "managed", hostname = "example.test", sans = ["*.example.test", "api.example.test"], zone_id = "Z123456789" }
  }
  override_resource {
    target          = aws_acm_certificate.app[0]
    override_during = plan
    values = {
      arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111"
      domain_validation_options = [
        { domain_name = "example.test", resource_record_type = "CNAME", resource_record_name = "_mock.example.test.", resource_record_value = "_target.acm-validations.aws." },
        { domain_name = "*.example.test", resource_record_type = "CNAME", resource_record_name = "_mock.example.test.", resource_record_value = "_target.acm-validations.aws." },
        { domain_name = "api.example.test", resource_record_type = "TXT", resource_record_name = "_mock.api.example.test.", resource_record_value = "_target.acm-validations.aws." }
      ]
    }
  }
  expect_failures = [aws_route53_record.validation]
}

# S-08 negative.
run "record_outside_zone" {
  command = plan
  variables {
    certificate = { mode = "managed", hostname = "example.test", sans = ["*.example.test", "api.example.test"], zone_id = "Z123456789" }
  }
  override_resource {
    target          = aws_acm_certificate.app[0]
    override_during = plan
    values = {
      arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111"
      domain_validation_options = [
        { domain_name = "example.test", resource_record_type = "CNAME", resource_record_name = "_mock.example.test.", resource_record_value = "_target.acm-validations.aws." },
        { domain_name = "*.example.test", resource_record_type = "CNAME", resource_record_name = "_mock.example.test.", resource_record_value = "_target.acm-validations.aws." },
        { domain_name = "api.example.test", resource_record_type = "CNAME", resource_record_name = "_mock.api.example.other.", resource_record_value = "_target.acm-validations.aws." }
      ]
    }
  }
  expect_failures = [aws_route53_record.validation]
}

# S-08 negative.
run "shared_name_across_bases" {
  command = plan
  variables {
    certificate = { mode = "managed", hostname = "example.test", sans = ["*.example.test", "api.example.test"], zone_id = "Z123456789" }
  }
  override_resource {
    target          = aws_acm_certificate.app[0]
    override_during = plan
    values = {
      arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111"
      domain_validation_options = [
        { domain_name = "example.test", resource_record_type = "CNAME", resource_record_name = "_mock.example.test.", resource_record_value = "_target.acm-validations.aws." },
        { domain_name = "*.example.test", resource_record_type = "CNAME", resource_record_name = "_mock.example.test.", resource_record_value = "_target.acm-validations.aws." },
        { domain_name = "api.example.test", resource_record_type = "CNAME", resource_record_name = "_mock.example.test.", resource_record_value = "_target.acm-validations.aws." }
      ]
    }
  }
  expect_failures = [aws_route53_record.validation]
}

# S-08 negative.
run "foreign_validation_target" {
  command = plan
  variables {
    certificate = { mode = "managed", hostname = "example.test", sans = ["*.example.test", "api.example.test"], zone_id = "Z123456789" }
  }
  override_resource {
    target          = aws_acm_certificate.app[0]
    override_during = plan
    values = {
      arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111"
      domain_validation_options = [
        { domain_name = "example.test", resource_record_type = "CNAME", resource_record_name = "_mock.example.test.", resource_record_value = "_target.acm-validations.aws." },
        { domain_name = "*.example.test", resource_record_type = "CNAME", resource_record_name = "_mock.example.test.", resource_record_value = "_target.acm-validations.aws." },
        { domain_name = "api.example.test", resource_record_type = "CNAME", resource_record_name = "_mock.api.example.test.", resource_record_value = "attacker.example.net." }
      ]
    }
  }
  expect_failures = [aws_route53_record.validation]
}
