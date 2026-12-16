run "existing_routing" {
  command = plan
  assert {
    condition = (
      length(module.networking.probe_data_aws_nat_gateway_existing) == 2 &&
      module.networking.probe_data_aws_route_table_effective["subnet-44444444"].route_table_id == "rtb-99999999" &&
      module.networking.probe_data_aws_route_table_effective["subnet-11111111"].route_table_id == "rtb-11111111" &&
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
      length(module.networking.probe_aws_vpc_app) == 0 &&
      length(module.networking.probe_aws_subnet_public) == 0 &&
      length(module.networking.probe_aws_subnet_private) == 0 &&
      length(module.networking.probe_aws_internet_gateway_app) == 0 &&
      length(module.networking.probe_aws_route_table_private) == 0 &&
      length(module.networking.probe_aws_route_table_public) == 0 &&
      length(module.networking.probe_aws_nat_gateway_app) == 0 &&
      length(module.networking.probe_aws_vpc_endpoint_interface) == 0 &&
      length(module.networking.probe_aws_vpc_endpoint_s3) == 0
    )
    error_message = "Check external ownership."
  }
}

run "unrelated_table" {
  command = plan
  override_data {
    target          = module.networking.data.aws_route_tables.unsupported["endpoint"]
    override_during = plan
    values          = { ids = ["rtb-77777777"] }
  }
  assert {
    condition     = (module.networking.probe_local_review_matches)
    error_message = "Check unrelated table."
  }
}

run "filter_contract" {
  command = plan
  assert {
    condition = (one(module.networking.probe_data_aws_route_tables_unsupported["propagated"].filter).name == "route.origin" &&
      contains(one(module.networking.probe_data_aws_route_tables_unsupported["propagated"].filter).values, "EnableVgwRoutePropagation") &&
      one(module.networking.probe_data_aws_route_tables_unsupported["prefix_list"].filter).name == "route.destination-prefix-list-id" &&
      contains(one(module.networking.probe_data_aws_route_tables_unsupported["prefix_list"].filter).values, "pl-*") &&
      one(module.networking.probe_data_aws_route_tables_unsupported["endpoint"].filter).name == "route.gateway-id" &&
      contains(one(module.networking.probe_data_aws_route_tables_unsupported["endpoint"].filter).values, "vpce-*") &&
    one(module.networking.probe_data_aws_route_tables_edge[0].filter).name == "association.gateway-id")
    error_message = "Check filter contract."
  }
}
