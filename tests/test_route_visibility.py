"""Model the pinned EC2 route projection separately from Terraform mocks.

See terraform-provider-aws v5.100.0, internal/service/ec2/
vpc_route_table_data_source.go, lines 252-273. These examples demonstrate
why EC2 table-ID queries and an independent route review are both necessary.
"""
from fnmatch import fnmatchcase
from pathlib import Path
import re
import unittest


def visible(route):
    gateway = route.get("gateway-id", "")
    return not (gateway == "local"
                or route.get("origin") == "EnableVgwRoutePropagation"
                or ("destination-prefix-list-id" in route and gateway.startswith("vpce-"))
                or route.get("cross-account-service-eni", False))


class RouteVisibility(unittest.TestCase):
    def test_hidden_routes(self):
        source = (Path(__file__).resolve().parents[1] / "modules/networking/network_existing.tf").read_text()
        filters = re.findall(r'\["route\.([a-z-]+)", "([^"]+)"\]', source)
        default = {"destination-cidr-block": "0.0.0.0/0", "nat-gateway-id": "nat-11111111"}
        routes = [
            ({"gateway-id": "local", "destination-cidr-block": "10.0.0.0/16"}, set()),
            ({"origin": "EnableVgwRoutePropagation", "destination-cidr-block": "0.0.0.0/1",
              "gateway-id": "vgw-12345678"}, {"origin"}),
            ({"destination-prefix-list-id": "pl-12345678", "gateway-id": "vpce-12345678"},
             {"destination-prefix-list-id", "gateway-id"}),
            # No EC2 route.network-interface-id filter in DescribeRouteTables.
            ({"cross-account-service-eni": True, "destination-cidr-block": "10.1.0.0/16",
              "network-interface-id": "eni-12345678"}, set()),
        ]
        for route, expected in routes:
            with self.subTest(route=route):
                self.assertEqual(list(filter(visible, [default, route])), [default])
                hits = {field for field, pattern in filters
                        if fnmatchcase(route.get(field, ""), pattern)}
                self.assertEqual(hits, expected)
