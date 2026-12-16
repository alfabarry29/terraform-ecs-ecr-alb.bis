run "managed" {
  command = plan
  assert {
    condition = (
      module.networking.probe_aws_vpc_app[0].enable_dns_support &&
      module.networking.probe_aws_vpc_app[0].enable_dns_hostnames &&
      module.networking.probe_aws_vpc_app[0].cidr_block == "10.0.0.0/16" &&
      length(module.networking.probe_aws_subnet_public) == 2 &&
      length(module.networking.probe_aws_subnet_private) == 2 &&
      length(module.networking.probe_data_aws_subnet_selected) == 0
    )
    error_message = "Check managed."
  }
}

run "x86_allowed" {
  command = plan
  variables {
    managed_zone_ids = ["use1-az1", "use1-az3"]
  }
  assert {
    condition = (
      module.networking.probe_aws_subnet_private["b"].availability_zone_id == "use1-az3" &&
      aws_ecs_task_definition.app_task.runtime_platform[0].cpu_architecture == "X86_64"
    )
    error_message = "Check x86 allowed."
  }
}

run "alb_public" {
  command = plan
  assert {
    condition = (
      !aws_lb.app_alb.internal &&
      aws_lb.app_alb.subnets == toset(["subnet-11111111", "subnet-22222222"]) &&
      aws_lb_target_group.app_tg.vpc_id == module.networking.probe_aws_vpc_app[0].id &&
      aws_lb_target_group.app_tg.target_type == "ip" &&
      aws_lb_target_group.app_tg.health_check[0].path == "/" &&
      aws_lb_listener.app_listener.default_action[0].target_group_arn == aws_lb_target_group.app_tg.arn
    )
    error_message = "Check alb public."
  }
}

run "alb_only_ingress" {
  command = plan
  assert {
    condition = (
      module.networking.probe_aws_vpc_security_group_ingress_rule_allow_alb_to_tasks.referenced_security_group_id == "sg-12345678" &&
      module.networking.probe_aws_vpc_security_group_ingress_rule_allow_alb_to_tasks.security_group_id == "sg-22222222" &&
      module.networking.probe_aws_vpc_security_group_ingress_rule_allow_alb_to_tasks.from_port == 80 &&
      module.networking.probe_aws_vpc_security_group_ingress_rule_allow_alb_to_tasks.to_port == 80 &&
      module.networking.probe_aws_vpc_security_group_egress_rule_backend.referenced_security_group_id == "sg-22222222" &&
      module.networking.probe_aws_vpc_security_group_ingress_rule_http.from_port == 80 &&
      module.networking.probe_aws_vpc_security_group_ingress_rule_http.to_port == 80
    )
    error_message = "Check alb only ingress."
  }
}

run "endpoint_https" {
  command = plan
  assert {
    condition = (
      module.networking.probe_aws_vpc_security_group_ingress_rule_endpoint[0].referenced_security_group_id == "sg-22222222" &&
      module.networking.probe_aws_vpc_security_group_ingress_rule_endpoint[0].from_port == 443 &&
      module.networking.probe_aws_vpc_security_group_ingress_rule_endpoint[0].to_port == 443 &&
      module.networking.probe_aws_vpc_security_group_egress_rule_https.referenced_security_group_id == "sg-33333333" &&
      module.networking.probe_aws_vpc_security_group_egress_rule_s3[0].prefix_list_id == "pl-12345678"
    )
    error_message = "Check endpoint https."
  }
}

run "routes" {
  command = plan
  assert {
    condition = (
      length(module.networking.probe_aws_route_nat) == 0 &&
      length(module.networking.probe_aws_route_public) == 2 &&
      alltrue([for k, r in module.networking.probe_aws_route_public : r.gateway_id == module.networking.probe_aws_internet_gateway_app[0].id &&
        r.route_table_id == module.networking.probe_aws_route_table_public[k].id &&
        r.destination_cidr_block == "0.0.0.0/0" &&
        module.networking.probe_aws_route_table_association_private[k].route_table_id == module.networking.probe_aws_route_table_private[k].id &&
        module.networking.probe_aws_route_table_association_private[k].subnet_id == module.networking.probe_aws_subnet_private[k].id &&
      module.networking.probe_aws_route_table_association_public[k].subnet_id == module.networking.probe_aws_subnet_public[k].id])
    )
    error_message = "Check routes."
  }
}

run "s3_private_routes" {
  command = plan
  assert {
    condition = (
      module.networking.probe_aws_vpc_endpoint_s3[0].route_table_ids == toset(["rtb-33333333", "rtb-44444444"]) &&
      module.networking.probe_aws_vpc_endpoint_s3[0].service_name == "com.amazonaws.us-east-1.s3"
    )
    error_message = "Check s3 private routes."
  }
}

run "endpoint_only" {
  command = plan
  assert {
    condition = (
      toset(keys(module.networking.probe_aws_vpc_endpoint_interface)) == toset(["ecr.api", "ecr.dkr", "logs"]) &&
      length(module.networking.probe_aws_nat_gateway_app) == 0 &&
      length(module.networking.probe_aws_eip_nat) == 0 &&
      alltrue([for k, e in module.networking.probe_aws_vpc_endpoint_interface : e.private_dns_enabled &&
        e.service_name == "com.amazonaws.us-east-1.${k}" &&
        e.subnet_ids == toset(module.networking.private_subnets) &&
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
    condition     = (length(module.networking.probe_aws_vpc_endpoint_interface) == 4 && module.networking.probe_aws_vpc_endpoint_interface["secretsmanager"].private_dns_enabled)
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
      length(module.networking.probe_aws_nat_gateway_app) == 1 &&
      length(module.networking.probe_aws_route_nat) == 2 &&
      length(module.networking.probe_aws_vpc_endpoint_interface) == 0 &&
      length(module.networking.probe_aws_vpc_endpoint_s3) == 0 &&
      length(module.networking.probe_aws_security_group_endpoint) == 0 &&
      module.networking.probe_aws_vpc_security_group_egress_rule_https.cidr_ipv4 == "0.0.0.0/0" &&
      module.networking.probe_aws_vpc_security_group_egress_rule_https.to_port == 443 &&
      alltrue([for k, r in module.networking.probe_aws_route_nat : r.route_table_id == module.networking.probe_aws_route_table_private[k].id &&
      r.nat_gateway_id == module.networking.probe_aws_nat_gateway_app["a"].id])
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
      length(module.networking.probe_aws_nat_gateway_app) == 2 &&
      length(module.networking.probe_aws_route_nat) == 2 &&
      length(module.networking.probe_aws_vpc_endpoint_interface) == 0 &&
      length(module.networking.probe_aws_vpc_endpoint_s3) == 0 &&
      length(module.networking.probe_aws_security_group_endpoint) == 0 &&
      module.networking.probe_aws_vpc_security_group_egress_rule_https.cidr_ipv4 == "0.0.0.0/0" &&
      module.networking.probe_aws_vpc_security_group_egress_rule_https.to_port == 443 &&
      alltrue([for k, r in module.networking.probe_aws_route_nat : r.route_table_id == module.networking.probe_aws_route_table_private[k].id &&
      r.nat_gateway_id == module.networking.probe_aws_nat_gateway_app[k].id])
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
      module.networking.probe_aws_vpc_security_group_ingress_rule_allow_alb_to_tasks.cidr_ipv4 == null &&
      module.networking.probe_aws_vpc_security_group_ingress_rule_allow_alb_to_tasks.cidr_ipv6 == null &&
      module.networking.probe_aws_vpc_security_group_ingress_rule_allow_alb_to_tasks.ip_protocol == "tcp" &&
      module.networking.probe_aws_vpc_security_group_ingress_rule_endpoint[0].cidr_ipv4 == null &&
      module.networking.probe_aws_vpc_security_group_egress_rule_https.cidr_ipv4 == null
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
      module.networking.probe_aws_subnet_public["b"].cidr_block == "172.20.16.32/27" &&
      module.networking.probe_aws_subnet_private["b"].cidr_block == "172.20.18.0/23" &&
      local.release_tag == run.managed.frontend_release.tag
    )
    error_message = "Custom non-overlapping networks must not change the image tag."
  }
}
