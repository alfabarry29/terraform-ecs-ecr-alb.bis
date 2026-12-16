run "unavailable_zone" {
  command = plan
  variables {
    managed_zone_ids = ["use1-az1", "use1-az9"]
  }

}
