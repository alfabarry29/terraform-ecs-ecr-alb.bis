"""Exercise review schema and regional diagnostics using isolated plan-only mocks."""
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile

from security_policy import ROOT, sandbox


def sha(data):
    return hashlib.sha256(data).hexdigest()


def pin(record, path):
    network = json.dumps(record["network"], sort_keys=True, separators=(",", ":"))
    record["topology_sha256"] = sha(network.encode())
    path.write_text(json.dumps(record))
    return sha(path.read_bytes())


def cases():
    yield "fixture", {}
    yield "operational_shape", {"purpose": "operational", "reviewer": "review-12", "evidence_id": "audit-01"}
    for name in ("absent_sidecar", "wrong_sidecar", "empty_sidecar", "fixture_digest"):
        yield name, {"purpose": "operational", "reviewer": "review-12", "evidence_id": "audit-01"}
    yield "marked_synthetic", {"purpose": "operational"}
    yield "fixture_operational", {}
    for name, value in dict(boolean=True, number=123, empty="", spaces="  ", array=["a"],
                            object={"user": "a"}, padded=" a1 ", null=None).items():
        yield name, {"reviewer": value}
    for key in json.loads((ROOT / "tests/mock-network.json").read_text()):
        yield "missing_" + key, {}
    for key, value in dict(schema_version=2, evidence_id=42, evidence_sha256="a"*64,
                           profile="unsupported", extra=True, topology_sha256="x",
                           reviewed_at="bad", expires_at="never").items():
        yield "bad_" + key, {key: value}
    yield "string_version", {"schema_version": "1"}
    yield "expired", {"expires_at": "2026-12-14T12:00:00Z"}
    yield "future", {"reviewed_at": "2026-12-14T12:00:01Z"}
    yield "reversed", {"expires_at": "2026-12-14T10:59:59Z"}
    yield "invalid_json", {}
    for key in ("environment", "account", "region", "vpc", "public_subnets", "private_subnets",
                "igw", "tables", "private_nat", "zones"):
        yield "changed_" + key, {}


def generate(base):
    folder = base / "checks"
    folder.mkdir()
    header = (ROOT / "tests/existing.tftest.hcl").read_text().split('\nrun "')[0]
    assert all(f'mock_provider "{p}"' in header for p in ("aws", "null"))
    for name, updates in cases():
        path = base.parent / (name + ".json")
        record = json.loads((ROOT / "tests/mock-network.json").read_text())
        if name.startswith("changed_"):
            key = name[8:]
            network = record["network"]
            if key == "private_nat":
                network[key]["subnet-33333333"]["id"] = "nat-22222222"
            elif isinstance(network[key], dict):
                network[key]["subnet-11111111"] = "other"
            elif isinstance(network[key], list):
                network[key][0] = "subnet-99999999"
            else:
                network[key] = dict(account="111111111111", environment="prod", region="us-west-2").get(key, "other")
        pin(record, path)
        record.update(updates)
        if name.startswith("missing_"):
            del record[name[8:]]
        if record.get("purpose") == "operational":
            evidence = {"empty_sidecar": b"", "fixture_digest": b"fixture"}.get(name, b"isolated mock only")
            record["evidence_sha256"] = sha(evidence)
            if name != "absent_sidecar":
                Path(str(path) + ".evidence").write_bytes(b"wrong" if name == "wrong_sidecar" else evidence)
        path.write_text("{" if name == "invalid_json" else json.dumps(record))
        text = header
        if name == "fixture_operational" or record.get("purpose") == "operational":
            text = text.replace('purpose = "fixture"', 'purpose = "operational"')
        text += f'''
run "{name}" {{
  command = plan
  variables {{
    existing_network_review = {{ path = "{path}", sha256 = "{sha(path.read_bytes())}" }}
  }}
}}
'''
        (folder / f"{name}.tftest.hcl").write_text(text)
        yield name, "" if name in ("fixture", "operational_shape") else "independently reviewed"
    header = (ROOT / "tests/network.tftest.hcl").read_text().split('\nrun "')[0]
    assert all(f'mock_provider "{p}"' in header for p in ("aws", "null"))
    for name, region, secret, mode, reason in [
        ("remote_nat", "us-east-1", "us-west-2", "single_nat", ""),
        ("fictional_nat_region", "us-east-1", "us-west-999", "single_nat", "supported commercial"),
        ("fictional_deployment", "us-west-999", "", "endpoints", "deployment region"),
        ("invalid_partition", "us-east-1", "cn-north-1", "single_nat", "full commercial"),
        ("malformed_region", "us-east-1", "west", "single_nat", "full commercial"),
        ("remote_private", "us-east-1", "us-west-2", "endpoints", "same-region"),
        ("local_private", "us-east-1", "us-east-1", "endpoints", ""),
        ("optional", "us-east-1", "", "endpoints", ""),
    ]:
        arn = f"arn:aws:secretsmanager:{secret}:123456789012:secret:app-abc123" if secret else ""
        (folder / f"{name}.tftest.hcl").write_text(header + f'''
run "{name}" {{
 command = plan
 variables {{
   region = "{region}"
   outbound_mode = "{mode}"
   app_secret_arn = "{arn}"
 }}
}}
''')
        yield name, reason


def main():
    with tempfile.TemporaryDirectory() as temp:
        base, env = sandbox(Path(temp))
        expected = dict(generate(base))
        result = subprocess.run(["terraform", "test", "-no-color", "-test-directory=checks",
                                 *["-filter=checks/" + n + ".tftest.hcl" for n in expected]],
                                env=env, cwd=base, stdout=subprocess.PIPE, text=True, timeout=300,
                                stderr=subprocess.STDOUT)
        errors = []
        for name, reason in expected.items():
            marker = f"checks/{name}.tftest.hcl... "
            log = result.stdout.partition(marker + "in progress")[2].partition(marker + "tearing down")[0]
            outcome = "fail" if reason else "pass"
            if (f'run "{name}"... {outcome}' not in log or reason not in " ".join(log.split())
                    or log.count("Error:") != int(bool(reason))):
                errors.append(name)
            print("FAIL" if name in errors else "PASS", name, reason or "accepted")
        if errors or result.returncode != 1:
            raise RuntimeError(f"Unexpected Terraform results {errors}")


if __name__ == "__main__":
    main()
