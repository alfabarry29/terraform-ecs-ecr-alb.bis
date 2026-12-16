run "missing_private" {
  command = plan
  variables {
    private_subnets = []
  }

}
