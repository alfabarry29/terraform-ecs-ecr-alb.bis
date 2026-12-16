run "bad_nat" {
  command = plan
  override_data {
    override_during = plan
    target          = module.networking.data.aws_nat_gateway.existing
    values          = { connectivity_type = "private", subnet_id = "subnet-11111111" }
  }

}
