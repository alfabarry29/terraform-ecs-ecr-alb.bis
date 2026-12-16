run "private_igw" {
  command = plan
  override_data {
    override_during = plan
    target          = module.networking.data.aws_route_table.effective["subnet-33333333"]
    values          = { routes = [{ cidr_block = "0.0.0.0/0", gateway_id = "igw-11111111" }] }
  }

}
