# Preserve all existing instances, including conditional secret grants.
moved {
  from = aws_iam_policy.execution
  to   = module.iam.aws_iam_policy.execution
}

moved {
  from = aws_iam_role.ecs_task_execution_role
  to   = module.iam.aws_iam_role.ecs_task_execution_role
}

moved {
  from = aws_iam_role_policy_attachment.ecs_task_execution_role_policy
  to   = module.iam.aws_iam_role_policy_attachment.ecs_task_execution_role_policy
}

moved {
  from = aws_iam_policy.ecs_task_secrets_policy
  to   = module.iam.aws_iam_policy.ecs_task_secrets_policy
}

moved {
  from = aws_iam_role_policy_attachment.ecs_task_secrets_attach
  to   = module.iam.aws_iam_role_policy_attachment.ecs_task_secrets_attach
}

moved {
  from = aws_vpc.app
  to   = module.networking.aws_vpc.app
}

moved {
  from = aws_internet_gateway.app
  to   = module.networking.aws_internet_gateway.app
}

moved {
  from = aws_subnet.public
  to   = module.networking.aws_subnet.public
}

moved {
  from = aws_route_table.public
  to   = module.networking.aws_route_table.public
}

moved {
  from = aws_route_table_association.public
  to   = module.networking.aws_route_table_association.public
}

moved {
  from = aws_subnet.private
  to   = module.networking.aws_subnet.private
}

moved {
  from = aws_route_table.private
  to   = module.networking.aws_route_table.private
}

moved {
  from = aws_route_table_association.private
  to   = module.networking.aws_route_table_association.private
}

moved {
  from = aws_route.public
  to   = module.networking.aws_route.public
}

moved {
  from = aws_eip.nat
  to   = module.networking.aws_eip.nat
}

moved {
  from = aws_nat_gateway.app
  to   = module.networking.aws_nat_gateway.app
}

moved {
  from = aws_route.nat
  to   = module.networking.aws_route.nat
}

moved {
  from = aws_vpc_endpoint.interface
  to   = module.networking.aws_vpc_endpoint.interface
}

moved {
  from = aws_vpc_endpoint.s3
  to   = module.networking.aws_vpc_endpoint.s3
}

moved {
  from = aws_security_group.alb_sg
  to   = module.networking.aws_security_group.alb_sg
}

moved {
  from = aws_security_group.app_task_sg
  to   = module.networking.aws_security_group.app_task_sg
}

moved {
  from = aws_security_group.endpoint
  to   = module.networking.aws_security_group.endpoint
}

moved {
  from = aws_vpc_security_group_ingress_rule.http
  to   = module.networking.aws_vpc_security_group_ingress_rule.http
}

moved {
  from = aws_vpc_security_group_egress_rule.backend
  to   = module.networking.aws_vpc_security_group_egress_rule.backend
}

moved {
  from = aws_vpc_security_group_ingress_rule.allow_alb_to_tasks
  to   = module.networking.aws_vpc_security_group_ingress_rule.allow_alb_to_tasks
}

moved {
  from = aws_vpc_security_group_ingress_rule.endpoint
  to   = module.networking.aws_vpc_security_group_ingress_rule.endpoint
}

moved {
  from = aws_vpc_security_group_egress_rule.https
  to   = module.networking.aws_vpc_security_group_egress_rule.https
}

moved {
  from = aws_vpc_security_group_egress_rule.s3
  to   = module.networking.aws_vpc_security_group_egress_rule.s3
}

moved {
  from = aws_vpc_security_group_ingress_rule.https
  to   = module.networking.aws_vpc_security_group_ingress_rule.https
}

moved {
  from = aws_lb.app_alb
  to   = module.edge.aws_lb.app_alb
}
moved {
  from = aws_lb_target_group.app_tg
  to   = module.edge.aws_lb_target_group.app_tg
}
moved {
  from = aws_lb_listener.app_listener
  to   = module.edge.aws_lb_listener.app_listener
}
moved {
  from = aws_lb_listener.https
  to   = module.edge.aws_lb_listener.https
}

moved {
  from = aws_ecs_cluster.app_cluster
  to   = module.ecs.aws_ecs_cluster.app_cluster
}

moved {
  from = aws_ecs_task_definition.app_task
  to   = module.ecs.aws_ecs_task_definition.app_task
}

moved {
  from = aws_ecs_service.app_service
  to   = module.ecs.aws_ecs_service.app_service
}

moved {
  from = aws_ecr_repository.app_repo
  to   = module.ecr.aws_ecr_repository.app_repo
}

moved {
  from = aws_cloudwatch_log_group.ecs_log_group
  to   = module.cloudwatch.aws_cloudwatch_log_group.ecs_log_group
}
