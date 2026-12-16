run "shared_subnet" {
  command = plan
  variables {
    private_subnets = ["subnet-11111111", "subnet-44444444"]
  }

}
