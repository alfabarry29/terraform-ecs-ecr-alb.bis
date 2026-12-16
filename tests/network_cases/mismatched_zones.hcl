run "mismatched_zones" {
  command = plan
  override_data {
    override_during = plan
    target          = module.networking.data.aws_subnet.selected["subnet-44444444"]
    values          = { vpc_id = "vpc-12345678", state = "available", cidr_block = "10.0.4.0/24", available_ip_address_count = 100, ipv6_native = false, map_public_ip_on_launch = false, availability_zone_id = "use1-az3" }
  }

}
