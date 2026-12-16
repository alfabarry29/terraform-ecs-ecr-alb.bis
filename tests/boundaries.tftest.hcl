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
