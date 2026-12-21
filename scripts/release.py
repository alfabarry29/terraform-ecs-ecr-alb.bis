"""One release path for local Buildx, explicit ECR publication and verification."""
import argparse
import base64
import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PLATFORMS = {"linux/amd64": "X86_64", "linux/arm64": "ARM64"}
DIGEST = r"sha256:[0-9a-f]{64}"
REPOSITORY = (r"([0-9]{12})[.]dkr[.]ecr[.]([a-z]{2}(?:-[a-z]+)+-[0-9]+)"
              r"[.]amazonaws[.]com/([a-z0-9]+(?:[._/-][a-z0-9]+)*)")
INPUTS = "scripts/build-inputs.json"
SCRIPTS = [INPUTS, "scripts/release.py", "scripts/deploy.sh", "scripts/build-and-push.sh"]
SOURCE_LABEL = "org.opencontainers.image.source-sha256"
BASE_LABEL = "org.opencontainers.image.base.digest"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def now():
    return datetime.datetime.now(datetime.timezone.utc).isoformat()


def run(args):
    # Never copy a subprocess error, registry response or token to the log.
    result = subprocess.run(args, cwd=ROOT, capture_output=True, check=False)
    if result.returncode:
        raise ValueError(f"{args[0]} failed (exit {result.returncode})")
    return result.stdout.strip()


def snapshot(platform, context):
    """Stage only hashed inputs, with normalized permissions and timestamps."""
    policy = json.loads((ROOT / INPUTS).read_bytes())
    require(not (ROOT / "frontend").is_symlink(), "Symlinked context")
    names = list(SCRIPTS)
    for path in (ROOT / "frontend").rglob("*"):
        name = path.relative_to(ROOT).as_posix()
        require(not path.is_symlink(), "Symlinks are not allowed in frontend")
        if (path.is_file() and re.fullmatch(policy["include"], name)
                and not re.search(policy["exclude"], name.lower())):
            names.append(name)
    records = [platform]
    for name in sorted(names):
        path = ROOT / name
        require(not path.is_symlink(), "Symlinked build input")
        data = path.read_bytes()
        records.append(name + ":" + hashlib.sha256(data).hexdigest())
        if name.startswith("frontend/"):
            dest = context / path.relative_to(ROOT / "frontend")
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes(data)
            dest.chmod(0o644)
            os.utime(dest, (0, 0))
    for directory in [context, *context.rglob("*")]:
        if directory.is_dir():
            directory.chmod(0o755)
            os.utime(directory, (0, 0))
    require((context / "index.html").is_file(), "Missing index.html")
    first = (context / "Dockerfile").read_text().splitlines()[0]
    pin = re.fullmatch(r"FROM [^ @]+@(" + DIGEST + ")", first)
    require(pin, "Expected a digest-pinned base image")
    source = hashlib.sha256("\n".join(records).encode()).hexdigest()
    return source, pin[1], policy["arguments"]


def build(docker, context, record, arguments, image, publish):
    metadata = context.parent / "build.json"
    cmd = docker + ["buildx", "build", "--platform", record["platform"],
                    "--metadata-file", str(metadata), "--tag", image,
                    "--label", SOURCE_LABEL + "=" + record["source_sha256"],
                    "--label", BASE_LABEL + "=" + record["base_digest"]]
    for key, value in sorted(arguments.items()):
        cmd.extend(["--build-arg", key + "=" + value])
    # ECR verification accepts a single image manifest, not an attestation index.
    cmd.extend(["--provenance=false", "--push" if publish else "--load", str(context)])
    record["build_timestamp"] = now()
    if subprocess.run(cmd, cwd=ROOT, stdout=sys.stderr).returncode:
        raise ValueError("Buildx failed; inspect the immutable tag before retrying")
    if publish:
        digest = json.loads(metadata.read_bytes())["containerimage.digest"]
        require(re.fullmatch(DIGEST, digest), "Missing Buildx registry digest")
        return digest
    local = json.loads(run(docker + ["image", "inspect", image]))[0]
    require(local["Os"] + "/" + local["Architecture"] == record["platform"],
            "Local image platform mismatch")
    record["local_image_id"] = local["Id"]


# Only the CLI service-error path can produce this value. JSON null cannot.
IMAGE_MISSING = object()
# AWS CLI v2 legacy output names the operation; JSON error output omits it.
MISSING_DIAGNOSTIC = re.compile(
    rb"(?:\r?\n)?(?:aws: \[ERROR\]: )?An error occurred \(ImageNotFoundException\) "
    rb"when calling the DescribeImages operation: [!-~][ -~]*(?:\r?\n)?"
)


def unique_object(pairs):
    obj = dict(pairs)
    require(len(obj) == len(pairs), "Duplicate AWS response field")
    return obj


def invalid_constant(_):
    raise ValueError("Invalid JSON constant in AWS response")


class Registry:
    def __init__(self, url):
        match = re.fullmatch(REPOSITORY, url or "")
        require(match and len(match[3]) <= 256, "Expected a private ECR repository URL")
        self.account, self.region, self.name = match.groups()
        self.url = url

    def aws(self, *args):
        cmd = ["aws", *args, "--region", self.region, "--output", "json",
               "--no-cli-pager", "--cli-error-format", "legacy", "--color", "off"]
        result = subprocess.run(cmd, cwd=ROOT, capture_output=True, check=False)
        if result.returncode:
            if (args[:2] == ("ecr", "describe-images") and result.returncode == 254
                    and not result.stdout and MISSING_DIAGNOSTIC.fullmatch(result.stderr)
                    and result.stderr.count(b"An error occurred (") == 1
                    and result.stderr.count(b"Exception)") == 1):
                return IMAGE_MISSING
            raise ValueError(f"AWS {args[1]} failed (exit {result.returncode})")
        require(not result.stderr, "Unexpected diagnostic on successful AWS request")
        try:
            response = json.loads(result.stdout, object_pairs_hook=unique_object,
                                  parse_constant=invalid_constant)
        except (ValueError, RecursionError):
            raise ValueError("Invalid AWS JSON response") from None
        require(isinstance(response, dict), "Expected an AWS response object")
        return response

    def check_repository(self, expected_key=None):
        if expected_key is not None:
            prefix = f"arn:aws:kms:{self.region}:{self.account}:key/"
            require(self.name != "webapp-dev" and expected_key.startswith(prefix)
                    and re.fullmatch(r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}|mrk-[0-9a-f]{32}",
                                     expected_key[len(prefix):]),
                    "Expected a workload KMS key ARN for a non-dev repository")
        caller = self.aws("sts", "get-caller-identity")
        require(caller["Account"] == self.account, "Unexpected AWS account")
        repos = self.aws("ecr", "describe-repositories", "--registry-id", self.account,
                         "--repository-names", self.name).get("repositories")
        require(isinstance(repos, list) and len(repos) == 1 and isinstance(repos[0], dict),
                "Expected exactly one ECR repository")
        repo = repos[0]
        encryption = repo.get("encryptionConfiguration")
        require(isinstance(encryption, dict)
                and encryption.get("encryptionType") == ("AES256" if expected_key is None else "KMS")
                and encryption.get("kmsKey") == expected_key,
                "Unexpected ECR encryption or KMS key")
        require(repo["repositoryUri"] == self.url and repo["registryId"] == self.account
                and repo["imageTagMutability"] == "IMMUTABLE"
                and repo["imageScanningConfiguration"]["scanOnPush"] is True,
                "Unexpected ECR identity, immutability or scan configuration")

    def lookup(self, tag):
        response = self.aws("ecr", "describe-images", "--registry-id", self.account,
                            "--repository-name", self.name, "--image-ids",
                            "imageTag=" + tag, "--no-paginate")
        if response is IMAGE_MISSING:
            return IMAGE_MISSING
        details = response.get("imageDetails")
        require(response.keys() <= {"imageDetails", "nextToken"}
                and response.get("nextToken") is None
                and isinstance(details, list) and len(details) == 1
                and isinstance(details[0], dict), "Expected exactly one ECR image")
        item = details[0]
        tags = item.get("imageTags")
        digest = item.get("imageDigest")
        require(item.get("registryId") == self.account
                and item.get("repositoryName") == self.name
                and isinstance(tags, list) and tag in tags
                and all(isinstance(t, str) and t for t in tags)
                and len(tags) == len(set(tags))
                and isinstance(digest, str) and re.fullmatch(DIGEST, digest),
                "Inconsistent ECR image response")
        return digest

    def client(self, directory):
        # Isolate the short-lived ECR credential from the user's Docker config.
        host = run(["docker", "context", "inspect", "--format",
                    "{{.Endpoints.docker.Host}}"]).decode()
        require(host.startswith("unix://"), "Expected a local Unix Docker context")
        token = run(["aws", "ecr", "get-login-password", "--region", self.region])
        require(token, "ECR authentication failed")
        auth = base64.b64encode(b"AWS:" + token).decode()
        config = directory / "docker"
        config.mkdir(mode=0o700)
        with (config / "config.json").open("x") as out:
            json.dump({"auths": {self.url.split("/")[0]: {"auth": auth}}}, out)
        return ["docker", "--config", str(config), "--host", host]

    def verify(self, docker, record, digest):
        ref = self.url + "@" + digest
        info = json.loads(run(docker + ["buildx", "imagetools", "inspect", ref,
                                        "--format", "{{json .Image}}"]))
        labels = info["config"]["Labels"]
        require(info["os"] + "/" + info["architecture"] == record["platform"]
                and labels[SOURCE_LABEL] == record["source_sha256"]
                and re.fullmatch(DIGEST, labels[BASE_LABEL])
                and record["base_digest"] in (None, labels[BASE_LABEL]),
                "Conflicting release metadata or architecture")
        require(self.lookup(record["tag"]) == digest, "Registry digest changed")
        record.update(base_digest=labels[BASE_LABEL], registry_digest=digest, image=ref)


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, allow_abbrev=False,
        epilog="publish requires --repository and --authorize REPOSITORY:TAG. "
               "verify requires --repository, --tag and --digest. "
               "local only loads frontend:TAG into Docker.",
    )
    parser.add_argument("mode", choices=["identity", "local", "publish", "verify"])
    parser.add_argument("--platform", required=True, choices=PLATFORMS)
    parser.add_argument("--repository")
    parser.add_argument("--expected-ecr-kms-key-arn", help="Exact expected ECR key ARN. Omit for AES256.")
    parser.add_argument("--tag")
    parser.add_argument("--digest")
    parser.add_argument("--authorize", help="Exact repository:tag approved for publication")
    parser.add_argument("--previous", help="Previous repository@sha256 digest")
    opts = parser.parse_args()
    require(opts.expected_ecr_kms_key_arn is None or opts.mode in ("publish", "verify"),
            "ECR encryption applies only to publish and verify")
    publishing = opts.mode == "publish"
    verifying = opts.mode == "verify"
    registry = Registry(opts.repository) if publishing or verifying else None
    require(bool(registry) == (opts.repository is not None), "Unexpected repository")
    require(publishing == (opts.authorize is not None), "Publication requires explicit approval")
    require(verifying == (opts.digest is not None), "Only verify requires a digest")
    require(not verifying or re.fullmatch(DIGEST, opts.digest), "Invalid registry digest")
    if opts.previous is not None:
        require(registry and re.fullmatch(re.escape(opts.repository) + "@" + DIGEST,
                                          opts.previous), "Invalid previous release")
    prefix = "frontend-" + opts.platform.split("/")[1] + "-"
    with tempfile.TemporaryDirectory(prefix="frontend-") as work:
        folder = Path(work)
        context = folder / "context"
        if verifying:
            # Historical verification must not depend on the current checkout.
            require(re.fullmatch(prefix + "[a-f0-9]{64}", opts.tag or ""), "Invalid tag")
            source, base = opts.tag[len(prefix):], None
        else:
            source, base, arguments = snapshot(opts.platform, context)
        tag = prefix + source
        require(opts.tag in (None, tag), "Tag does not match source and platform")
        if publishing:
            require(opts.authorize == opts.repository + ":" + tag, "Approval mismatch")
        record = dict(git_commit=run(["git", "rev-parse", "HEAD"]).decode(),
                      checkout_dirty=bool(run(["git", "status", "--porcelain", "--",
                                               "frontend", *SCRIPTS])),
                      source_sha256=source, tag=tag, platform=opts.platform,
                      cpu_architecture=PLATFORMS[opts.platform], base_digest=base,
                      repository_url=opts.repository, registry_digest=None, image=None,
                      build_timestamp=None, previous_release=opts.previous,
                      validation_status="identity-only")
        if opts.mode == "local":
            build(["docker"], context, record, arguments, "frontend:" + tag, False)
            record["validation_status"] = "local-platform-checked"
        if registry:
            registry.check_repository(opts.expected_ecr_kms_key_arn)
            digest = registry.lookup(tag)
            if verifying:
                require(digest == opts.digest, "Missing image or unexpected digest")
            if digest is IMAGE_MISSING:
                require(publishing and opts.authorize == opts.repository + ":" + tag,
                        "Publication is not authorized")
            else:
                require(isinstance(digest, str) and re.fullmatch(DIGEST, digest),
                        "Unconfirmed registry lookup")
            docker = registry.client(folder)
            if digest is IMAGE_MISSING:
                expected = build(docker, context, record, arguments,
                                 opts.repository + ":" + tag, True)
                digest = registry.lookup(tag)
                require(digest == expected, "Published digest mismatch")
            registry.verify(docker, record, digest)
            record["validation_status"] = "registry-verified"
        print(json.dumps(record, sort_keys=True))


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, IndexError, TypeError) as exc:
        sys.exit("Release failed: " + (str(exc) if type(exc) is ValueError else
                                      "invalid input or command response"))
