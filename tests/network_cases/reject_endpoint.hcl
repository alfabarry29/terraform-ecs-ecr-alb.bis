run "reject_endpoint" {
  command = plan
  override_data {
    target          = module.networking.data.aws_route_tables.unsupported["endpoint"]
    override_during = plan
    values          = { ids = ["rtb-11111111"] }
  }

}
