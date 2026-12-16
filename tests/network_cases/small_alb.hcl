run "small_alb" {
  command = plan
  variables {
    managed_cidrs = { vpc = "10.0.0.0/16", public = ["10.0.1.0/28", "10.0.2.0/24"], private = ["10.0.11.0/24", "10.0.12.0/24"] }
  }

}
