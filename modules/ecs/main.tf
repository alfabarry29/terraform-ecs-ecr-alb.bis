resource "aws_ecs_cluster" "app_cluster" {
  name = "ecs-cluster-${var.environment}"

  setting {
    name  = "containerInsights"
    value = "enabled"
  }

  tags = var.tags
}

resource "aws_ecs_task_definition" "app_task" {
  family                   = "webapp-task-${var.environment}"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = var.cpu
  memory                   = var.memory
  execution_role_arn       = var.execution_role_arn

  runtime_platform {
    cpu_architecture        = var.cpu_architecture
    operating_system_family = "LINUX"
  }

  container_definitions = jsonencode([
    {
      name      = "webapp"
      image     = var.image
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
          value = var.environment
        }
      ]

      secrets = var.secret_enabled ? [
        {
          name      = "APP_SECRET"
          valueFrom = var.app_secret_arn
        }
      ] : []

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = var.log_group_name
          awslogs-region        = var.region
          awslogs-stream-prefix = "ecs"
        }
      }
    }
  ])

  lifecycle {
    precondition {
      condition     = try(contains(local.fargate_memory_mib[tostring(var.cpu)], var.memory), false)
      error_message = "Unsupported Linux Fargate CPU and memory combination."
    }
    precondition {
      condition     = var.frontend_verification_id != ""
      error_message = "Never register a task definition before verifying its frontend image."
    }
  }
}

resource "aws_ecs_service" "app_service" {
  name             = "webapp-service-${var.environment}"
  cluster          = aws_ecs_cluster.app_cluster.id
  task_definition  = aws_ecs_task_definition.app_task.arn
  desired_count    = var.desired_count
  launch_type      = "FARGATE"
  platform_version = "LATEST"

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [var.task_security_group_id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = var.target_group_arn
    container_name   = "webapp"
    container_port   = 80
  }

  lifecycle {
    precondition {
      condition     = var.permissions_ready
      error_message = "Execution permissions must match the selected secret configuration."
    }
    precondition {
      condition     = var.listeners_ready
      error_message = "The load balancer listeners and task security rules must be ready before the service."
    }
  }

  deployment_minimum_healthy_percent = 50
  deployment_maximum_percent         = 200

  tags = var.tags
}
