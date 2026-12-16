run "arm_restricted" {
  command = plan
  variables {
    managed_zone_ids = ["use1-az1", "use1-az3"]
    cpu_architecture = "ARM64"
  }

}
