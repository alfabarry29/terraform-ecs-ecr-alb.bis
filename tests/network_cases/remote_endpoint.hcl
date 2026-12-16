run "remote_endpoint" {
  command = plan
  variables {
    app_secret_arn = "arn:aws:secretsmanager:us-west-2:123456789012:secret:team/app-abc123"
  }

}
