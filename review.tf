# A record binds a separately authenticated review to this topology.
# Neither digest authenticates a reviewer or proves the underlying evidence.
module "review_context" {
  source = "./modules/review_context"
}

locals {
  review = var.existing_network_review
  report = local.existing ? try(jsondecode(file(local.review.path)), null) : null

  observed_network = local.existing ? {
    account         = data.aws_caller_identity.current.account_id
    region          = var.region
    environment     = var.environment
    vpc             = var.vpc_id
    igw             = data.aws_internet_gateway.existing[0].id
    public_subnets  = sort(var.public_subnets)
    private_subnets = sort(var.private_subnets)
    tables          = { for id, rt in data.aws_route_table.effective : id => rt.id }
    zones           = { for id, subnet in data.aws_subnet.selected : id => subnet.availability_zone_id }
    private_nat     = { for id, nat in data.aws_nat_gateway.existing : id => { id = nat.id, subnet = nat.subnet_id } }
  } : null

  review_strings = toset([
    "purpose", "profile", "reviewer", "evidence_id", "evidence_sha256",
    "topology_sha256", "reviewed_at", "expires_at"
  ])
  # jsonencode preserves JSON types. trimspace and regex alone coerce booleans.
  review_schema = try(
    toset(keys(local.report)) == setunion(local.review_strings, toset(["schema_version", "network"])) &&
    local.report.schema_version == 1 &&
    alltrue([for key in local.review_strings :
      startswith(jsonencode(local.report[key]), "\"") &&
      trimspace(local.report[key]) == local.report[key] && length(local.report[key]) > 0
    ]) &&
    local.report.profile == "direct-igw-public-nat-v1" &&
    local.report.purpose == module.review_context.purpose &&
    can(regex("^[a-zA-Z0-9][a-zA-Z0-9._@+/-]{1,127}$", local.report.reviewer)) &&
    can(regex("^[a-zA-Z0-9][a-zA-Z0-9._/-]{1,127}$", local.report.evidence_id)) &&
    can(regex("^[0-9a-f]{64}$", local.report.evidence_sha256)) &&
    trimspace(var.environment) == var.environment && length(var.environment) > 0 &&
    local.report.evidence_sha256 == (module.review_context.purpose == "fixture" ?
    sha256("fixture") : filesha256("${local.review.path}.evidence")) &&
    (module.review_context.purpose == "fixture" || (
      !can(regex("(?i)(synthetic|fixture|mock|test-only)", "${local.report.reviewer}/${local.report.evidence_id}")) &&
      !contains([sha256("fixture"), sha256("")], local.report.evidence_sha256) &&
      !startswith(abspath(local.review.path), "${abspath(path.root)}/")
  )), false)

  # UTC seconds, zero future tolerance. Interval is [reviewed_at, expires_at).
  # Plan time never feeds a resource argument or replacement trigger.
  review_current = try(
    alltrue([for t in [local.report.reviewed_at, local.report.expires_at] :
      can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$", t))
    ]) &&
    timecmp(local.report.reviewed_at, module.review_context.now) <= 0 &&
    timecmp(local.report.expires_at, local.report.reviewed_at) > 0 &&
    timecmp(module.review_context.now, local.report.expires_at) < 0,
  false)

  review_matches = try(
    local.review_schema && local.review_current &&
    filesha256(local.review.path) == local.review.sha256 &&
    local.report.topology_sha256 == sha256(jsonencode(local.observed_network)) &&
    jsonencode(local.report.network) == jsonencode(local.observed_network) &&
  length(data.aws_route_tables.edge[0].ids) == 0, false)
}
