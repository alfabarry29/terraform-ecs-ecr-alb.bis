# Read only. Support a public NAT in either selected, IGW-routed public subnet.
data "aws_vpc" "existing" {
  count = local.existing ? 1 : 0
  id    = var.vpc_id
  lifecycle {
    postcondition {
      condition     = self.owner_id == data.aws_caller_identity.current.account_id && !self.default && self.enable_dns_support && self.enable_dns_hostnames
      error_message = "Existing mode needs an account-owned non-default VPC with DNS support and hostnames enabled."
    }
  }
}

data "aws_subnet" "selected" {
  for_each = local.existing ? toset(local.external_ids) : toset([])
  id       = each.key
  lifecycle {
    postcondition {
      condition     = !self.ipv6_native && self.vpc_id == var.vpc_id && self.state == "available" && contains(data.aws_availability_zones.regional.zone_ids, self.availability_zone_id)
      error_message = "Every subnet must support IPv4 and be available in a regional AZ of the specified VPC."
    }
    postcondition {
      condition = contains(var.public_subnets, each.key) ? (
        tonumber(split("/", self.cidr_block)[1]) <= 27 && self.available_ip_address_count >= 8
      ) : (!self.map_public_ip_on_launch && self.available_ip_address_count >= local.private_ips)
      error_message = "ALB needs /27 or larger with eight free IPs. Disable private auto-public addressing and reserve space for rolling tasks."
    }
  }
}

data "aws_internet_gateway" "existing" {
  count = local.existing ? 1 : 0
  filter {
    name   = "attachment.vpc-id"
    values = [var.vpc_id]
  }
}

# An implicit main-table association has no association.subnet-id entry.
data "aws_route_tables" "explicit" {
  for_each = data.aws_subnet.selected
  vpc_id   = var.vpc_id
  filter {
    name   = "association.subnet-id"
    values = [each.key]
  }
}

data "aws_route_tables" "blackhole" {
  count  = local.existing ? 1 : 0
  vpc_id = var.vpc_id
  filter {
    name   = "route.state"
    values = ["blackhole"]
  }
}

# Provider 5.100.0 omits VGW propagation, gateway endpoint routes and
# certain service ENIs from routes. Query EC2 table IDs independently.
# These are separate filters because matching any category must block.
locals {
  unsupported_routes = {
    propagated  = ["route.origin", "EnableVgwRoutePropagation"]
    prefix_list = ["route.destination-prefix-list-id", "pl-*"]
    endpoint    = ["route.gateway-id", "vpce-*"]
    transit     = ["route.transit-gateway-id", "tgw-*"]
    peering     = ["route.vpc-peering-connection-id", "pcx-*"]
  }
}

data "aws_route_tables" "unsupported" {
  for_each = local.existing ? local.unsupported_routes : {}
  vpc_id   = var.vpc_id
  filter {
    name   = each.value[0]
    values = [each.value[1]]
  }
}

# A separate ingress table on the IGW could redirect inbound traffic.
data "aws_route_tables" "edge" {
  count  = local.existing ? 1 : 0
  vpc_id = var.vpc_id
  filter {
    name   = "association.gateway-id"
    values = [data.aws_internet_gateway.existing[0].id]
  }
  lifecycle {
    postcondition {
      condition     = length(self.ids) == 0
      error_message = "An IGW edge route table requires an unsupported ingress architecture."
    }
  }
}

data "aws_route_table" "effective" {
  for_each       = data.aws_route_tables.explicit
  vpc_id         = var.vpc_id
  route_table_id = length(each.value.ids) == 0 ? data.aws_vpc.existing[0].main_route_table_id : one(each.value.ids)

  lifecycle {
    postcondition {
      condition     = alltrue([for table in data.aws_route_tables.unsupported : !contains(table.ids, self.id)])
      error_message = "The effective route table contains unsupported propagation, prefix-list, gateway endpoint, transit or peering routes."
    }
    postcondition {
      condition = !contains(data.aws_route_tables.blackhole[0].ids, self.id) && alltrue([
        for r in self.routes : (r.gateway_id == "local" && r.cidr_block != "0.0.0.0/0") || (r.cidr_block == "0.0.0.0/0" && (
          contains(var.public_subnets, each.key) ? r.gateway_id == data.aws_internet_gateway.existing[0].id : can(regex("^nat-", r.nat_gateway_id))
        ))
      ]) && length([for r in self.routes : r if r.cidr_block == "0.0.0.0/0"]) == 1
      error_message = "Only local routes plus an active IPv4 default to the attached IGW (public) or public NAT (private) are supported."
    }
  }
}

data "aws_nat_gateway" "existing" {
  for_each = local.existing ? toset(var.private_subnets) : toset([])
  id       = one([for r in data.aws_route_table.effective[each.key].routes : r.nat_gateway_id if r.cidr_block == "0.0.0.0/0"])
  state    = "available"
  vpc_id   = var.vpc_id
  lifecycle {
    postcondition {
      condition     = self.vpc_id == var.vpc_id && self.state == "available" && self.connectivity_type == "public" && contains(var.public_subnets, self.subnet_id)
      error_message = "Private default routes must use an available public NAT in a selected public subnet."
    }
  }
}

locals {
  public_zones  = local.existing ? toset([for id in var.public_subnets : data.aws_subnet.selected[id].availability_zone_id]) : toset(var.managed_zone_ids)
  private_zones = local.existing ? toset([for id in var.private_subnets : data.aws_subnet.selected[id].availability_zone_id]) : toset(var.managed_zone_ids)
}
