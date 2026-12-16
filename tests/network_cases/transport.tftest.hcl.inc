run "public_tls" {
  command = plan
  variables {
    environment = "prod"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode = "disabled"
  }
  assert {
    condition     = module.networking.probe_aws_vpc_security_group_ingress_rule_https[0].from_port == 443 && module.networking.probe_aws_vpc_security_group_ingress_rule_https[0].security_group_id == module.networking.probe_aws_security_group_alb_sg.id
    error_message = "Check public_tls."
  }
}

run "private_backend" {
  command = plan
  variables {
    environment = "prod"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode = "disabled"
  }
  assert {
    condition     = !aws_ecs_service.app_service.network_configuration[0].assign_public_ip && module.networking.probe_aws_vpc_security_group_ingress_rule_allow_alb_to_tasks.referenced_security_group_id == module.networking.probe_aws_security_group_alb_sg.id
    error_message = "Check private_backend."
  }
}

run "secret_free" {
  command = plan
  variables {
    environment = "prod"
    certificate = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode = "disabled"
  }
  assert {
    condition     = (module.iam.permissions_ready && !local.has_secret_arn) && length(module.networking.probe_aws_vpc_endpoint_interface) == 3
    error_message = "Check secret_free."
  }
}

run "endpoint" {
  command = plan
  variables {
    environment    = "prod"
    certificate    = { "mode" : "existing", "hostname" : "app.example.test", "arn" : "arn:aws:acm:us-east-1:123456789012:certificate/11111111-1111-1111-1111-111111111111" }
    secret_mode    = "required"
    app_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture-abc123"
  }
  assert {
    condition     = module.networking.probe_aws_vpc_endpoint_interface["secretsmanager"].private_dns_enabled
    error_message = "Check endpoint."
  }
}
