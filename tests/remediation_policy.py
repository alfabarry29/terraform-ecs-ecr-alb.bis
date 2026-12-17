"""Phase 5.2 precedence (S-01) and private hosted zone (S-06) regressions.

Run: python3 tests/remediation_policy.py

S-01 uses Terraform's real variable loading in an isolated, backend-free,
mocked copy: the generated test file supplies only network fixture inputs, so
environment, certificate and secret settings come exclusively from TF_VAR_*,
-var, -var-file and automatically loaded files, exactly as in a plan.

S-06: Terraform mocks and override_data only replace computed attributes, and
private_zone is a configured argument that AWS provider v5.100.0 overwrites
from GetHostedZone. The negative case therefore runs in an isolated copy where
the configured value is the provider's post-read value for a private zone, and
Terraform's diagnostic must show the condition evaluated it (activation).
"""
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import security_policy as sp

CERT = sp.CERT
PROD_CERT = json.dumps({"mode": "existing", "hostname": "app.example.test", "arn": CERT})
MANAGED = '{ mode = "managed", hostname = "example.test", sans = ["*.example.test", "api.example.test"], zone_id = "Z123456789" }'
ORIGINAL_TFVARS = '''region      = "us-east-1"
environment = "dev"
app_cpu       = 256
app_memory    = 512
desired_count = 1
app_secret_arn = ""
certificate = { mode = "disabled" }
'''


def header():
    """Transport mocks without its variables block."""
    text = (sp.ROOT / "tests/transport.tftest.hcl").read_text().split('\nrun "')[0]
    start = text.index("\nvariables {")
    end = text.index("\n}\n", start) + 3
    return text[:start] + '''
variables {
  region                 = "us-east-1"
  network_mode           = "managed"
  outbound_mode          = "endpoints"
  managed_zone_ids       = ["use1-az1", "use1-az2"]
  authorized_publication = null
  rollback_release       = null
}
''' + text[end:]


# (id, requirement, env vars, CLI args, extra files, expected)
# expected: ("effective", environment, https, deletion_protection) or ("rejected", message)
SCENARIOS = [
    ("tf_var_prod", 1, {"TF_VAR_environment": "prod", "TF_VAR_certificate": PROD_CERT, "TF_VAR_secret_mode": "disabled"},
     [], {}, ("effective", "prod", True, True)),
    ("var_file_prod", 2, {}, ["-var-file=prod.private.tfvars"],
     {"prod.private.tfvars": 'environment = "prod"\nsecret_mode = "disabled"\n'
                             f'certificate = {{ mode = "existing", hostname = "app.example.test", arn = "{CERT}" }}\n'},
     ("effective", "prod", True, True)),
    ("cli_var_prod", 3, {}, ["-var", "environment=prod", "-var", "secret_mode=disabled", "-var", f"certificate={PROD_CERT}"],
     {}, ("effective", "prod", True, True)),
    ("explicit_dev_file", 4, {}, ["-var", "environment=dev", "-var-file=dev.tfvars"], {}, ("effective", "dev", False, False)),
    ("dev_via_tf_var", 4, {"TF_VAR_environment": "dev"}, ["-var-file=dev.tfvars"], {}, ("effective", "dev", False, False)),
    ("missing_environment", 5, {}, [], {}, ("rejected", 'required variable "environment"')),
    ("missing_environment_with_dev_file", 5, {}, ["-var-file=dev.tfvars"], {}, ("rejected", 'required variable "environment"')),
    ("tf_var_prod_with_dev_file", 6, {"TF_VAR_environment": "prod", "TF_VAR_certificate": PROD_CERT}, ["-var-file=dev.tfvars"], {},
     ("rejected", "settings file was written for a different environment")),
    ("cli_prod_with_dev_file", 6, {}, ["-var-file=dev.tfvars", "-var", "environment=prod"], {},
     ("rejected", "settings file was written for a different environment")),
    ("cli_prod_dev_profile_https", 6, {}, ["-var-file=dev.tfvars", "-var", "environment=prod", "-var", f"certificate={PROD_CERT}",
                                            "-var", "secret_mode=disabled"], {},
     ("rejected", "settings file was written for a different environment")),
    ("prod_http_only", 7, {"TF_VAR_environment": "prod", "TF_VAR_secret_mode": "disabled"}, ["-var", 'certificate={"mode":"disabled"}'],
     {}, ("rejected", "Staging and production require HTTPS")),
    ("prod_deletion_protection", 8, {"TF_VAR_environment": "prod", "TF_VAR_secret_mode": "disabled", "TF_VAR_certificate": PROD_CERT},
     [], {}, ("effective", "prod", True, True)),
    ("prod_optional_secret", 9, {"TF_VAR_environment": "prod", "TF_VAR_certificate": PROD_CERT}, [], {},
     ("rejected", "explicit protected secret policy")),
    ("staging_http_only", 10, {"TF_VAR_environment": "staging", "TF_VAR_secret_mode": "disabled"}, ["-var", 'certificate={"mode":"disabled"}'],
     {}, ("rejected", "Staging and production require HTTPS")),
    ("staging_https", 10, {"TF_VAR_environment": "staging", "TF_VAR_secret_mode": "disabled", "TF_VAR_certificate": PROD_CERT},
     [], {}, ("effective", "staging", True, True)),
    ("original_tracked_tfvars", 11, {"TF_VAR_environment": "prod", "TF_VAR_certificate": PROD_CERT, "TF_VAR_secret_mode": "disabled"},
     [], {"terraform.tfvars": ORIGINAL_TFVARS}, ("rejected", "Automatically loaded variable files are not allowed")),
    ("auto_tfvars", 11, {"TF_VAR_environment": "prod", "TF_VAR_certificate": PROD_CERT, "TF_VAR_secret_mode": "disabled"},
     [], {"dev.auto.tfvars": 'environment = "dev"\ncertificate = { mode = "disabled" }\n'},
     ("rejected", "Automatically loaded variable files are not allowed")),
    ("auto_tfvars_json", 11, {"TF_VAR_environment": "prod", "TF_VAR_certificate": PROD_CERT, "TF_VAR_secret_mode": "disabled"},
     [], {"zz.auto.tfvars.json": '{"environment": "dev"}\n'}, ("rejected", "Automatically loaded variable files are not allowed")),
    ("terraform_tfvars_json", 11, {"TF_VAR_environment": "prod", "TF_VAR_certificate": PROD_CERT, "TF_VAR_secret_mode": "disabled"},
     [], {"terraform.tfvars.json": '{"desired_count": 1}\n'}, ("rejected", "Automatically loaded variable files are not allowed")),
    ("comment_only_tfvars", 11, {"TF_VAR_environment": "prod", "TF_VAR_certificate": PROD_CERT, "TF_VAR_secret_mode": "disabled"},
     [], {}, ("effective", "prod", True, True)),
    ("unsupported_production", 12, {"TF_VAR_environment": "production", "TF_VAR_certificate": PROD_CERT,
                                     "TF_VAR_secret_mode": "disabled"}, [], {}, ("rejected", "Use dev, test, staging or prod")),
    ("unsupported_case", 12, {"TF_VAR_environment": "Prod", "TF_VAR_certificate": PROD_CERT, "TF_VAR_secret_mode": "disabled"},
     [], {}, ("rejected", "Use dev, test, staging or prod")),
    ("unsupported_profile", 12, {"TF_VAR_environment": "dev"}, ["-var-file=dev.tfvars", "-var", "input_profile=development"], {},
     ("rejected", "input_profile must be null")),
    ("cli_beats_tf_var", 6, {"TF_VAR_environment": "prod"}, ["-var", "environment=dev", "-var-file=dev.tfvars"], {},
     ("effective", "dev", False, False)),
]


def run_case(base, env, scenario):
    name, _, extra_env, args, files, _ = scenario
    for path, text in files.items():
        (base / path).write_text(text)
    try:
        result = subprocess.run(["terraform", "test", "-json", "-verbose", "-test-directory=tests/precedence", *args],
                                   cwd=base, env=dict(env, **extra_env), capture_output=True, text=True, timeout=300)
    finally:
        for path in files:
            if path == "terraform.tfvars":
                shutil.copy2(sp.ROOT / "terraform.tfvars", base / path)
            else:
                (base / path).unlink()
    events = [json.loads(line) for line in result.stdout.splitlines() if line.startswith("{")]
    errors = [" ".join((e["diagnostic"].get("summary", "") + " " + e["diagnostic"].get("detail", "")).split())
              for e in events if e.get("diagnostic", {}).get("severity") == "error"]
    plans = [e["test_plan"] for e in events if e.get("type") == "test_plan"]
    if errors or not plans:
        return ("rejected", errors)
    changes = {c["address"]: c["change"]["after"] for c in plans[0]["resource_changes"] if c["mode"] == "managed"}
    lb = changes["module.edge.aws_lb.app_alb"]
    action = changes["module.edge.aws_lb_listener.app_listener"]["default_action"][0]["type"]
    https = "module.edge.aws_lb_listener.https[0]" in changes
    if https != (action == "redirect"):
        raise RuntimeError("inconsistent listener projection " + name)
    return ("effective", lb["tags"]["Environment"], https, lb["enable_deletion_protection"])


def private_zone(root, base, env):
    """S-06: provider-faithful negative, positive control, and the 5.1 inactive fixture."""
    zone_test = header().replace("variables {", "variables {\n  environment = \"test\"\n  certificate = " + MANAGED, 1)
    zone_test += '\nrun "zone" {\n  command = plan\n}\n'
    results = []
    for name, patch, mock_private, want in [
        ("public_zone_control", None, "false", "pass"),
        ("private_zone_result", ("private_zone = false", "private_zone = true"), "true", "selected hosted zone is private"),
        ("private_zone_mock_only_5_1", None, "true", "pass"),  # inactive by Terraform design; never a detection
        ("wrong_zone_name", ("zone_id      = local.cert.zone_id", "zone_id      = local.cert.zone_id\n  name         = \"other.test\""),
         "false", "Every name must belong to the selected public hosted zone"),
    ]:
        folder = root / ("zone_" + name)
        shutil.copytree(base, folder)
        (folder / "tests/zone").mkdir()
        (folder / "tests/zone/zone.tftest.hcl").write_text(zone_test.replace("private_zone = false", f"private_zone = {mock_private}"))
        if patch:
            tls = (folder / "tls.tf").read_text()
            if tls.count(patch[0]) != 1:
                raise RuntimeError("inactive zone mutation " + name)
            (folder / "tls.tf").write_text(tls.replace(*patch))
        if name == "wrong_zone_name":
            # A name mismatch comes from the zone's actual name, not a filter.
            (folder / "tests/zone/zone.tftest.hcl").write_text(
                (folder / "tests/zone/zone.tftest.hcl").read_text().replace('name = "example.test."', 'name = "other.test."'))
            (folder / "tls.tf").write_text(tls)
        result = subprocess.run(["terraform", "test", "-no-color", "-test-directory=tests/zone"], cwd=folder, env=env,
                                   stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=300)
        flat = " ".join(result.stdout.split())
        if want == "pass":
            ok = result.returncode == 0 and 'run "zone"... pass' in result.stdout
            got = "pass" if ok else "fail"
        else:
            activated = "self.private_zone is true" in flat if name == "private_zone_result" else True
            ok = result.returncode != 0 and want in flat and activated and (
                name != "wrong_zone_name" or "selected hosted zone is private" not in flat)
            got = ("rejected+activated" if activated else "rejected-without-activation") if want in flat else "other"
        note = " (inactive: mocks keep the configured value; not counted)" if name.endswith("5_1") else ""
        results.append((name, want, got, ok))
        print("ZONE", name, "ok" if ok else "UNEXPECTED", got + note)
    return [r for r in results if not r[3]]


def main():
    failures = []
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        base, env = sp.sandbox(root)
        for name in ("terraform.tfvars", "dev.tfvars"):
            shutil.copy2(sp.ROOT / name, base / name)
        (base / "tests/precedence").mkdir()
        (base / "tests/precedence/effective.tftest.hcl").write_text(header() + '\nrun "effective" {\n  command = plan\n}\n')
        for scenario in SCENARIOS:
            name, req, *_, expected = scenario
            got = run_case(base, env, scenario)
            if expected[0] == "rejected":
                ok = got[0] == "rejected" and any(expected[1] in e for e in got[1])
                hit = next((e for e in got[1] if expected[1] in e), None) if got[0] == "rejected" else None
                shown = ("rejected: " + (hit or "; ".join(got[1]))) if got[0] == "rejected" else f"effective {got[1:]}"
                shown = shown[:150]
            else:
                ok = got == expected
                shown = f"effective env={got[1]} https={got[2]} deletion_protection={got[3]}" if got[0] == "effective" else "rejected: " + "; ".join(got[1])[:150]
            print("PRECEDENCE", f"R{req:02d}", name, "ok" if ok else "UNEXPECTED", shown)
            if not ok:
                failures.append(name)
        failures += [r[0] for r in private_zone(root, base, env)]
    print("SUMMARY failures:", failures or "none")
    if failures:
        sys.exit(1)


if __name__ == "__main__":
    main()
