run "bad_pin" {
  command = plan
  variables {
    existing_network_review = { path = "tests/mock-network.json", sha256 = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" }
  }

}
