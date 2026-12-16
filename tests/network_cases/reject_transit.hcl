run "reject_transit" {
  command = plan
  override_data {
    target          = module.networking.data.aws_route_tables.unsupported["transit"]
    override_during = plan
    values          = { ids = ["rtb-22222222"] }
  }

}
