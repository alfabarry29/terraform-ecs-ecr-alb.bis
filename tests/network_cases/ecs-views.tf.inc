output "task_contract" {
  description = "Non-secret task configuration used by root-level regression tests."
  value = {
    network_mode       = aws_ecs_task_definition.app_task.network_mode
    cpu_architecture   = aws_ecs_task_definition.app_task.runtime_platform[0].cpu_architecture
    execution_role_arn = aws_ecs_task_definition.app_task.execution_role_arn
    task_role_arn      = aws_ecs_task_definition.app_task.task_role_arn
    image              = nonsensitive(try(jsondecode(aws_ecs_task_definition.app_task.container_definitions)[0].image, null))
    environment        = nonsensitive(try(jsondecode(aws_ecs_task_definition.app_task.container_definitions)[0].environment, []))
    secret_count       = nonsensitive(length(try(jsondecode(aws_ecs_task_definition.app_task.container_definitions)[0].secrets, [])))
    secret_reference_matches = nonsensitive(try(
      var.secret_enabled &&
      trimspace(var.app_secret_arn) != "" &&
      length(jsondecode(aws_ecs_task_definition.app_task.container_definitions)[0].secrets) == 1 &&
      jsondecode(aws_ecs_task_definition.app_task.container_definitions)[0].secrets[0].name == "APP_SECRET" &&
      jsondecode(aws_ecs_task_definition.app_task.container_definitions)[0].secrets[0].valueFrom == var.app_secret_arn,
      false
    ))
  }
}

output "service_contract" {
  description = "Service network and load balancer configuration."
  value = {
    desired_count    = aws_ecs_service.app_service.desired_count
    subnets          = aws_ecs_service.app_service.network_configuration[0].subnets
    security_groups  = aws_ecs_service.app_service.network_configuration[0].security_groups
    assign_public_ip = aws_ecs_service.app_service.network_configuration[0].assign_public_ip
    load_balancers = [
      for attachment in aws_ecs_service.app_service.load_balancer : {
        target_group_arn = attachment.target_group_arn
        container_name   = attachment.container_name
        container_port   = attachment.container_port
      }
    ]
    task_definition_arn = aws_ecs_service.app_service.task_definition
  }
}
