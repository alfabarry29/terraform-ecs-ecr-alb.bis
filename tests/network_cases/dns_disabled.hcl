run "dns_disabled" {
  command = plan
  override_data {
    override_during = plan
    target          = module.networking.data.aws_vpc.existing[0]
    values          = { owner_id = "123456789012", default = false, enable_dns_support = false, enable_dns_hostnames = true, main_route_table_id = "rtb-99999999" }
  }

}
