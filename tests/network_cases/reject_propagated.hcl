run "reject_propagated" {
  command = plan
  override_data {
    target          = module.networking.data.aws_route_tables.unsupported["propagated"]
    override_during = plan
    values          = { ids = ["rtb-33333333"] }
  }

}
