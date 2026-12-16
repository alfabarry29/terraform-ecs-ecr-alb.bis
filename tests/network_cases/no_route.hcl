run "no_route" {
  command = plan
  override_data {
    override_during = plan
    target          = module.networking.data.aws_route_table.effective["subnet-33333333"]
    values          = { routes = [] }
  }

}
