# Fresh groups prevent previously inline allow-all egress from persisting
# when switching to standalone rules. Attach replacements before retirement.
resource "aws_security_group" "alb_sg" {
  name_prefix = "webapp-alb-"
  description = "Public HTTP listener and task health checks"
  vpc_id      = local.effective_vpc_id
  tags        = local.common_tags

  lifecycle {
    create_before_destroy = true
    precondition {
      condition     = contains(local.secrets_regions, var.region)
      error_message = "The deployment region must be in the reviewed commercial regional catalog."
    }
    precondition {
      condition     = !local.has_secret_arn || try(contains(local.secrets_regions, split(":", var.app_secret_arn)[3]), false)
      error_message = "The secret ARN must reference a supported commercial Secrets Manager region."
    }
    precondition {
      condition     = !local.endpoints || !local.has_secret_arn || try(split(":", var.app_secret_arn)[3] == var.region, false)
      error_message = "Endpoint mode requires a same-region secret or a local replica ARN."
    }
    precondition {
      condition     = !local.existing || local.review_matches
      error_message = "Supply an independently reviewed, checksum-pinned network report matching the current account, region, VPC, subnets, route tables and gateways."
    }
    precondition {
      condition = local.managed ? (
        var.existing_network_review == null && var.outbound_mode != "existing" && var.vpc_id == "" && length(local.external_ids) == 0 && length(var.managed_zone_ids) == 2
      ) : (local.existing && var.outbound_mode == "existing" && length(var.managed_zone_ids) == 0)
      error_message = "Managed requires two AZ IDs, no external IDs and an explicit managed outbound option. Existing requires existing outbound, one VPC and four distinct subnet IDs."
    }
    precondition {
      condition = length(local.zones) == 0 && !local.existing ? true : (
        length(local.public_zones) == 2 && local.public_zones == local.private_zones &&
        length(setsubtract(local.public_zones, data.aws_availability_zones.regional.zone_ids)) == 0
      )
      error_message = "ALB and tasks require the same two distinct available regional AZ IDs."
    }
    precondition {
      condition     = var.cpu_architecture != "ARM64" || !contains(local.private_zones, "use1-az3")
      error_message = "ARM64 Fargate cannot run in use1-az3. Select another AZ ID."
    }
  }
}

resource "aws_security_group" "app_task_sg" {
  name_prefix = "webapp-task-"
  description = "Private Fargate tasks"
  vpc_id      = local.effective_vpc_id
  tags        = local.common_tags
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_security_group" "endpoint" {
  count       = local.endpoints ? 1 : 0
  name_prefix = "webapp-privatelink-"
  description = "HTTPS from application tasks"
  vpc_id      = local.effective_vpc_id
  tags        = local.common_tags
}

resource "aws_vpc_security_group_ingress_rule" "http" {
  description       = "Public HTTP to the ALB for redirect or training"
  security_group_id = aws_security_group.alb_sg.id
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_egress_rule" "backend" {
  description                  = "HTTP from the ALB to application tasks"
  security_group_id            = aws_security_group.alb_sg.id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.app_task_sg.id
}

resource "aws_vpc_security_group_ingress_rule" "allow_alb_to_tasks" {
  security_group_id            = aws_security_group.app_task_sg.id
  referenced_security_group_id = aws_security_group.alb_sg.id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  description                  = "HTTP and health checks from the ALB only"
}

resource "aws_vpc_security_group_ingress_rule" "endpoint" {
  description                  = "HTTPS from application tasks to interface endpoints"
  count                        = local.endpoints ? 1 : 0
  security_group_id            = aws_security_group.endpoint[0].id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
  referenced_security_group_id = aws_security_group.app_task_sg.id
}

resource "aws_vpc_security_group_egress_rule" "https" {
  description                  = "Task HTTPS to interface endpoints or configured external destinations"
  security_group_id            = aws_security_group.app_task_sg.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
  referenced_security_group_id = local.endpoints ? aws_security_group.endpoint[0].id : null
  cidr_ipv4                    = local.endpoints ? null : "0.0.0.0/0"
}

resource "aws_vpc_security_group_egress_rule" "s3" {
  description       = "Task HTTPS to S3 via the gateway endpoint"
  count             = local.endpoints ? 1 : 0
  security_group_id = aws_security_group.app_task_sg.id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  prefix_list_id    = aws_vpc_endpoint.s3[0].prefix_list_id
}

resource "aws_vpc_security_group_ingress_rule" "https" {
  description       = "Public HTTPS to the ALB"
  count             = local.https ? 1 : 0
  security_group_id = aws_security_group.alb_sg.id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}
