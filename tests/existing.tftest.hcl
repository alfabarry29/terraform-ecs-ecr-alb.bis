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
  target          = module.networking.data.aws_vpc.existing[0]
  values          = { owner_id = "123456789012", default = false, enable_dns_support = true, enable_dns_hostnames = true, main_route_table_id = "rtb-99999999" }
}
override_data {
  override_during = plan
  target          = module.networking.data.aws_internet_gateway.existing[0]
  values          = { id = "igw-11111111" }
}
override_data {
  override_during = plan
  target          = module.networking.data.aws_route_tables.blackhole[0]
  values          = { ids = [] }
}
override_data {
  override_during = plan
  target          = module.networking.data.aws_nat_gateway.existing
  values          = { connectivity_type = "public", subnet_id = "subnet-11111111" }
}
override_data {
  override_during = plan
  target          = module.networking.data.aws_subnet.selected["subnet-11111111"]
  values          = { vpc_id = "vpc-12345678", state = "available", cidr_block = "10.0.1.0/24", available_ip_address_count = 100, ipv6_native = false, map_public_ip_on_launch = false, availability_zone_id = "use1-az1" }
}
override_data {
  override_during = plan
  target          = module.networking.data.aws_route_tables.explicit["subnet-11111111"]
  values          = { ids = ["rtb-11111111"] }
}
override_data {
  override_during = plan
  target          = module.networking.data.aws_route_table.effective["subnet-11111111"]
  values          = { id = "rtb-11111111", routes = [{ cidr_block = "0.0.0.0/0", gateway_id = "igw-11111111" }] }
}
override_data {
  override_during = plan
  target          = module.networking.data.aws_subnet.selected["subnet-22222222"]
  values          = { vpc_id = "vpc-12345678", state = "available", cidr_block = "10.0.2.0/24", available_ip_address_count = 100, ipv6_native = false, map_public_ip_on_launch = false, availability_zone_id = "use1-az2" }
}
override_data {
  override_during = plan
  target          = module.networking.data.aws_route_tables.explicit["subnet-22222222"]
  values          = { ids = ["rtb-22222222"] }
}
override_data {
  override_during = plan
  target          = module.networking.data.aws_route_table.effective["subnet-22222222"]
  values          = { id = "rtb-22222222", routes = [{ cidr_block = "0.0.0.0/0", gateway_id = "igw-11111111" }] }
}
override_data {
  override_during = plan
  target          = module.networking.data.aws_subnet.selected["subnet-33333333"]
  values          = { vpc_id = "vpc-12345678", state = "available", cidr_block = "10.0.3.0/24", available_ip_address_count = 100, ipv6_native = false, map_public_ip_on_launch = false, availability_zone_id = "use1-az1" }
}
override_data {
  override_during = plan
  target          = module.networking.data.aws_route_tables.explicit["subnet-33333333"]
  values          = { ids = ["rtb-33333333"] }
}
override_data {
  override_during = plan
  target          = module.networking.data.aws_route_table.effective["subnet-33333333"]
  values          = { id = "rtb-33333333", routes = [{ cidr_block = "0.0.0.0/0", nat_gateway_id = "nat-11111111" }] }
}
override_data {
  override_during = plan
  target          = module.networking.data.aws_subnet.selected["subnet-44444444"]
  values          = { vpc_id = "vpc-12345678", state = "available", cidr_block = "10.0.4.0/24", available_ip_address_count = 100, ipv6_native = false, map_public_ip_on_launch = false, availability_zone_id = "use1-az2" }
}
override_data {
  override_during = plan
  target          = module.networking.data.aws_route_tables.explicit["subnet-44444444"]
  values          = { ids = [] }
}
override_data {
  override_during = plan
  target          = module.networking.data.aws_route_table.effective["subnet-44444444"]
  values          = { id = "rtb-99999999", routes = [{ cidr_block = "0.0.0.0/0", nat_gateway_id = "nat-11111111" }] }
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
