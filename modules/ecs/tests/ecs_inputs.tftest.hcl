mock_provider "aws" {}

variables {
  environment              = "dev"
  region                   = "us-east-1"
  cpu                      = 256
  memory                   = 512
  cpu_architecture         = "X86_64"
  desired_count            = 1
  image                    = "123456789012.dkr.ecr.us-east-1.amazonaws.com/webapp@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  app_secret_arn           = ""
  secret_enabled           = false
  execution_role_arn       = "arn:aws:iam::123456789012:role/execution"
  log_group_name           = "/ecs/webapp-dev"
  private_subnet_ids       = ["subnet-33333333", "subnet-44444444"]
  task_security_group_id   = "sg-22222222"
  target_group_arn         = "arn:aws:elasticloadbalancing:us-east-1:123456789012:targetgroup/app/1234567890123456"
  permissions_ready        = true
  listeners_ready          = true
  frontend_verification_id = "mock-confirmed"
  tags                     = {}
}

run "valid_256" {
  command = plan
  variables {
    cpu              = 256
    memory           = 2048
    desired_count    = 0
    cpu_architecture = "X86_64"
  }
  assert {
    condition     = tonumber(aws_ecs_task_definition.app_task.cpu) == var.cpu && tonumber(aws_ecs_task_definition.app_task.memory) == var.memory && aws_ecs_service.app_service.desired_count == 0
    error_message = "Task sizing or service count changed."
  }
}

run "valid_512" {
  command = plan
  variables {
    cpu              = 512
    memory           = 4096
    desired_count    = 0
    cpu_architecture = "ARM64"
  }
  assert {
    condition     = tonumber(aws_ecs_task_definition.app_task.cpu) == var.cpu && tonumber(aws_ecs_task_definition.app_task.memory) == var.memory && aws_ecs_service.app_service.desired_count == 0
    error_message = "Task sizing or service count changed."
  }
}

run "valid_1024" {
  command = plan
  variables {
    cpu              = 1024
    memory           = 8192
    desired_count    = 0
    cpu_architecture = "X86_64"
  }
  assert {
    condition     = tonumber(aws_ecs_task_definition.app_task.cpu) == var.cpu && tonumber(aws_ecs_task_definition.app_task.memory) == var.memory && aws_ecs_service.app_service.desired_count == 0
    error_message = "Task sizing or service count changed."
  }
}

run "valid_2048" {
  command = plan
  variables {
    cpu              = 2048
    memory           = 16384
    desired_count    = 0
    cpu_architecture = "X86_64"
  }
  assert {
    condition     = tonumber(aws_ecs_task_definition.app_task.cpu) == var.cpu && tonumber(aws_ecs_task_definition.app_task.memory) == var.memory && aws_ecs_service.app_service.desired_count == 0
    error_message = "Task sizing or service count changed."
  }
}

run "valid_4096" {
  command = plan
  variables {
    cpu              = 4096
    memory           = 30720
    desired_count    = 0
    cpu_architecture = "X86_64"
  }
  assert {
    condition     = tonumber(aws_ecs_task_definition.app_task.cpu) == var.cpu && tonumber(aws_ecs_task_definition.app_task.memory) == var.memory && aws_ecs_service.app_service.desired_count == 0
    error_message = "Task sizing or service count changed."
  }
}

run "valid_8192" {
  command = plan
  variables {
    cpu              = 8192
    memory           = 61440
    desired_count    = 0
    cpu_architecture = "X86_64"
  }
  assert {
    condition     = tonumber(aws_ecs_task_definition.app_task.cpu) == var.cpu && tonumber(aws_ecs_task_definition.app_task.memory) == var.memory && aws_ecs_service.app_service.desired_count == 0
    error_message = "Task sizing or service count changed."
  }
}

run "valid_16384" {
  command = plan
  variables {
    cpu              = 16384
    memory           = 122880
    desired_count    = 0
    cpu_architecture = "X86_64"
  }
  assert {
    condition     = tonumber(aws_ecs_task_definition.app_task.cpu) == var.cpu && tonumber(aws_ecs_task_definition.app_task.memory) == var.memory && aws_ecs_service.app_service.desired_count == 0
    error_message = "Task sizing or service count changed."
  }
}

run "valid_32768" {
  command = plan
  variables {
    cpu              = 32768
    memory           = 249856
    desired_count    = 0
    cpu_architecture = "X86_64"
  }
  assert {
    condition     = tonumber(aws_ecs_task_definition.app_task.cpu) == var.cpu && tonumber(aws_ecs_task_definition.app_task.memory) == var.memory && aws_ecs_service.app_service.desired_count == 0
    error_message = "Task sizing or service count changed."
  }
}

run "invalid_size" {
  command = plan
  variables {
    memory = 3072
  }
  expect_failures = [aws_ecs_task_definition.app_task]
}

run "invalid_cpu" {
  command = plan
  variables {
    cpu = 333
  }
  expect_failures = [aws_ecs_task_definition.app_task]
}

run "fractional_memory" {
  command = plan
  variables {
    memory = 512.5
  }
  expect_failures = [aws_ecs_task_definition.app_task]
}

run "negative_count" {
  command = plan
  variables {
    desired_count = -1
  }
  expect_failures = [var.desired_count]
}

run "fractional_count" {
  command = plan
  variables {
    desired_count = 1.5
  }
  expect_failures = [var.desired_count]
}

run "empty_token" {
  command = plan
  variables {
    frontend_verification_id = ""
  }
  expect_failures = [var.frontend_verification_id]
}

run "blank_token" {
  command = plan
  variables {
    frontend_verification_id = "  "
  }
  expect_failures = [var.frontend_verification_id]
}

run "blank_group" {
  command = plan
  variables {
    task_security_group_id = "  "
  }
  expect_failures = [var.task_security_group_id]
}

run "empty_subnets" {
  command = plan
  variables {
    private_subnet_ids = []
  }
  expect_failures = [var.private_subnet_ids]
}

run "blank_subnet" {
  command = plan
  variables {
    private_subnet_ids = ["  "]
  }
  expect_failures = [var.private_subnet_ids]
}

run "iam_unready" {
  command = plan
  variables {
    permissions_ready = false
  }
  expect_failures = [aws_ecs_service.app_service]
}

run "listeners_unready" {
  command = plan
  variables {
    listeners_ready = false
  }
  expect_failures = [aws_ecs_service.app_service]
}
