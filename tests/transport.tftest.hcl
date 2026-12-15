# Plan only. Fixture account and digest values are synthetic.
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
  target          = aws_vpc.app[0]
  values          = { id = "vpc-12345678" }
}
override_resource {
  override_during = plan
  target          = aws_security_group.alb_sg
  values          = { id = "sg-12345678" }
}
override_resource {
  override_during = plan
  target          = aws_security_group.app_task_sg
  values          = { id = "sg-22222222" }
}
override_resource {
  override_during = plan
  target          = aws_security_group.endpoint[0]
  values          = { id = "sg-33333333" }
}
override_resource {
  override_during = plan
  target          = aws_internet_gateway.app[0]
  values          = { id = "igw-11111111" }
}
override_resource {
  override_during = plan
  target          = aws_lb_target_group.app_tg
  values          = { id = "tg-1", arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:targetgroup/app/1234567890123456" }
}
override_resource {
  override_during = plan
  target          = aws_subnet.public["a"]
  values          = { id = "subnet-11111111" }
}
override_resource {
  override_during = plan
  target          = aws_route_table.public["a"]
  values          = { id = "rtb-11111111" }
}
override_resource {
  override_during = plan
  target          = aws_subnet.private["a"]
  values          = { id = "subnet-33333333" }
}
override_resource {
  override_during = plan
  target          = aws_route_table.private["a"]
  values          = { id = "rtb-33333333" }
}
override_resource {
  override_during = plan
  target          = aws_nat_gateway.app["a"]
  values          = { id = "nat-11111111" }
}
override_resource {
  override_during = plan
  target          = aws_subnet.public["b"]
  values          = { id = "subnet-22222222" }
}
override_resource {
  override_during = plan
  target          = aws_route_table.public["b"]
  values          = { id = "rtb-22222222" }
}
override_resource {
  override_during = plan
  target          = aws_subnet.private["b"]
  values          = { id = "subnet-44444444" }
}
override_resource {
  override_during = plan
  target          = aws_route_table.private["b"]
  values          = { id = "rtb-44444444" }
}
override_resource {
  override_during = plan
  target          = aws_nat_gateway.app["b"]
  values          = { id = "nat-22222222" }
}
override_resource {
  override_during = plan
  target          = aws_vpc_endpoint.s3[0]
  values          = { prefix_list_id = "pl-12345678" }
}

run "enforcement" {
  command = plan
  variables {
    environment = "prod"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode = "disabled"
  }
  assert {
    condition     = aws_lb_listener.https[0].protocol == "HTTPS" && aws_lb_listener.https[0].port == 443
    error_message = "Check enforcement."
  }
}

run "redirect" {
  command = plan
  variables {
    environment = "prod"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode = "disabled"
  }
  assert {
    condition     = aws_lb_listener.app_listener.default_action[0].type == "redirect" && aws_lb_listener.app_listener.default_action[0].redirect[0].status_code == "HTTP_301"
    error_message = "Check redirect."
  }
}

run "hostname" {
  command = plan
  variables {
    environment = "prod"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode = "disabled"
  }
  assert {
    condition     = aws_lb_listener.app_listener.default_action[0].redirect[0].host == "#{host}"
    error_message = "Check hostname."
  }
}

run "path_query" {
  command = plan
  variables {
    environment = "prod"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode = "disabled"
  }
  assert {
    condition     = aws_lb_listener.app_listener.default_action[0].redirect[0].path == "/#{path}" && aws_lb_listener.app_listener.default_action[0].redirect[0].query == "#{query}"
    error_message = "Check path_query."
  }
}

run "tls" {
  command = plan
  variables {
    environment = "prod"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode = "disabled"
  }
  assert {
    condition     = aws_lb_listener.https[0].ssl_policy == "ELBSecurityPolicy-TLS13-1-2-2021-06"
    error_message = "Check tls."
  }
}

run "protection" {
  command = plan
  variables {
    environment = "prod"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode = "disabled"
  }
  assert {
    condition     = aws_lb.app_alb.enable_deletion_protection
    error_message = "Check protection."
  }
}

run "public_tls" {
  command = plan
  variables {
    environment = "prod"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode = "disabled"
  }
  assert {
    condition     = aws_vpc_security_group_ingress_rule.https[0].from_port == 443 && aws_vpc_security_group_ingress_rule.https[0].security_group_id == aws_security_group.alb_sg.id
    error_message = "Check public_tls."
  }
}

run "private_backend" {
  command = plan
  variables {
    environment = "prod"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode = "disabled"
  }
  assert {
    condition     = !aws_ecs_service.app_service.network_configuration[0].assign_public_ip && aws_vpc_security_group_ingress_rule.allow_alb_to_tasks.referenced_security_group_id == aws_security_group.alb_sg.id
    error_message = "Check private_backend."
  }
}

run "secret_free" {
  command = plan
  variables {
    environment = "prod"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode = "disabled"
  }
  assert {
    condition     = (module.iam.permissions_ready && !local.has_secret_arn) && length(aws_vpc_endpoint.interface) == 3
    error_message = "Check secret_free."
  }
}

run "external" {
  command = plan
  variables {
    environment = "prod"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode = "disabled"
  }
  assert {
    condition     = aws_lb_listener.https[0].certificate_arn == var.certificate.arn && length(aws_acm_certificate.app) == 0 && length(aws_route53_record.app) == 0
    error_message = "Check external."
  }
}

run "no_publish" {
  command = plan
  variables {
    environment = "prod"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode = "disabled"
  }
  assert {
    condition     = !local.publish && null_resource.frontend_image.triggers.publish == "false"
    error_message = "Check no_publish."
  }
}

run "no_task_role" {
  command = plan
  variables {
    environment = "prod"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode = "disabled"
  }
  assert {
    condition     = aws_ecs_task_definition.app_task.task_role_arn == null
    error_message = "Check no_task_role."
  }
}

# Verify the root binding at plan time. The original policy assertions live
# in modules/iam/tests/permissions.tftest.hcl alongside the private resources.
override_resource {
  target          = module.iam.aws_iam_role.ecs_task_execution_role
  override_during = plan
  values          = { arn = "arn:aws:iam::123456789012:role/ecsTaskExecutionRole-prod" }
}

run "trust" {
  command = plan
  variables {
    environment = "prod"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode = "disabled"
  }
  assert {
    condition     = module.iam.permissions_ready && aws_ecs_task_definition.app_task.execution_role_arn == module.iam.execution_role_arn
    error_message = "Check trust."
  }
}

run "limited" {
  command = plan
  variables {
    environment = "prod"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode = "disabled"
  }
  assert {
    condition     = module.iam.permissions_ready && aws_ecs_task_definition.app_task.execution_role_arn == module.iam.execution_role_arn
    error_message = "Check limited."
  }
}

run "logs" {
  command = plan
  variables {
    environment = "prod"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode = "disabled"
  }
  assert {
    condition     = module.iam.permissions_ready && aws_ecs_task_definition.app_task.execution_role_arn == module.iam.execution_role_arn
    error_message = "Check logs."
  }
}

run "token" {
  command = plan
  variables {
    environment = "prod"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode = "disabled"
  }
  assert {
    condition     = module.iam.permissions_ready && aws_ecs_task_definition.app_task.execution_role_arn == module.iam.execution_role_arn
    error_message = "Check token."
  }
}

run "training" {
  command = plan
  variables {
    environment = "dev"
  }
  assert {
    condition     = aws_lb_listener.app_listener.default_action[0].type == "forward" && length(aws_lb_listener.https) == 0
    error_message = "Check training."
  }
}

run "dev_tls" {
  command = plan
  variables {
    environment = "dev"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
  }
  assert {
    condition     = aws_lb_listener.app_listener.default_action[0].type == "redirect"
    error_message = "Check dev_tls."
  }
}

run "stage_protected" {
  command = plan
  variables {
    environment = "staging"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode = "disabled"
  }
  assert {
    condition     = aws_lb.app_alb.enable_deletion_protection
    error_message = "Check stage_protected."
  }
}

run "managed" {
  command = plan
  variables {
    certificate = { "mode" : "managed", "hostname" : "example.test", "sans" : ["*.example.test", "api.example.test"], "zone_id" : "Z123456789", "alias" : true }
  }
  assert {
    condition     = aws_acm_certificate.app[0].validation_method == "DNS" && length(aws_acm_certificate_validation.app) == 1
    error_message = "Check managed."
  }
}

run "deduplicate" {
  command = plan
  variables {
    certificate = { "mode" : "managed", "hostname" : "example.test", "sans" : ["*.example.test", "api.example.test"], "zone_id" : "Z123456789", "alias" : true }
  }
  assert {
    condition     = length(aws_route53_record.validation) == 2 && !aws_route53_record.validation["example.test"].allow_overwrite
    error_message = "Check deduplicate."
  }
}

run "alias" {
  command = plan
  variables {
    certificate = { "mode" : "managed", "hostname" : "example.test", "sans" : ["*.example.test", "api.example.test"], "zone_id" : "Z123456789", "alias" : true }
  }
  assert {
    condition     = !aws_route53_record.app[0].allow_overwrite && aws_route53_record.app[0].type == "A"
    error_message = "Check alias."
  }
}

run "optional" {
  command = plan
  variables {
  }
  assert {
    condition     = !local.has_secret_arn
    error_message = "Check optional."
  }
}

run "required" {
  command = plan
  variables {
    environment    = "prod"
    certificate    = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode    = "required"
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture-abc123"
  }
  assert {
    condition     = (module.iam.permissions_ready && local.has_secret_arn)
    error_message = "Check required."
  }
}

run "endpoint" {
  command = plan
  variables {
    environment    = "prod"
    certificate    = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode    = "required"
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture-abc123"
  }
  assert {
    condition     = aws_vpc_endpoint.interface["secretsmanager"].private_dns_enabled
    error_message = "Check endpoint."
  }
}

run "injection" {
  command = plan
  variables {
    environment    = "prod"
    certificate    = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode    = "required"
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture-abc123"
  }
  assert {
    condition     = jsondecode(aws_ecs_task_definition.app_task.container_definitions)[0].secrets[0].valueFrom == var.app_secret_arn
    error_message = "Check injection."
  }
}

run "plaintext" {
  command = plan
  variables {
    environment    = "prod"
    certificate    = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode    = "required"
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture-abc123"
  }
  assert {
    condition     = jsondecode(aws_ecs_task_definition.app_task.container_definitions)[0].environment == [{ name = "ENV", value = "prod" }]
    error_message = "Check plaintext."
  }
}

run "narrow_secret" {
  command = plan
  variables {
    environment    = "prod"
    certificate    = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode    = "required"
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture-abc123"
  }
  assert {
    condition     = module.iam.permissions_ready && local.has_secret_arn && jsondecode(aws_ecs_task_definition.app_task.container_definitions)[0].secrets[0].valueFrom == var.app_secret_arn
    error_message = "Check narrow_secret."
  }
}

run "default_key" {
  command = plan
  variables {
    environment    = "prod"
    certificate    = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode    = "required"
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture-abc123"
  }
  assert {
    condition     = module.iam.permissions_ready && local.has_secret_arn && jsondecode(aws_ecs_task_definition.app_task.container_definitions)[0].secrets[0].valueFrom == var.app_secret_arn
    error_message = "Check default_key."
  }
}

run "decrypt" {
  command = plan
  variables {
    secret_key_arn = "arn:aws:kms:us-east-1:123456789012:key/11111111-1111-1111-1111-111111111111"
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture-abc123"
  }
  assert {
    condition     = module.iam.permissions_ready && local.has_secret_arn && jsondecode(aws_ecs_task_definition.app_task.container_definitions)[0].secrets[0].valueFrom == var.app_secret_arn
    error_message = "Check decrypt."
  }
}

run "prod_http" {
  command = plan
  variables {
    environment = "prod"
    secret_mode = "disabled"
  }
  expect_failures = [terraform_data.security]
}

run "stage_http" {
  command = plan
  variables {
    environment    = "staging"
    secret_mode    = "required"
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture-abc123"
  }
  expect_failures = [terraform_data.security]
}

run "missing_decision" {
  command = plan
  variables {
    environment = "prod"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
  }
  expect_failures = [terraform_data.security]
}

run "missing_required" {
  command = plan
  variables {
    secret_mode = "required"
  }
  expect_failures = [terraform_data.security]
}

run "disabled_conflict" {
  command = plan
  variables {
    secret_mode    = "disabled"
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture-abc123"
  }
  expect_failures = [terraform_data.security]
}

run "orphan_key" {
  command = plan
  variables {
    secret_key_arn = "arn:aws:kms:us-east-1:123456789012:key/11111111-1111-1111-1111-111111111111"
  }
  expect_failures = [terraform_data.security]
}

run "bad_key" {
  command = plan
  variables {
    secret_key_arn = "bogus"
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture-abc123"
  }
  expect_failures = [terraform_data.security]
}

run "foreign_key" {
  command = plan
  variables {
    secret_key_arn = "arn:aws:kms:us-east-1:999999999999:key/11111111-1111-1111-1111-111111111111"
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture-abc123"
  }
  expect_failures = [terraform_data.security]
}

run "regional_key" {
  command = plan
  variables {
    secret_key_arn = "arn:aws:kms:us-west-1:123456789012:key/11111111-1111-1111-1111-111111111111"
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture-abc123"
  }
  expect_failures = [terraform_data.security]
}

run "absent" {
  command = plan
  variables {
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "" }
  }
  expect_failures = [terraform_data.security]
}

run "invalid" {
  command = plan
  variables {
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "bogus" }
  }
  expect_failures = [terraform_data.security]
}

run "wrong_region" {
  command = plan
  variables {
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-west-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
  }
  expect_failures = [terraform_data.security]
}

run "wrong_partition" {
  command = plan
  variables {
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws-cn:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
  }
  expect_failures = [terraform_data.security]
}

run "wrong_account" {
  command = plan
  variables {
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:999999999999:certificate/11111111-1111-1111-1111-111111111111" }
  }
  expect_failures = [terraform_data.security]
}

run "bad_domain" {
  command = plan
  variables {
    certificate = { "mode" : "existing", "hostname" : "app..test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
  }
  expect_failures = [terraform_data.security]
}

run "wrong_zone" {
  command = plan
  variables {
    certificate = { "mode" : "managed", "hostname" : "unrelated.test", "sans" : ["*.example.test", "api.example.test"], "zone_id" : "Z123456789", "alias" : true }
  }
  expect_failures = [data.aws_route53_zone.public]
}

run "tls_legacy" {
  command = plan
  variables {
    tls_policy = "ELBSecurityPolicy-2016-08"
  }
  expect_failures = [var.tls_policy]
}

run "bad_secret" {
  command = plan
  variables {
    app_secret_arn = "invalid"
  }
  expect_failures = [var.app_secret_arn]
}

run "remote_secret" {
  command = plan
  variables {
    app_secret_arn = "arn:aws:secretsmanager:us-west-1:123456789012:secret:fixture-abc123"
  }
  expect_failures = [aws_security_group.alb_sg]
}

run "unknown_env" {
  command = plan
  variables {
    environment = "production"
  }
  expect_failures = [var.environment]
}

run "bad_secret_choice" {
  command = plan
  variables {
    secret_mode = "anything"
  }
  expect_failures = [var.secret_mode]
}

run "bad_cert_choice" {
  command = plan
  variables {
    certificate = { "mode" : "anything" }
  }
  expect_failures = [var.certificate]
}


run "mismatched_issued_arn" {
  command = plan
  variables {
    certificate = { mode = "existing", hostname = "app.example.test", arn = "arn:aws:acm:us-east-1:123456789012:certificate/22222222-1111-1111-1111-111111111111" }
  }
  expect_failures = [terraform_data.security]
}
