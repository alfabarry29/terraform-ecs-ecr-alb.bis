run "remote_secret" {
  command = plan
  variables {
    app_secret_arn = "arn:aws:secretsmanager:us-west-1:123456789012:secret:fixture-abc123"
  }

}
