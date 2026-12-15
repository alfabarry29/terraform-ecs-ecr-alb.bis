# Existing mode requires a unique issued primary hostname match. Never adopt
# a certificate or silently select a different ARN during renewal.
data "aws_acm_certificate" "existing" {
  count       = local.cert.mode == "existing" ? 1 : 0
  domain      = local.cert.hostname
  statuses    = ["ISSUED"]
  most_recent = false
}

# With zone_id, AWS provider v5.100.0 does not filter on private_zone and
# records the zone's actual visibility from GetHostedZone. The argument keeps
# mocked plans on the public value; Terraform mocks and override_data cannot
# replace configured attributes (see phase5.2 troubleshooting).
data "aws_route53_zone" "public" {
  private_zone = false
  count        = local.zone_needed ? 1 : 0
  zone_id      = local.cert.zone_id
  lifecycle {
    postcondition {
      condition     = self.private_zone == false
      error_message = "The selected hosted zone is private. Public ACM DNS validation and the public alias require a public hosted zone."
    }
    postcondition {
      condition = alltrue([for n in local.validation_names :
        n == trimsuffix(self.name, ".") || endswith(n, ".${trimsuffix(self.name, ".")}")
      ])
      error_message = "Every name must belong to the selected public hosted zone."
    }
  }
}

resource "aws_acm_certificate" "app" {
  count                     = local.managed_cert ? 1 : 0
  depends_on                = [terraform_data.security, data.aws_route53_zone.public]
  domain_name               = local.cert.hostname
  subject_alternative_names = local.cert.sans
  validation_method         = "DNS"
  tags                      = local.common_tags
  lifecycle {
    create_before_destroy = true
  }
}

# ACM shares one validation CNAME between a wildcard and its base domain.
# Key instances by input names so the graph is known before ACM responds, and
# compare the complete ACM answer before any record is written: exactly the
# requested domains, once each, CNAME only, one answer per base domain, inside
# the zone, and no record name owned by two instances.
locals {
  acm_options = local.managed_cert ? aws_acm_certificate.app[0].domain_validation_options : []
  acm_zone    = local.zone_needed ? trimsuffix(lower(data.aws_route53_zone.public[0].name), ".") : ""
  acm_answers = {
    for base in local.validation_names : base => distinct([
      # Records keep ACM's exact strings (unchanged addresses and values);
      # comparisons use the normalized forms.
      for o in local.acm_options : {
        name      = trimsuffix(lower(o.resource_record_name), ".")
        value     = trimsuffix(lower(o.resource_record_value), ".")
        raw_name  = o.resource_record_name
        raw_value = o.resource_record_value
      } if trimprefix(o.domain_name, "*.") == base
    ])
  }
  acm_consistent = try(
    length(local.acm_options) == length(local.names) &&
    toset([for o in local.acm_options : o.domain_name]) == local.names &&
    alltrue([for o in local.acm_options : o.resource_record_type == "CNAME"]) &&
    alltrue([for base, a in local.acm_answers :
      length(a) == 1 &&
      startswith(a[0].name, "_") && endswith(a[0].name, ".${base}") &&
      (a[0].name == local.acm_zone || endswith(a[0].name, ".${local.acm_zone}")) &&
      startswith(a[0].value, "_") && endswith(a[0].value, ".acm-validations.aws")
    ]) &&
    length(distinct([for a in values(local.acm_answers) : a[0].name])) == length(local.validation_names),
    false
  )
}

resource "aws_route53_record" "validation" {
  for_each        = local.managed_cert ? local.validation_names : toset([])
  zone_id         = data.aws_route53_zone.public[0].zone_id
  name            = try(local.acm_answers[each.key][0].raw_name, null)
  type            = "CNAME"
  ttl             = 60
  records         = [try(local.acm_answers[each.key][0].raw_value, null)]
  allow_overwrite = false
  lifecycle {
    precondition {
      condition     = local.acm_consistent
      error_message = "ACM validation records are inconsistent: expected exactly the requested domains once each, CNAME records inside the zone and one unique record per base domain."
    }
  }
}

resource "aws_acm_certificate_validation" "app" {
  count                   = local.managed_cert ? 1 : 0
  certificate_arn         = aws_acm_certificate.app[0].arn
  validation_record_fqdns = [for r in aws_route53_record.validation : r.fqdn]
}

resource "aws_lb_listener" "https" {
  depends_on        = [data.aws_acm_certificate.existing]
  count             = local.https ? 1 : 0
  load_balancer_arn = aws_lb.app_alb.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = var.tls_policy
  certificate_arn   = local.managed_cert ? aws_acm_certificate_validation.app[0].certificate_arn : local.cert.arn
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app_tg.arn
  }
}

resource "aws_route53_record" "app" {
  count           = local.cert.alias ? 1 : 0
  depends_on      = [aws_ecs_service.app_service]
  zone_id         = data.aws_route53_zone.public[0].zone_id
  name            = local.cert.hostname
  type            = "A"
  allow_overwrite = false
  alias {
    name                   = aws_lb.app_alb.dns_name
    zone_id                = aws_lb.app_alb.zone_id
    evaluate_target_health = true
  }
}
