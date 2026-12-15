##############################################
# ECS Fargate Service with ALB + ECR + Secrets
# Project 3 — Tech Apricate Terraform Series
##############################################

#---------------------------------------------
# 1. ECR Repository
#---------------------------------------------
resource "aws_ecr_repository" "app_repo" {
  name                 = local.repository_name
  image_tag_mutability = "IMMUTABLE"
  force_delete         = false

  lifecycle {
    prevent_destroy = true
  }

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = merge(local.common_tags, {
    Name = "ecr-webapp-${local.env_suffix}"
  })
}

#---------------------------------------------
# 7. CloudWatch Log Group for ECS (create before task)
#---------------------------------------------
resource "aws_cloudwatch_log_group" "ecs_log_group" {
  name              = "/ecs/webapp-${local.env_suffix}"
  retention_in_days = 7
  tags              = local.common_tags
}

#---------------------------------------------
# 2. IAM Role for ECS Task Execution
#---------------------------------------------
resource "aws_iam_role" "ecs_task_execution_role" {
  name               = "ecsTaskExecutionRole-${local.env_suffix}"
  assume_role_policy = jsonencode(local.execution_trust)
  tags               = local.common_tags
}

resource "aws_iam_role_policy_attachment" "ecs_task_execution_role_policy" {
  role       = aws_iam_role.ecs_task_execution_role.name
  policy_arn = aws_iam_policy.execution.arn
}

resource "aws_iam_policy" "ecs_task_secrets_policy" {
  count = local.has_secret_arn ? 1 : 0

  name   = "ecsTaskSecretsPolicy-${local.env_suffix}"
  policy = jsonencode(local.secret_access)
}

resource "aws_iam_role_policy_attachment" "ecs_task_secrets_attach" {
  count = local.has_secret_arn ? 1 : 0

  role       = aws_iam_role.ecs_task_execution_role.name
  policy_arn = aws_iam_policy.ecs_task_secrets_policy[0].arn
}

#---------------------------------------------
# 3. ECS Cluster
#---------------------------------------------
resource "aws_ecs_cluster" "app_cluster" {
  name = "ecs-cluster-${local.env_suffix}"

  setting {
    name  = "containerInsights"
    value = "enabled"
  }

  tags = local.common_tags
}

#---------------------------------------------
# 4. ALB + Target Group + Listener
#---------------------------------------------
resource "aws_lb" "app_alb" {
  name               = "alb-${local.env_suffix}"
  depends_on         = [terraform_data.security, aws_route.public, aws_route_table_association.public]
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb_sg.id]
  subnets            = local.effective_public_subnets

  enable_deletion_protection = local.protected_env

  tags = merge(local.common_tags, {
    Name = "alb-${local.env_suffix}"
  })
}

resource "aws_lb_target_group" "app_tg" {
  name        = "tg-${local.env_suffix}"
  port        = 80
  protocol    = "HTTP"
  vpc_id      = local.effective_vpc_id
  target_type = "ip"

  health_check {
    path                = "/"
    healthy_threshold   = 3
    unhealthy_threshold = 2
    timeout             = 5
    interval            = 30
    matcher             = "200-399"
  }

  tags = local.common_tags
}

resource "aws_lb_listener" "app_listener" {
  # Activate the permanent redirect only after the HTTPS listener (which itself
  # waits for certificate validation) and the 443 ingress rule. On rollback the
  # same edge switches port 80 back to forward before HTTPS is removed.
  depends_on        = [aws_lb_listener.https, aws_vpc_security_group_ingress_rule.https]
  load_balancer_arn = aws_lb.app_alb.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = local.https ? "redirect" : "forward"
    target_group_arn = local.https ? null : aws_lb_target_group.app_tg.arn
    dynamic "redirect" {
      for_each = local.https ? [1] : []
      content {
        protocol    = "HTTPS"
        port        = "443"
        host        = "#{host}"
        path        = "/#{path}"
        query       = "#{query}"
        status_code = "HTTP_301"
      }
    }
  }
}

#---------------------------------------------
# 5. ECS Task Definition
#---------------------------------------------
resource "aws_ecs_task_definition" "app_task" {
  family                   = "webapp-task-${local.env_suffix}"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = var.app_cpu
  memory                   = var.app_memory
  execution_role_arn       = aws_iam_role.ecs_task_execution_role.arn

  runtime_platform {
    cpu_architecture        = var.cpu_architecture
    operating_system_family = "LINUX"
  }

  # Never register an unchecked image.
  depends_on = [
    null_resource.verified_frontend,
    aws_cloudwatch_log_group.ecs_log_group
  ]

  container_definitions = jsonencode([
    {
      name      = "webapp"
      image     = local.verified_image
      essential = true

      portMappings = [
        {
          containerPort = 80
          protocol      = "tcp"
        }
      ]

      environment = [
        {
          name  = "ENV"
          value = local.env_suffix
        }
      ]

      secrets = local.has_secret_arn ? [
        {
          name      = "APP_SECRET"
          valueFrom = var.app_secret_arn
        }
      ] : []

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.ecs_log_group.name
          awslogs-region        = var.region
          awslogs-stream-prefix = "ecs"
        }
      }
    }
  ])
}

#---------------------------------------------
# 6. ECS Service (Fargate)
#---------------------------------------------
resource "aws_ecs_service" "app_service" {
  name             = "webapp-service-${local.env_suffix}"
  cluster          = aws_ecs_cluster.app_cluster.id
  task_definition  = aws_ecs_task_definition.app_task.arn
  desired_count    = var.desired_count
  launch_type      = "FARGATE"
  platform_version = "LATEST"

  network_configuration {
    subnets          = local.effective_private_subnets
    security_groups  = [aws_security_group.app_task_sg.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.app_tg.arn
    container_name   = "webapp"
    container_port   = 80
  }

  deployment_minimum_healthy_percent = 50
  deployment_maximum_percent         = 200

  depends_on = [
    aws_lb_listener.app_listener,
    aws_lb_listener.https,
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
    aws_iam_role_policy_attachment.ecs_task_execution_role_policy,
    aws_iam_role_policy_attachment.ecs_task_secrets_attach,
    null_resource.verified_frontend
  ]

  tags = local.common_tags
}
