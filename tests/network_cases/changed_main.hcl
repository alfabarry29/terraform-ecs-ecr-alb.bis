run "changed_main" {
  command = plan
  override_data {
    target          = module.networking.data.aws_route_table.effective["subnet-44444444"]
    override_during = plan
    values          = { id = "rtb-77777777", routes = [{ cidr_block = "0.0.0.0/0", nat_gateway_id = "nat-11111111" }] }
  }

}
