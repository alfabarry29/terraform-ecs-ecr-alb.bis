output "writer_templates" {
  value = { for env, doc in local.grants : env => { role = lookup(var.roles, env, null), policy = jsonencode(doc) } }
}
output "backend_settings" {
  value = { for env, g in local.envs : env => {
    bucket               = local.stores[g], key = local.keys[env], region = "us-east-1", use_lockfile = true, encrypt = true
    workspace_key_prefix = "terraform-project-4/${env}/workspaces"
    allowed_account_ids  = [var.owner]
    kms_key_id           = env == "prod" ? var.production_key : null
    assume_role          = { role_arn = lookup(var.roles, env, null) }
  } }
}
