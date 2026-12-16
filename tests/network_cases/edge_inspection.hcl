run "edge_inspection" {
  command = plan
  override_data {
    target          = module.networking.data.aws_route_tables.edge[0]
    override_during = plan
    values          = { ids = ["rtb-66666666"] }
  }

}
