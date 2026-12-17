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

run "unaligned" {
  command = plan
  variables {
    managed_cidrs = { vpc = "10.0.0.0/16", public = ["10.0.1.5/24", "10.0.2.0/24"], private = ["10.0.11.0/24", "10.0.12.0/24"] }
  }
  expect_failures = [var.managed_cidrs]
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
