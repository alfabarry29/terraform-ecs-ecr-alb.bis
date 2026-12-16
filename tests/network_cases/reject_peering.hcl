run "reject_peering" {
  command = plan
  override_data {
    target          = module.networking.data.aws_route_tables.unsupported["peering"]
    override_during = plan
    values          = { ids = ["rtb-33333333"] }
  }

}
