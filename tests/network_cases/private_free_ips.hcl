run "private_free_ips" {
  command = plan
  override_data {
    override_during = plan
    target          = module.networking.data.aws_subnet.selected["subnet-33333333"]
    values          = { vpc_id = "vpc-12345678", state = "available", cidr_block = "10.0.3.0/24", available_ip_address_count = 1, ipv6_native = false, map_public_ip_on_launch = false, availability_zone_id = "use1-az1" }
  }

}
