output "load_balancer_arn" {
  value = aws_lb.app_alb.arn
}
output "dns_name" {
  value = aws_lb.app_alb.dns_name
}
output "zone_id" {
  value = aws_lb.app_alb.zone_id
}
output "target_group_arn" {
  value = aws_lb_target_group.app_tg.arn
}
output "http_listener_arn" {
  value = aws_lb_listener.app_listener.arn
}
output "https_listener_arn" {
  value = var.https_enabled ? aws_lb_listener.https[0].arn : null
}
output "listeners_ready" {
  value      = true
  depends_on = [aws_lb_listener.app_listener, aws_lb_listener.https]
}
