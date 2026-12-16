run "unexpected_target" {
  command = plan
  override_data {
    target          = module.networking.data.aws_route_table.effective["subnet-33333333"]
    override_during = plan
    values          = { id = "rtb-33333333", routes = [{ cidr_block = "0.0.0.0/0", nat_gateway_id = "nat-11111111" }, { cidr_block = "10.4.0.0/16", network_interface_id = "eni-11111111" }] }
  }

}
