resource "aws_lb" "app_alb" {
  name                       = "alb-${var.name_suffix}"
  internal                   = false
  drop_invalid_header_fields = false
  load_balancer_type         = "application"
  security_groups            = [var.alb_security_group_id]
  subnets                    = var.public_subnet_ids
  enable_deletion_protection = var.deletion_protection
  tags                       = merge(var.tags, { Name = "alb-${var.name_suffix}" })

  lifecycle {
    precondition {
      condition     = length(trimspace(var.security_guard_id)) > 0
      error_message = "The root security checks must complete before ALB creation."
    }
  }
}

resource "aws_lb_target_group" "app_tg" {
  name        = "tg-${var.name_suffix}"
  port        = 80
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "ip"
  health_check {
    path                = "/"
    healthy_threshold   = 3
    unhealthy_threshold = 2
    timeout             = 5
    interval            = 30
    matcher             = "200-399"
  }
  tags = var.tags
}

resource "aws_lb_listener" "https" {
  count             = var.https_enabled ? 1 : 0
  load_balancer_arn = aws_lb.app_alb.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = var.tls_policy
  certificate_arn   = var.certificate_arn
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app_tg.arn
  }
}

resource "aws_lb_listener" "app_listener" {
  depends_on        = [aws_lb_listener.https]
  load_balancer_arn = aws_lb.app_alb.arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type             = var.https_enabled ? "redirect" : "forward"
    target_group_arn = var.https_enabled ? null : aws_lb_target_group.app_tg.arn
    dynamic "redirect" {
      for_each = var.https_enabled ? [1] : []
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
