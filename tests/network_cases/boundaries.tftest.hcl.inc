run "no_secret" {
  command = plan
  assert {
    condition     = (length(module.networking.probe_aws_vpc_endpoint_interface) == 3 && !contains(keys(module.networking.probe_aws_vpc_endpoint_interface), "secretsmanager") && (module.iam.permissions_ready && !local.has_secret_arn))
    error_message = "Check no secret."
  }
}

run "regional" {
  command = plan
  variables {
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:team/app-abc123"
  }
  assert {
    condition = (length(module.networking.probe_aws_vpc_endpoint_interface) == 4 &&
      module.networking.probe_aws_vpc_endpoint_interface["secretsmanager"].service_name == "com.amazonaws.us-east-1.secretsmanager" &&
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
    condition = (length(module.networking.probe_aws_vpc_endpoint_interface) == 4 &&
      module.networking.probe_aws_vpc_endpoint_interface["secretsmanager"].service_name == "com.amazonaws.us-east-1.secretsmanager" &&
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
    condition     = (length(module.networking.probe_aws_vpc_endpoint_interface) == 0 && (module.iam.permissions_ready && local.has_secret_arn))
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
    condition     = (length(module.networking.probe_aws_vpc_endpoint_interface) == 0 && (module.iam.permissions_ready && local.has_secret_arn))
    error_message = "Check nat per az remote."
  }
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
    condition     = (module.networking.probe_aws_vpc_app[0].cidr_block == var.managed_cidrs.vpc)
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
    condition     = (module.networking.probe_aws_vpc_app[0].cidr_block == var.managed_cidrs.vpc)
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
    condition     = (module.networking.probe_aws_vpc_app[0].cidr_block == var.managed_cidrs.vpc)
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
    condition     = (module.networking.probe_aws_vpc_app[0].cidr_block == var.managed_cidrs.vpc)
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
    condition     = (module.networking.probe_aws_vpc_app[0].cidr_block == var.managed_cidrs.vpc)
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
    condition     = (module.networking.probe_aws_vpc_app[0].cidr_block == var.managed_cidrs.vpc)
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
    condition     = (module.networking.probe_aws_vpc_app[0].cidr_block == var.managed_cidrs.vpc)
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
    condition     = (module.networking.probe_aws_vpc_app[0].cidr_block == var.managed_cidrs.vpc)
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
    condition     = (module.networking.probe_aws_vpc_app[0].cidr_block == var.managed_cidrs.vpc)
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
    condition     = (module.networking.probe_aws_vpc_app[0].cidr_block == var.managed_cidrs.vpc)
    error_message = "Check permitted 100 64."
  }
}
