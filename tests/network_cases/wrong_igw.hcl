run "wrong_igw" {
  command = plan
  override_data {
    override_during = plan
    target          = module.networking.data.aws_route_table.effective["subnet-11111111"]
    values          = { routes = [{ cidr_block = "0.0.0.0/0", gateway_id = "igw-22222222" }] }
  }

}
