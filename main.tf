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
  depends_on         = [terraform_data.security]
  internal           = false
  load_balancer_type = "application"
  security_groups    = [module.networking.alb_security_group_id]
  subnets            = module.networking.public_subnets

  enable_deletion_protection = local.protected_env

  tags = merge(local.common_tags, {
    Name = "alb-${local.env_suffix}"
  })
}

resource "aws_lb_target_group" "app_tg" {
  name        = "tg-${local.env_suffix}"
  port        = 80
  protocol    = "HTTP"
  vpc_id      = module.networking.vpc_id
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
  depends_on        = [aws_lb_listener.https]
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
  execution_role_arn       = module.iam.execution_role_arn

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
    subnets          = module.networking.private_subnets
    security_groups  = [module.networking.task_security_group_id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.app_tg.arn
    container_name   = "webapp"
    container_port   = 80
  }

  # The module output waits for both attachment collections, including zero secrets.
  lifecycle {
    precondition {
      condition     = module.iam.permissions_ready
      error_message = "Execution permissions must match the selected secret configuration."
    }
  }

  deployment_minimum_healthy_percent = 50
  deployment_maximum_percent         = 200

  depends_on = [
    aws_lb_listener.app_listener,
    aws_lb_listener.https,
    null_resource.verified_frontend
  ]

  tags = local.common_tags
}
