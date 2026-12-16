locals {
  managed   = var.network_mode == "managed"
  endpoints = local.managed && var.outbound_mode == "endpoints"
  zones     = local.managed && length(var.managed_zone_ids) == 2 ? { a = 0, b = 1 } : {}
  nat_zones = { for key, i in local.zones : key => i if var.outbound_mode == "nat_per_az" || (var.outbound_mode == "single_nat" && i == 0) }
  services  = local.endpoints ? toset(concat(["ecr.api", "ecr.dkr", "logs"], nonsensitive(local.has_secret_arn) ? ["secretsmanager"] : [])) : toset([])
  # Allow a full 200% rolling deployment in either zone, plus interface ENIs.
  private_ips               = max(2, 2 * var.desired_count) + length(local.services)
  external_ids              = concat(var.public_subnets, var.private_subnets)
  existing                  = var.network_mode == "existing" && var.vpc_id != "" && length(var.public_subnets) == 2 && length(var.private_subnets) == 2 && length(distinct(local.external_ids)) == 4
  effective_vpc_id          = local.managed ? aws_vpc.app[0].id : var.vpc_id
  effective_public_subnets  = local.managed ? [for s in aws_subnet.public : s.id] : var.public_subnets
  effective_private_subnets = local.managed ? [for s in aws_subnet.private : s.id] : var.private_subnets

  # Project each pair onto the shorter prefix. Equal networks overlap.
  blocks   = concat(var.managed_cidrs.public, var.managed_cidrs.private)
  masks    = [for c in local.blocks : tonumber(split("/", c)[1])]
  vpc_mask = tonumber(split("/", var.managed_cidrs.vpc)[1])
  contained = alltrue([for i, c in local.blocks : local.masks[i] > local.vpc_mask &&
  cidrhost(format("%s/%d", split("/", c)[0], local.vpc_mask), 0) == cidrhost(var.managed_cidrs.vpc, 0)])
  disjoint = alltrue(flatten([for i, c in local.blocks : [for j, d in local.blocks :
    cidrhost(format("%s/%d", split("/", c)[0], min(local.masks[i], local.masks[j])), 0) !=
  cidrhost(format("%s/%d", split("/", d)[0], min(local.masks[i], local.masks[j])), 0) if i < j]]))
}

data "aws_availability_zones" "regional" {
  state = "available"
  filter {
    name   = "zone-type"
    values = ["availability-zone"]
  }
}

resource "aws_vpc" "app" {
  count                = local.managed ? 1 : 0
  cidr_block           = var.managed_cidrs.vpc
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = merge(local.common_tags, { Name = "webapp-${local.env_suffix}" })

  lifecycle {
    precondition {
      condition     = local.contained && local.disjoint
      error_message = "All four subnet networks must be disjoint and contained in the managed VPC."
    }
    precondition {
      condition     = alltrue([for i, m in local.masks : i < 2 ? m <= 27 : pow(2, 32 - m) - 5 >= local.private_ips])
      error_message = "ALB subnets must be /27 or larger. Reserve five AWS addresses plus rolling tasks and endpoint ENIs per private subnet."
    }
  }
}

resource "aws_internet_gateway" "app" {
  count  = local.managed ? 1 : 0
  vpc_id = local.effective_vpc_id
  tags   = local.common_tags
}

resource "aws_subnet" "public" {
  for_each                = local.zones
  vpc_id                  = local.effective_vpc_id
  availability_zone_id    = var.managed_zone_ids[each.value]
  cidr_block              = var.managed_cidrs.public[each.value]
  map_public_ip_on_launch = false
  tags                    = merge(local.common_tags, { Name = "webapp-${local.env_suffix}-public-${each.key}" })
}

resource "aws_route_table" "public" {
  for_each = local.zones
  vpc_id   = local.effective_vpc_id
  tags     = merge(local.common_tags, { Name = "webapp-${local.env_suffix}-public-${each.key}" })
}

resource "aws_route_table_association" "public" {
  for_each       = local.zones
  subnet_id      = aws_subnet.public[each.key].id
  route_table_id = aws_route_table.public[each.key].id
}

resource "aws_subnet" "private" {
  for_each                = local.zones
  vpc_id                  = local.effective_vpc_id
  availability_zone_id    = var.managed_zone_ids[each.value]
  cidr_block              = var.managed_cidrs.private[each.value]
  map_public_ip_on_launch = false
  tags                    = merge(local.common_tags, { Name = "webapp-${local.env_suffix}-private-${each.key}" })
}

resource "aws_route_table" "private" {
  for_each = local.zones
  vpc_id   = local.effective_vpc_id
  tags     = merge(local.common_tags, { Name = "webapp-${local.env_suffix}-private-${each.key}" })
}

resource "aws_route_table_association" "private" {
  for_each       = local.zones
  subnet_id      = aws_subnet.private[each.key].id
  route_table_id = aws_route_table.private[each.key].id
}

resource "aws_route" "public" {
  for_each               = local.zones
  route_table_id         = aws_route_table.public[each.key].id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.app[0].id
}

resource "aws_eip" "nat" {
  for_each = local.nat_zones
  domain   = "vpc"
  tags     = local.common_tags
}

resource "aws_nat_gateway" "app" {
  for_each          = local.nat_zones
  allocation_id     = aws_eip.nat[each.key].id
  subnet_id         = aws_subnet.public[each.key].id
  connectivity_type = "public"
  depends_on        = [aws_route.public, aws_route_table_association.public]
  tags              = local.common_tags
}

resource "aws_route" "nat" {
  for_each               = length(local.nat_zones) > 0 ? local.zones : {}
  route_table_id         = aws_route_table.private[each.key].id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.app[var.outbound_mode == "single_nat" ? "a" : each.key].id
}

resource "aws_vpc_endpoint" "interface" {
  for_each            = local.services
  vpc_id              = local.effective_vpc_id
  service_name        = "com.amazonaws.${var.region}.${each.key}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = local.effective_private_subnets
  security_group_ids  = [aws_security_group.endpoint[0].id]
  private_dns_enabled = true
  tags                = local.common_tags
}

resource "aws_vpc_endpoint" "s3" {
  count             = local.endpoints ? 1 : 0
  vpc_id            = local.effective_vpc_id
  service_name      = "com.amazonaws.${var.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [for rt in aws_route_table.private : rt.id]
  tags              = local.common_tags
}
