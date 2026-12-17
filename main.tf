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
module "edge" {
  source                = "./modules/edge"
  name_suffix           = local.env_suffix
  alb_security_group_id = module.networking.alb_security_group_id
  public_subnet_ids     = module.networking.public_subnets
  vpc_id                = module.networking.vpc_id
  deletion_protection   = local.protected_env
  https_enabled         = local.https
  certificate_arn       = local.managed_cert ? aws_acm_certificate_validation.app[0].certificate_arn : local.cert.arn
  tls_policy            = var.tls_policy
  tags                  = local.common_tags
  security_guard_id     = terraform_data.security.id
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
    target_group_arn = module.edge.target_group_arn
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
    module.edge.listeners_ready,
    null_resource.verified_frontend
  ]

  tags = local.common_tags
}
