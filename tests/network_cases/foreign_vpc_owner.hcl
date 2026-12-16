run "foreign_vpc_owner" {
  command = plan
  override_data {
    target          = module.networking.data.aws_vpc.existing[0]
    override_during = plan
    values          = { owner_id = "987654321098", default = false, enable_dns_support = true, enable_dns_hostnames = true, main_route_table_id = "rtb-99999999" }
  }

}
