# Plan only. Fixture account and digest values are synthetic.
mock_provider "aws" {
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


run "no_secret" {
  command = plan
  assert {
    condition     = (length(aws_vpc_endpoint.interface) == 3 && !contains(keys(aws_vpc_endpoint.interface), "secretsmanager") && (module.iam.permissions_ready && !local.has_secret_arn))
    error_message = "Check no secret."
  }
}

run "invalid_partial" {
  command = plan
  variables {
    app_secret_arn = "app"
  }
  expect_failures = [var.app_secret_arn]
}

run "invalid_service" {
  command = plan
  variables {
    app_secret_arn = "arn:aws:ssm:us-east-1:123456789012:secret:team/app-abc123"
  }
  expect_failures = [var.app_secret_arn]
}

run "invalid_partition" {
  command = plan
  variables {
    app_secret_arn = "arn:aws-cn:secretsmanager:us-east-1:123456789012:secret:team/app-abc123"
  }
  expect_failures = [var.app_secret_arn]
}

run "invalid_region" {
  command = plan
  variables {
    app_secret_arn = "arn:aws:secretsmanager::123456789012:secret:team/app-abc123"
  }
  expect_failures = [var.app_secret_arn]
}

run "invalid_bad_region" {
  command = plan
  variables {
    app_secret_arn = "arn:aws:secretsmanager:not-a-region:123456789012:secret:team/app-abc123"
  }
  expect_failures = [var.app_secret_arn]
}

run "invalid_account" {
  command = plan
  variables {
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:12345:secret:team/app-abc123"
  }
  expect_failures = [var.app_secret_arn]
}

run "invalid_resource" {
  command = plan
  variables {
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:key:team/app-abc123"
  }
  expect_failures = [var.app_secret_arn]
}

run "invalid_suffix" {
  command = plan
  variables {
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:team/app-abc12"
  }
  expect_failures = [var.app_secret_arn]
}

run "invalid_space_before" {
  command = plan
  variables {
    app_secret_arn = " arn:aws:secretsmanager:us-east-1:123456789012:secret:team/app-abc123"
  }
  expect_failures = [var.app_secret_arn]
}

run "invalid_space_after" {
  command = plan
  variables {
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:team/app-abc123 "
  }
  expect_failures = [var.app_secret_arn]
}

run "invalid_space_only" {
  command = plan
  variables {
    app_secret_arn = " "
  }
  expect_failures = [var.app_secret_arn]
}

run "invalid_selector" {
  command = plan
  variables {
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:team/app-abc123:password::"
  }
  expect_failures = [var.app_secret_arn]
}

run "invalid_bad_name" {
  command = plan
  variables {
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:team*-abc123"
  }
  expect_failures = [var.app_secret_arn]
}

run "remote_endpoint" {
  command = plan
  variables {
    app_secret_arn = "arn:aws:secretsmanager:us-west-2:123456789012:secret:team/app-abc123"
  }
  expect_failures = [aws_security_group.alb_sg]
}

run "regional" {
  command = plan
  variables {
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:team/app-abc123"
  }
  assert {
    condition = (length(aws_vpc_endpoint.interface) == 4 &&
      aws_vpc_endpoint.interface["secretsmanager"].service_name == "com.amazonaws.us-east-1.secretsmanager" &&
    (module.iam.permissions_ready && local.has_secret_arn))
    error_message = "Check regional."
  }
}

run "replica" {
  command = plan
  variables {
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:team/replica-abc123"
  }
  assert {
    condition = (length(aws_vpc_endpoint.interface) == 4 &&
      aws_vpc_endpoint.interface["secretsmanager"].service_name == "com.amazonaws.us-east-1.secretsmanager" &&
    (module.iam.permissions_ready && local.has_secret_arn))
    error_message = "Check replica."
  }
}

run "single_nat_remote" {
  command = plan
  variables {
    outbound_mode  = "single_nat"
    app_secret_arn = "arn:aws:secretsmanager:us-west-2:123456789012:secret:team/app-abc123"
  }
  assert {
    condition     = (length(aws_vpc_endpoint.interface) == 0 && (module.iam.permissions_ready && local.has_secret_arn))
    error_message = "Check single nat remote."
  }
}

run "nat_per_az_remote" {
  command = plan
  variables {
    outbound_mode  = "nat_per_az"
    app_secret_arn = "arn:aws:secretsmanager:us-west-2:123456789012:secret:team/app-abc123"
  }
  assert {
    condition     = (length(aws_vpc_endpoint.interface) == 0 && (module.iam.permissions_ready && local.has_secret_arn))
    error_message = "Check nat per az remote."
  }
}

run "prohibited_0_0" {
  command = plan
  variables {
    managed_cidrs = {
      vpc     = "0.0.0.0/16"
      public  = ["0.0.0.0/27", "0.0.0.32/27"]
      private = ["0.0.0.64/28", "0.0.0.80/28"]
    }
  }
  expect_failures = [var.managed_cidrs]
}

run "prohibited_127_0" {
  command = plan
  variables {
    managed_cidrs = {
      vpc     = "127.0.0.0/16"
      public  = ["127.0.0.0/27", "127.0.0.32/27"]
      private = ["127.0.0.64/28", "127.0.0.80/28"]
    }
  }
  expect_failures = [var.managed_cidrs]
}

run "prohibited_169_254" {
  command = plan
  variables {
    managed_cidrs = {
      vpc     = "169.254.0.0/16"
      public  = ["169.254.0.0/27", "169.254.0.32/27"]
      private = ["169.254.0.64/28", "169.254.0.80/28"]
    }
  }
  expect_failures = [var.managed_cidrs]
}

run "prohibited_224_0" {
  command = plan
  variables {
    managed_cidrs = {
      vpc     = "224.0.0.0/16"
      public  = ["224.0.0.0/27", "224.0.0.32/27"]
      private = ["224.0.0.64/28", "224.0.0.80/28"]
    }
  }
  expect_failures = [var.managed_cidrs]
}

run "prohibited_0_255_contained" {
  command = plan
  variables {
    managed_cidrs = {
      vpc     = "0.255.0.0/25"
      public  = ["0.255.0.0/27", "0.255.0.32/27"]
      private = ["0.255.0.64/28", "0.255.0.80/28"]
    }
  }
  expect_failures = [var.managed_cidrs]
}

run "prohibited_127_255_contained" {
  command = plan
  variables {
    managed_cidrs = {
      vpc     = "127.255.0.0/25"
      public  = ["127.255.0.0/27", "127.255.0.32/27"]
      private = ["127.255.0.64/28", "127.255.0.80/28"]
    }
  }
  expect_failures = [var.managed_cidrs]
}

run "prohibited_239_255_contained" {
  command = plan
  variables {
    managed_cidrs = {
      vpc     = "239.255.0.0/25"
      public  = ["239.255.0.0/27", "239.255.0.32/27"]
      private = ["239.255.0.64/28", "239.255.0.80/28"]
    }
  }
  expect_failures = [var.managed_cidrs]
}

run "prohibited_169_254_contained" {
  command = plan
  variables {
    managed_cidrs = {
      vpc     = "169.254.0.0/25"
      public  = ["169.254.0.0/27", "169.254.0.32/27"]
      private = ["169.254.0.64/28", "169.254.0.80/28"]
    }
  }
  expect_failures = [var.managed_cidrs]
}

run "permitted_1_0" {
  command = plan
  variables {
    managed_cidrs = {
      vpc     = "1.0.0.0/25"
      public  = ["1.0.0.0/27", "1.0.0.32/27"]
      private = ["1.0.0.64/28", "1.0.0.80/28"]
    }
  }
  assert {
    condition     = (aws_vpc.app[0].cidr_block == var.managed_cidrs.vpc)
    error_message = "Check permitted 1 0."
  }
}

run "permitted_126_255" {
  command = plan
  variables {
    managed_cidrs = {
      vpc     = "126.255.0.0/25"
      public  = ["126.255.0.0/27", "126.255.0.32/27"]
      private = ["126.255.0.64/28", "126.255.0.80/28"]
    }
  }
  assert {
    condition     = (aws_vpc.app[0].cidr_block == var.managed_cidrs.vpc)
    error_message = "Check permitted 126 255."
  }
}

run "permitted_128_0" {
  command = plan
  variables {
    managed_cidrs = {
      vpc     = "128.0.0.0/25"
      public  = ["128.0.0.0/27", "128.0.0.32/27"]
      private = ["128.0.0.64/28", "128.0.0.80/28"]
    }
  }
  assert {
    condition     = (aws_vpc.app[0].cidr_block == var.managed_cidrs.vpc)
    error_message = "Check permitted 128 0."
  }
}

run "permitted_169_253" {
  command = plan
  variables {
    managed_cidrs = {
      vpc     = "169.253.0.0/25"
      public  = ["169.253.0.0/27", "169.253.0.32/27"]
      private = ["169.253.0.64/28", "169.253.0.80/28"]
    }
  }
  assert {
    condition     = (aws_vpc.app[0].cidr_block == var.managed_cidrs.vpc)
    error_message = "Check permitted 169 253."
  }
}

run "permitted_169_255" {
  command = plan
  variables {
    managed_cidrs = {
      vpc     = "169.255.0.0/25"
      public  = ["169.255.0.0/27", "169.255.0.32/27"]
      private = ["169.255.0.64/28", "169.255.0.80/28"]
    }
  }
  assert {
    condition     = (aws_vpc.app[0].cidr_block == var.managed_cidrs.vpc)
    error_message = "Check permitted 169 255."
  }
}

run "permitted_223_255" {
  command = plan
  variables {
    managed_cidrs = {
      vpc     = "223.255.0.0/25"
      public  = ["223.255.0.0/27", "223.255.0.32/27"]
      private = ["223.255.0.64/28", "223.255.0.80/28"]
    }
  }
  assert {
    condition     = (aws_vpc.app[0].cidr_block == var.managed_cidrs.vpc)
    error_message = "Check permitted 223 255."
  }
}

run "permitted_10_0" {
  command = plan
  variables {
    managed_cidrs = {
      vpc     = "10.0.0.0/25"
      public  = ["10.0.0.0/27", "10.0.0.32/27"]
      private = ["10.0.0.64/28", "10.0.0.80/28"]
    }
  }
  assert {
    condition     = (aws_vpc.app[0].cidr_block == var.managed_cidrs.vpc)
    error_message = "Check permitted 10 0."
  }
}

run "permitted_172_16" {
  command = plan
  variables {
    managed_cidrs = {
      vpc     = "172.16.0.0/25"
      public  = ["172.16.0.0/27", "172.16.0.32/27"]
      private = ["172.16.0.64/28", "172.16.0.80/28"]
    }
  }
  assert {
    condition     = (aws_vpc.app[0].cidr_block == var.managed_cidrs.vpc)
    error_message = "Check permitted 172 16."
  }
}

run "permitted_192_168" {
  command = plan
  variables {
    managed_cidrs = {
      vpc     = "192.168.0.0/25"
      public  = ["192.168.0.0/27", "192.168.0.32/27"]
      private = ["192.168.0.64/28", "192.168.0.80/28"]
    }
  }
  assert {
    condition     = (aws_vpc.app[0].cidr_block == var.managed_cidrs.vpc)
    error_message = "Check permitted 192 168."
  }
}

run "permitted_100_64" {
  command = plan
  variables {
    managed_cidrs = {
      vpc     = "100.64.0.0/25"
      public  = ["100.64.0.0/27", "100.64.0.32/27"]
      private = ["100.64.0.64/28", "100.64.0.80/28"]
    }
  }
  assert {
    condition     = (aws_vpc.app[0].cidr_block == var.managed_cidrs.vpc)
    error_message = "Check permitted 100 64."
  }
}
