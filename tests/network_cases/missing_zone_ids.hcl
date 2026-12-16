run "missing_zone_ids" {
  command = plan
  variables {
    managed_zone_ids = []
  }

}
