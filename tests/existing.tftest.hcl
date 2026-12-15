override_module {
  target          = module.review_context
  override_during = plan
  outputs         = { now = "2026-12-14T12:00:00Z", purpose = "fixture" }
}
# Plan only. Fixture account and digest values are synthetic.
mock_provider "aws" {
  mock_data "aws_acm_certificate" {
    defaults = { arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
  }
  mock_data "aws_route_tables" {
    defaults = { ids = [] }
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
  certificate             = { mode = "disabled" }
  existing_network_review = { path = "tests/mock-network.json", sha256 = "1b3543872556f315969c025ce09706a0867db2991c3adc2ab4a742b229560d7c" }
  region                  = "us-east-1"
  environment             = "test"
  network_mode            = "existing"
  outbound_mode           = "existing"
  vpc_id                  = "vpc-12345678"
  public_subnets          = ["subnet-11111111", "subnet-22222222"]
  private_subnets         = ["subnet-33333333", "subnet-44444444"]
  app_secret_arn          = ""
  authorized_publication  = null
  rollback_release        = null
}

override_data {
  override_during = plan
  target          = data.aws_vpc.existing[0]
  values          = { owner_id = "123456789012", default = false, enable_dns_support = true, enable_dns_hostnames = true, main_route_table_id = "rtb-99999999" }
}
override_data {
  override_during = plan
  target          = data.aws_internet_gateway.existing[0]
  values          = { id = "igw-11111111" }
}
override_data {
  override_during = plan
  target          = data.aws_route_tables.blackhole[0]
  values          = { ids = [] }
}
override_data {
  override_during = plan
  target          = data.aws_nat_gateway.existing
  values          = { connectivity_type = "public", subnet_id = "subnet-11111111" }
}
override_data {
  override_during = plan
  target          = data.aws_subnet.selected["subnet-11111111"]
  values          = { vpc_id = "vpc-12345678", state = "available", cidr_block = "10.0.1.0/24", available_ip_address_count = 100, ipv6_native = false, map_public_ip_on_launch = false, availability_zone_id = "use1-az1" }
}
override_data {
  override_during = plan
  target          = data.aws_route_tables.explicit["subnet-11111111"]
  values          = { ids = ["rtb-11111111"] }
}
override_data {
  override_during = plan
  target          = data.aws_route_table.effective["subnet-11111111"]
  values          = { id = "rtb-11111111", routes = [{ cidr_block = "0.0.0.0/0", gateway_id = "igw-11111111" }] }
}
override_data {
  override_during = plan
  target          = data.aws_subnet.selected["subnet-22222222"]
  values          = { vpc_id = "vpc-12345678", state = "available", cidr_block = "10.0.2.0/24", available_ip_address_count = 100, ipv6_native = false, map_public_ip_on_launch = false, availability_zone_id = "use1-az2" }
}
override_data {
  override_during = plan
  target          = data.aws_route_tables.explicit["subnet-22222222"]
  values          = { ids = ["rtb-22222222"] }
}
override_data {
  override_during = plan
  target          = data.aws_route_table.effective["subnet-22222222"]
  values          = { id = "rtb-22222222", routes = [{ cidr_block = "0.0.0.0/0", gateway_id = "igw-11111111" }] }
}
override_data {
  override_during = plan
  target          = data.aws_subnet.selected["subnet-33333333"]
  values          = { vpc_id = "vpc-12345678", state = "available", cidr_block = "10.0.3.0/24", available_ip_address_count = 100, ipv6_native = false, map_public_ip_on_launch = false, availability_zone_id = "use1-az1" }
}
override_data {
  override_during = plan
  target          = data.aws_route_tables.explicit["subnet-33333333"]
  values          = { ids = ["rtb-33333333"] }
}
override_data {
  override_during = plan
  target          = data.aws_route_table.effective["subnet-33333333"]
  values          = { id = "rtb-33333333", routes = [{ cidr_block = "0.0.0.0/0", nat_gateway_id = "nat-11111111" }] }
}
override_data {
  override_during = plan
  target          = data.aws_subnet.selected["subnet-44444444"]
  values          = { vpc_id = "vpc-12345678", state = "available", cidr_block = "10.0.4.0/24", available_ip_address_count = 100, ipv6_native = false, map_public_ip_on_launch = false, availability_zone_id = "use1-az2" }
}
override_data {
  override_during = plan
  target          = data.aws_route_tables.explicit["subnet-44444444"]
  values          = { ids = [] }
}
override_data {
  override_during = plan
  target          = data.aws_route_table.effective["subnet-44444444"]
  values          = { id = "rtb-99999999", routes = [{ cidr_block = "0.0.0.0/0", nat_gateway_id = "nat-11111111" }] }
}

run "existing_routing" {
  command = plan
  assert {
    condition = (
      length(data.aws_nat_gateway.existing) == 2 &&
      data.aws_route_table.effective["subnet-44444444"].route_table_id == "rtb-99999999" &&
      data.aws_route_table.effective["subnet-11111111"].route_table_id == "rtb-11111111" &&
      aws_lb.app_alb.subnets == toset(var.public_subnets) &&
      aws_ecs_service.app_service.network_configuration[0].subnets == toset(var.private_subnets) &&
      !aws_ecs_service.app_service.network_configuration[0].assign_public_ip
    )
    error_message = "Check existing routing."
  }
}

run "external_ownership" {
  command = plan
  assert {
    condition = (
      length(aws_vpc.app) == 0 &&
      length(aws_subnet.public) == 0 &&
      length(aws_subnet.private) == 0 &&
      length(aws_internet_gateway.app) == 0 &&
      length(aws_route_table.private) == 0 &&
      length(aws_route_table.public) == 0 &&
      length(aws_nat_gateway.app) == 0 &&
      length(aws_vpc_endpoint.interface) == 0 &&
      length(aws_vpc_endpoint.s3) == 0
    )
    error_message = "Check external ownership."
  }
}

run "missing_vpc" {
  command = plan
  variables {
    vpc_id = ""
  }
  expect_failures = [aws_security_group.alb_sg]
}

run "missing_public" {
  command = plan
  variables {
    public_subnets = []
  }
  expect_failures = [aws_security_group.alb_sg]
}

run "missing_private" {
  command = plan
  variables {
    private_subnets = []
  }
  expect_failures = [aws_security_group.alb_sg]
}

run "shared_subnet" {
  command = plan
  variables {
    private_subnets = ["subnet-11111111", "subnet-44444444"]
  }
  expect_failures = [aws_security_group.alb_sg]
}

run "mixed_existing" {
  command = plan
  variables {
    outbound_mode = "single_nat"
  }
  expect_failures = [aws_security_group.alb_sg]
}

run "duplicate_subnets" {
  command = plan
  variables {
    private_subnets = ["subnet-33333333", "subnet-33333333"]
  }
  expect_failures = [var.private_subnets]
}

run "bad_id" {
  command = plan
  variables {
    vpc_id = "default"
  }
  expect_failures = [var.vpc_id]
}

run "default_vpc" {
  command = plan
  override_data {
    override_during = plan
    target          = data.aws_vpc.existing[0]
    values          = { owner_id = "123456789012", default = true, enable_dns_support = true, enable_dns_hostnames = true, main_route_table_id = "rtb-99999999" }
  }
  expect_failures = [data.aws_vpc.existing[0]]
}

run "dns_disabled" {
  command = plan
  override_data {
    override_during = plan
    target          = data.aws_vpc.existing[0]
    values          = { owner_id = "123456789012", default = false, enable_dns_support = false, enable_dns_hostnames = true, main_route_table_id = "rtb-99999999" }
  }
  expect_failures = [data.aws_vpc.existing[0]]
}

run "foreign_subnet" {
  command = plan
  override_data {
    override_during = plan
    target          = data.aws_subnet.selected["subnet-11111111"]
    values          = { vpc_id = "vpc-99999999", state = "available", cidr_block = "10.0.1.0/24", available_ip_address_count = 100, ipv6_native = false, map_public_ip_on_launch = false, availability_zone_id = "use1-az1" }
  }
  expect_failures = [data.aws_subnet.selected["subnet-11111111"]]
}

run "alb_free_ips" {
  command = plan
  override_data {
    override_during = plan
    target          = data.aws_subnet.selected["subnet-11111111"]
    values          = { vpc_id = "vpc-12345678", state = "available", cidr_block = "10.0.1.0/24", available_ip_address_count = 7, ipv6_native = false, map_public_ip_on_launch = false, availability_zone_id = "use1-az1" }
  }
  expect_failures = [data.aws_subnet.selected["subnet-11111111"]]
}

run "private_free_ips" {
  command = plan
  override_data {
    override_during = plan
    target          = data.aws_subnet.selected["subnet-33333333"]
    values          = { vpc_id = "vpc-12345678", state = "available", cidr_block = "10.0.3.0/24", available_ip_address_count = 1, ipv6_native = false, map_public_ip_on_launch = false, availability_zone_id = "use1-az1" }
  }
  expect_failures = [data.aws_subnet.selected["subnet-33333333"]]
}

run "auto_public" {
  command = plan
  override_data {
    override_during = plan
    target          = data.aws_subnet.selected["subnet-33333333"]
    values          = { vpc_id = "vpc-12345678", state = "available", cidr_block = "10.0.3.0/24", available_ip_address_count = 100, ipv6_native = false, map_public_ip_on_launch = true, availability_zone_id = "use1-az1" }
  }
  expect_failures = [data.aws_subnet.selected["subnet-33333333"]]
}

run "wrong_igw" {
  command = plan
  override_data {
    override_during = plan
    target          = data.aws_route_table.effective["subnet-11111111"]
    values          = { routes = [{ cidr_block = "0.0.0.0/0", gateway_id = "igw-22222222" }] }
  }
  expect_failures = [data.aws_route_table.effective["subnet-11111111"]]
}

run "private_igw" {
  command = plan
  override_data {
    override_during = plan
    target          = data.aws_route_table.effective["subnet-33333333"]
    values          = { routes = [{ cidr_block = "0.0.0.0/0", gateway_id = "igw-11111111" }] }
  }
  expect_failures = [data.aws_route_table.effective["subnet-33333333"]]
}

run "no_route" {
  command = plan
  override_data {
    override_during = plan
    target          = data.aws_route_table.effective["subnet-33333333"]
    values          = { routes = [] }
  }
  expect_failures = [data.aws_route_table.effective["subnet-33333333"]]
}

run "bad_nat" {
  command = plan
  override_data {
    override_during = plan
    target          = data.aws_nat_gateway.existing
    values          = { connectivity_type = "private", subnet_id = "subnet-11111111" }
  }
  expect_failures = [data.aws_nat_gateway.existing]
}

run "mismatched_zones" {
  command = plan
  override_data {
    override_during = plan
    target          = data.aws_subnet.selected["subnet-44444444"]
    values          = { vpc_id = "vpc-12345678", state = "available", cidr_block = "10.0.4.0/24", available_ip_address_count = 100, ipv6_native = false, map_public_ip_on_launch = false, availability_zone_id = "use1-az3" }
  }
  expect_failures = [aws_security_group.alb_sg]
}

run "blackhole" {
  command = plan
  override_data {
    override_during = plan
    target          = data.aws_route_tables.blackhole[0]
    values          = { ids = ["rtb-11111111"] }
  }
  expect_failures = [data.aws_route_table.effective["subnet-11111111"]]
}

run "missing_review" {
  command = plan
  variables {
    existing_network_review = null
  }
  expect_failures = [aws_security_group.alb_sg]
}

run "bad_pin" {
  command = plan
  variables {
    existing_network_review = { path = "tests/mock-network.json", sha256 = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" }
  }
  expect_failures = [aws_security_group.alb_sg]
}

run "changed_main" {
  command = plan
  override_data {
    target          = data.aws_route_table.effective["subnet-44444444"]
    override_during = plan
    values          = { id = "rtb-77777777", routes = [{ cidr_block = "0.0.0.0/0", nat_gateway_id = "nat-11111111" }] }
  }
  expect_failures = [aws_security_group.alb_sg]
}

run "reject_propagated" {
  command = plan
  override_data {
    target          = data.aws_route_tables.unsupported["propagated"]
    override_during = plan
    values          = { ids = ["rtb-33333333"] }
  }
  expect_failures = [data.aws_route_table.effective["subnet-33333333"]]
}

run "reject_prefix_list" {
  command = plan
  override_data {
    target          = data.aws_route_tables.unsupported["prefix_list"]
    override_during = plan
    values          = { ids = ["rtb-99999999"] }
  }
  expect_failures = [data.aws_route_table.effective["subnet-44444444"]]
}

run "reject_endpoint" {
  command = plan
  override_data {
    target          = data.aws_route_tables.unsupported["endpoint"]
    override_during = plan
    values          = { ids = ["rtb-11111111"] }
  }
  expect_failures = [data.aws_route_table.effective["subnet-11111111"]]
}

run "reject_transit" {
  command = plan
  override_data {
    target          = data.aws_route_tables.unsupported["transit"]
    override_during = plan
    values          = { ids = ["rtb-22222222"] }
  }
  expect_failures = [data.aws_route_table.effective["subnet-22222222"]]
}

run "reject_peering" {
  command = plan
  override_data {
    target          = data.aws_route_tables.unsupported["peering"]
    override_during = plan
    values          = { ids = ["rtb-33333333"] }
  }
  expect_failures = [data.aws_route_table.effective["subnet-33333333"]]
}

run "edge_inspection" {
  command = plan
  override_data {
    target          = data.aws_route_tables.edge[0]
    override_during = plan
    values          = { ids = ["rtb-66666666"] }
  }
  expect_failures = [data.aws_route_tables.edge[0]]
}

run "foreign_vpc_owner" {
  command = plan
  override_data {
    target          = data.aws_vpc.existing[0]
    override_during = plan
    values          = { owner_id = "987654321098", default = false, enable_dns_support = true, enable_dns_hostnames = true, main_route_table_id = "rtb-99999999" }
  }
  expect_failures = [data.aws_vpc.existing[0]]
}

run "unexpected_target" {
  command = plan
  override_data {
    target          = data.aws_route_table.effective["subnet-33333333"]
    override_during = plan
    values          = { id = "rtb-33333333", routes = [{ cidr_block = "0.0.0.0/0", nat_gateway_id = "nat-11111111" }, { cidr_block = "10.4.0.0/16", network_interface_id = "eni-11111111" }] }
  }
  expect_failures = [data.aws_route_table.effective["subnet-33333333"]]
}

run "unrelated_table" {
  command = plan
  override_data {
    target          = data.aws_route_tables.unsupported["endpoint"]
    override_during = plan
    values          = { ids = ["rtb-77777777"] }
  }
  assert {
    condition     = (local.review_matches)
    error_message = "Check unrelated table."
  }
}

run "filter_contract" {
  command = plan
  assert {
    condition = (one(data.aws_route_tables.unsupported["propagated"].filter).name == "route.origin" &&
      contains(one(data.aws_route_tables.unsupported["propagated"].filter).values, "EnableVgwRoutePropagation") &&
      one(data.aws_route_tables.unsupported["prefix_list"].filter).name == "route.destination-prefix-list-id" &&
      contains(one(data.aws_route_tables.unsupported["prefix_list"].filter).values, "pl-*") &&
      one(data.aws_route_tables.unsupported["endpoint"].filter).name == "route.gateway-id" &&
      contains(one(data.aws_route_tables.unsupported["endpoint"].filter).values, "vpce-*") &&
    one(data.aws_route_tables.edge[0].filter).name == "association.gateway-id")
    error_message = "Check filter contract."
  }
}
