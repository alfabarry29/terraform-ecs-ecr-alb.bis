# No inputs. Only terraform test overrides this module's clock and purpose.
output "now" {
  value = plantimestamp()
}

output "purpose" {
  value = "operational"
}
