# Plan only. Fixture account and digest values are synthetic.
mock_provider "aws" {
  mock_data "aws_acm_certificate" {
    defaults = { arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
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

run "managed" {
  command = plan
  assert {
    condition = (
      aws_vpc.app[0].enable_dns_support &&
      aws_vpc.app[0].enable_dns_hostnames &&
      aws_vpc.app[0].cidr_block == "10.0.0.0/16" &&
      length(aws_subnet.public) == 2 &&
      length(aws_subnet.private) == 2 &&
      length(data.aws_subnet.selected) == 0
    )
    error_message = "Check managed."
  }
}

run "invalid_mode" {
  command = plan
  variables {
    network_mode = "auto"
  }
  expect_failures = [var.network_mode]
}

run "invalid_outbound" {
  command = plan
  variables {
    outbound_mode = "auto"
  }
  expect_failures = [var.outbound_mode]
}

run "mixed_routing" {
  command = plan
  variables {
    outbound_mode = "existing"
  }
  expect_failures = [aws_security_group.alb_sg]
}

run "missing_zone_ids" {
  command = plan
  variables {
    managed_zone_ids = []
  }
  expect_failures = [aws_security_group.alb_sg]
}

run "insufficient_zones" {
  command = plan
  variables {
    managed_zone_ids = ["use1-az1"]
  }
  expect_failures = [var.managed_zone_ids]
}

run "duplicate_zones" {
  command = plan
  variables {
    managed_zone_ids = ["use1-az1", "use1-az1"]
  }
  expect_failures = [var.managed_zone_ids]
}

run "unavailable_zone" {
  command = plan
  variables {
    managed_zone_ids = ["use1-az1", "use1-az9"]
  }
  expect_failures = [aws_security_group.alb_sg]
}

run "arm_restricted" {
  command = plan
  variables {
    managed_zone_ids = ["use1-az1", "use1-az3"]
    cpu_architecture = "ARM64"
  }
  expect_failures = [aws_security_group.alb_sg]
}

run "x86_allowed" {
  command = plan
  variables {
    managed_zone_ids = ["use1-az1", "use1-az3"]
  }
  assert {
    condition = (
      aws_subnet.private["b"].availability_zone_id == "use1-az3" &&
      aws_ecs_task_definition.app_task.runtime_platform[0].cpu_architecture == "X86_64"
    )
    error_message = "Check x86 allowed."
  }
}

run "overlapping" {
  command = plan
  variables {
    managed_cidrs = { vpc = "10.0.0.0/16", public = ["10.0.11.128/25", "10.0.2.0/24"], private = ["10.0.11.0/24", "10.0.12.0/24"] }
  }
  expect_failures = [aws_vpc.app]
}

run "outside" {
  command = plan
  variables {
    managed_cidrs = { vpc = "10.0.0.0/16", public = ["10.1.1.0/24", "10.0.2.0/24"], private = ["10.0.11.0/24", "10.0.12.0/24"] }
  }
  expect_failures = [aws_vpc.app]
}

run "small_alb" {
  command = plan
  variables {
    managed_cidrs = { vpc = "10.0.0.0/16", public = ["10.0.1.0/28", "10.0.2.0/24"], private = ["10.0.11.0/24", "10.0.12.0/24"] }
  }
  expect_failures = [aws_vpc.app]
}

run "unaligned" {
  command = plan
  variables {
    managed_cidrs = { vpc = "10.0.0.0/16", public = ["10.0.1.5/24", "10.0.2.0/24"], private = ["10.0.11.0/24", "10.0.12.0/24"] }
  }
  expect_failures = [var.managed_cidrs]
}

run "task_capacity" {
  command = plan
  variables {
    desired_count = 125
  }
  expect_failures = [aws_vpc.app]
}

run "alb_public" {
  command = plan
  assert {
    condition = (
      !aws_lb.app_alb.internal &&
      aws_lb.app_alb.subnets == toset(["subnet-11111111", "subnet-22222222"]) &&
      aws_lb_target_group.app_tg.vpc_id == aws_vpc.app[0].id &&
      aws_lb_target_group.app_tg.target_type == "ip" &&
      aws_lb_target_group.app_tg.health_check[0].path == "/" &&
      aws_lb_listener.app_listener.default_action[0].target_group_arn == aws_lb_target_group.app_tg.arn
    )
    error_message = "Check alb public."
  }
}

run "private_tasks" {
  command = plan
  assert {
    condition = (
      aws_ecs_service.app_service.network_configuration[0].subnets == toset(["subnet-33333333", "subnet-44444444"]) &&
      !aws_ecs_service.app_service.network_configuration[0].assign_public_ip &&
      aws_ecs_task_definition.app_task.network_mode == "awsvpc"
    )
    error_message = "Check private tasks."
  }
}

run "alb_only_ingress" {
  command = plan
  assert {
    condition = (
      aws_vpc_security_group_ingress_rule.allow_alb_to_tasks.referenced_security_group_id == "sg-12345678" &&
      aws_vpc_security_group_ingress_rule.allow_alb_to_tasks.security_group_id == "sg-22222222" &&
      aws_vpc_security_group_ingress_rule.allow_alb_to_tasks.from_port == 80 &&
      aws_vpc_security_group_ingress_rule.allow_alb_to_tasks.to_port == 80 &&
      aws_vpc_security_group_egress_rule.backend.referenced_security_group_id == "sg-22222222" &&
      aws_vpc_security_group_ingress_rule.http.from_port == 80 &&
      aws_vpc_security_group_ingress_rule.http.to_port == 80
    )
    error_message = "Check alb only ingress."
  }
}

run "endpoint_https" {
  command = plan
  assert {
    condition = (
      aws_vpc_security_group_ingress_rule.endpoint[0].referenced_security_group_id == "sg-22222222" &&
      aws_vpc_security_group_ingress_rule.endpoint[0].from_port == 443 &&
      aws_vpc_security_group_ingress_rule.endpoint[0].to_port == 443 &&
      aws_vpc_security_group_egress_rule.https.referenced_security_group_id == "sg-33333333" &&
      aws_vpc_security_group_egress_rule.s3[0].prefix_list_id == "pl-12345678"
    )
    error_message = "Check endpoint https."
  }
}

run "routes" {
  command = plan
  assert {
    condition = (
      length(aws_route.nat) == 0 &&
      length(aws_route.public) == 2 &&
      alltrue([for k, r in aws_route.public : r.gateway_id == aws_internet_gateway.app[0].id &&
        r.route_table_id == aws_route_table.public[k].id &&
        r.destination_cidr_block == "0.0.0.0/0" &&
        aws_route_table_association.private[k].route_table_id == aws_route_table.private[k].id &&
        aws_route_table_association.private[k].subnet_id == aws_subnet.private[k].id &&
      aws_route_table_association.public[k].subnet_id == aws_subnet.public[k].id])
    )
    error_message = "Check routes."
  }
}

run "s3_private_routes" {
  command = plan
  assert {
    condition = (
      aws_vpc_endpoint.s3[0].route_table_ids == toset(["rtb-33333333", "rtb-44444444"]) &&
      aws_vpc_endpoint.s3[0].service_name == "com.amazonaws.us-east-1.s3"
    )
    error_message = "Check s3 private routes."
  }
}

run "endpoint_only" {
  command = plan
  assert {
    condition = (
      toset(keys(aws_vpc_endpoint.interface)) == toset(["ecr.api", "ecr.dkr", "logs"]) &&
      length(aws_nat_gateway.app) == 0 &&
      length(aws_eip.nat) == 0 &&
      alltrue([for k, e in aws_vpc_endpoint.interface : e.private_dns_enabled &&
        e.service_name == "com.amazonaws.us-east-1.${k}" &&
        e.subnet_ids == toset(local.effective_private_subnets) &&
      e.security_group_ids == toset(["sg-33333333"])])
    )
    error_message = "Check endpoint only."
  }
}

run "conditional_secret" {
  command = plan
  variables {
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture-abc123"
  }
  assert {
    condition     = (length(aws_vpc_endpoint.interface) == 4 && aws_vpc_endpoint.interface["secretsmanager"].private_dns_enabled)
    error_message = "Check conditional secret."
  }
}

run "single_nat" {
  command = plan
  variables {
    outbound_mode = "single_nat"
  }
  assert {
    condition = (
      length(aws_nat_gateway.app) == 1 &&
      length(aws_route.nat) == 2 &&
      length(aws_vpc_endpoint.interface) == 0 &&
      length(aws_vpc_endpoint.s3) == 0 &&
      length(aws_security_group.endpoint) == 0 &&
      aws_vpc_security_group_egress_rule.https.cidr_ipv4 == "0.0.0.0/0" &&
      aws_vpc_security_group_egress_rule.https.to_port == 443 &&
      alltrue([for k, r in aws_route.nat : r.route_table_id == aws_route_table.private[k].id &&
      r.nat_gateway_id == aws_nat_gateway.app["a"].id])
    )
    error_message = "Check single nat."
  }
}

run "nat_per_az" {
  command = plan
  variables {
    outbound_mode = "nat_per_az"
  }
  assert {
    condition = (
      length(aws_nat_gateway.app) == 2 &&
      length(aws_route.nat) == 2 &&
      length(aws_vpc_endpoint.interface) == 0 &&
      length(aws_vpc_endpoint.s3) == 0 &&
      length(aws_security_group.endpoint) == 0 &&
      aws_vpc_security_group_egress_rule.https.cidr_ipv4 == "0.0.0.0/0" &&
      aws_vpc_security_group_egress_rule.https.to_port == 443 &&
      alltrue([for k, r in aws_route.nat : r.route_table_id == aws_route_table.private[k].id &&
      r.nat_gateway_id == aws_nat_gateway.app[k].id])
    )
    error_message = "Check nat per az."
  }
}

run "no_publication" {
  command = plan
  variables {
    outbound_mode = "single_nat"
  }
  assert {
    condition     = (null_resource.frontend_image.triggers.publish == "false" && local.release_tag == run.managed.frontend_release.tag)
    error_message = "Check no publication."
  }
}

run "private_ingress_only" {
  command = plan
  assert {
    condition = (
      aws_ecs_service.app_service.network_configuration[0].security_groups == toset(["sg-22222222"]) &&
      aws_vpc_security_group_ingress_rule.allow_alb_to_tasks.cidr_ipv4 == null &&
      aws_vpc_security_group_ingress_rule.allow_alb_to_tasks.cidr_ipv6 == null &&
      aws_vpc_security_group_ingress_rule.allow_alb_to_tasks.ip_protocol == "tcp" &&
      aws_vpc_security_group_ingress_rule.endpoint[0].cidr_ipv4 == null &&
      aws_vpc_security_group_egress_rule.https.cidr_ipv4 == null
    )
    error_message = "Tasks must only attach the private group and use SG identities instead of public ranges."
  }
}

run "custom_network" {
  command = plan
  variables {
    managed_cidrs = {
      vpc     = "172.20.16.0/20"
      public  = ["172.20.16.0/27", "172.20.16.32/27"]
      private = ["172.20.17.0/24", "172.20.18.0/23"]
    }
  }
  assert {
    condition = (
      aws_subnet.public["b"].cidr_block == "172.20.16.32/27" &&
      aws_subnet.private["b"].cidr_block == "172.20.18.0/23" &&
      local.release_tag == run.managed.frontend_release.tag
    )
    error_message = "Custom non-overlapping networks must not change the image tag."
  }
}
