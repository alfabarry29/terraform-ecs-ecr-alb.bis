output "vpc_id" {
  value = local.effective_vpc_id
}

output "public_subnets" {
  value      = local.effective_public_subnets
  depends_on = [aws_route.public, aws_route_table_association.public]
}

output "private_subnets" {
  value = local.effective_private_subnets
  depends_on = [
    aws_vpc_security_group_ingress_rule.https,
    aws_route_table_association.private,
    data.aws_nat_gateway.existing,
    aws_route.nat,
    aws_vpc_endpoint.s3,
    aws_vpc_endpoint.interface,
    aws_vpc_security_group_ingress_rule.allow_alb_to_tasks,
    aws_vpc_security_group_ingress_rule.http,
    aws_vpc_security_group_egress_rule.backend,
    aws_vpc_security_group_egress_rule.https,
    aws_vpc_security_group_egress_rule.s3,
    aws_vpc_security_group_ingress_rule.endpoint,
  ]
}

output "alb_security_group_id" {
  value = aws_security_group.alb_sg.id
  # Both listeners inherit the HTTPS ingress dependency through the ALB.
  depends_on = [aws_vpc_security_group_ingress_rule.https]
}

output "task_security_group_id" {
  value = aws_security_group.app_task_sg.id
}
