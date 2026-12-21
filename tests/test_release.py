"""Run with python3 -m unittest discover -s tests. No Docker daemon or network."""
import concurrent.futures
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
REPO = "123456789012.dkr.ecr.us-east-1.amazonaws.com/webapp-test"
DIGEST = "sha256:" + "a" * 64
AMD = ["--platform", "linux/amd64"]

# The subprocess receives only this directory on PATH. Never fall back to a
# real CLI, even if a test double is missing or a new command is introduced.
COMMAND = r'''
import json, os, pathlib, sys, time
p = pathlib.Path
root = p(os.environ["FIXTURE"])
cmd, args = p(sys.argv[0]).name, sys.argv[1:]
fault = os.environ["FAULT"]
repository = os.environ["REPO"]
account, name = repository.split(".")[0], repository.split("/")[1]
digest = "sha256:" + "a"*64
def emit(obj):
    print(json.dumps(obj))
    sys.exit(0)
def log(event):
    with (root / "events").open("a") as out:
        print(event, file=out)
if cmd == "git":
    if args[0] == "rev-parse":
        print("1"*40)
    sys.exit(0)
if cmd == "aws":
    log(args[1])
    if args[:2] == ["sts", "get-caller-identity"]:
        emit({"Account": "000000000000" if fault == "account" else account})
    assert args[0] == "ecr" and args[args.index("--region")+1] == "us-east-1"
    if args[1] == "describe-repositories":
        emit({"repositories":[{"repositoryUri": repository, "registryId": account,
            "imageTagMutability": "MUTABLE" if fault == "mutable" else "IMMUTABLE",
            "encryptionConfiguration":json.loads(os.environ.get("MOCK_ENCRYPTION", '{"encryptionType":"AES256"}')),
            "imageScanningConfiguration":{"scanOnPush":fault != "scan"}}]})
    if args[1] == "get-login-password":
        if fault == "auth":
            sys.exit("simulated-token")
        print("simulated-token")
        sys.exit(0)
    if args[1] == "describe-images":
        tag = args[args.index("--image-ids")+1].split("=")[1]
        missing = "An error occurred (ImageNotFoundException) when calling the DescribeImages operation: The image does not exist"
        def error(message, status=254):
            print("\n" + message, file=sys.stderr)
            sys.exit(status)
        first =  root / "first-lookup"
        if not first.exists():
            first.touch()
            if fault == "null":
                emit(None)
            if fault == "mixed":
                error("An error occurred (AccessDeniedException) when calling the DescribeImages operation: diagnostic (ImageNotFoundException)")
            if fault == "empty":
                emit({})
            if fault == "empty_details":
                emit({"imageDetails":[]})
            if fault == "malformed":
                print("{simulated-token")
                sys.exit(0)
            if fault == "wrong_type":
                emit([])
            if fault == "duplicate_key":
                print('{"imageDetails": [], "imageDetails": []}')
                sys.exit(0)
            if fault in ("denied", "RepositoryNotFoundException", "ExpiredTokenException",
                         "UnrecognizedClientException", "ThrottlingException"):
                code = "AccessDeniedException" if fault == "denied" else fault
                error(f"An error occurred ({code}) when calling the DescribeImages operation: simulated-token")
            if fault == "credentials":
                error("Unable to locate credentials", 253)
            if fault in ("timeout", "dns"):
                error("Read timeout" if fault == "timeout" else "DNS resolution failed", 255)
            if fault == "wrong_exit":
                error(missing, 1)
            if fault == "wrong_operation":
                error(missing.replace("DescribeImages", "BatchGetImage"))
            if fault == "extra_code":
                error(missing+" (AccessDeniedException)")
            if fault == "extra_stderr":
                error("Unexpected diagnostic\n" + missing)
            if fault == "extra_stdout":
                print("null")
                error(missing)
            if fault == "bare_code":
                error("(ImageNotFoundException)")
            if fault == "success_warning":
                print(missing, file=sys.stderr)
        item = {"registryId":account, "repositoryName":name, "imageTags":[tag], "imageDigest":digest}
        if fault == "missing_registry":
            del item["registryId"]
        elif fault == "missing_repo":
            del item["repositoryName"]
        elif fault == "invalid_detail":
            emit({"imageDetails":[None]})
        elif fault == "extra_field":
            emit({"imageDetails":[item], "error":"denied"})
        elif fault == "duplicate_tags":
            item["imageTags"] = [tag, tag]
        elif fault == "missing_digest":
            del item["imageDigest"]
        elif fault == "bad_digest":
            item["imageDigest"] = "sha256:abc"
        elif fault == "multiple":
            emit({"imageDetails":[item, item]})
        elif fault == "wrong_repo":
            item["repositoryName"] = "other"
        elif fault == "wrong_registry":
            item["registryId"] = "000000000000"
        elif fault == "wrong_tag":
            item["imageTags"] = ["other"]
        elif fault == "string_tags":
            item["imageTags"] = tag
        elif fault == "missing_tags":
            del item["imageTags"]
        elif fault == "invalid_tag_type":
            item["imageTags"] = [tag, None]
        elif fault == "continuation":
            emit({"imageDetails":[item], "nextToken":"more"})
        elif fault != "success_warning" and not (root/tag).exists():
            error("aws: [ERROR]: " + missing if fault == "prefixed" else missing)
        emit({"imageDetails":[item]})
if cmd == "docker":
    log("docker")
    if "login" in args:
        log("login")
    if "tag" in args:
        log("tag")
    if "push" in args or "--push" in args:
        log("push-request")
    if args[:2] == ["context", "inspect"]:
        print("unix:///mock")
        sys.exit(0)
    if "--config" in args:
        cfg = p(args[args.index("--config")+1])/"config.json"
        assert repository.split("/")[0] in json.loads(cfg.read_text())["auths"]
    if "imagetools" in args:
        assert repository+"@"+digest in args
        log("verify")
        if fault == "post_verify":
            sys.exit("simulated-token")
        emit({"os":"linux", "architecture":"arm64" if fault=="architecture" else "amd64",
            "config":{"Labels":{"org.opencontainers.image.source-sha256":
                "0"*64 if fault=="conflict" else os.environ["SOURCE"],
                "org.opencontainers.image.base.digest":os.environ["BASE_PIN"]}}})
    if "build" in args:
        log("build")
        if fault=="build":
            sys.exit(2)
        assert args[args.index("--platform")+1]=="linux/amd64"
        assert "SOURCE_DATE_EPOCH=0" in args and "--push" in args and "--load" not in args
        assert "org.opencontainers.image.source-sha256="+os.environ["SOURCE"] in args
        url,tag=args[args.index("--tag")+1].split(":")
        assert url==repository
        if fault=="race":
            deadline=time.monotonic()+8
            while (root/"events").read_text().splitlines().count("build")<2:
                assert time.monotonic()<deadline
                time.sleep(.02)
        if fault=="push":
            sys.exit(3)
        # Model ECR's atomic create-only tag guard.
        try:
            (root/tag).touch(exist_ok=False)
        except FileExistsError:
            sys.exit("ImageTagAlreadyExistsException")
        log("published")
        p(args[args.index("--metadata-file")+1]).write_text(json.dumps({
            "containerimage.digest": "sha256:"+"b"*64 if fault=="mismatch" else digest}))
        sys.exit(0)
sys.exit("unexpected mock command")
'''


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        for folder in ("frontend", "scripts"):
            shutil.copytree(ROOT / folder, self.root / folder, symlinks=True)
        for name in ("git", "docker", "aws"):
            command = self.root / name
            command.write_text("#!" + sys.executable + "\n" + COMMAND)
            command.chmod(0o700)
        for name in ("bash", "dirname", "python3"):
            (self.root / name).symlink_to(shutil.which(name))
        self.env = dict(PATH=str(self.root), FIXTURE=str(self.root), REPO=REPO)
        self.info = self.identity()
        self.tag = self.info["tag"]
        self.env.update(SOURCE=self.info["source_sha256"], BASE_PIN=self.info["base_digest"])
        self.publish = ["publish", *AMD, "--repository", REPO, "--authorize", REPO+":"+self.tag]
        self.verify = ["verify", *AMD, "--repository", REPO, "--tag", self.tag, "--digest", DIGEST]

    def call(self, args, fault="", ok=True, script="deploy.sh"):
        proc = subprocess.run(["bash", "scripts/"+script, *args], cwd=self.root,
                              env=dict(self.env, FAULT=fault), capture_output=True,
                              text=True, timeout=20)
        self.assertNotIn("simulated-token", proc.stdout + proc.stderr)
        if proc.returncode:
            self.assertFalse(proc.stdout.strip(), "Failure emitted a release manifest")
        if ok is not None:
            self.assertEqual(proc.returncode == 0, ok, proc.stderr)
        return json.loads(proc.stdout) if proc.returncode == 0 else None

    def events(self):
        path = self.root / "events"
        return path.read_text().splitlines() if path.exists() else []

    def identity(self):
        return self.call(["identity", *AMD])

    def trace(self, case, start=0):
        events = self.events()[start:]
        print("MOCK", case, events, file=sys.stderr)
        return events

    def rejected_lookup(self, fault):
        for name in ("first-lookup", self.tag):
            path = self.root/name
            if path.exists():
                path.unlink()
        start = len(self.events())
        result = self.call(self.publish, fault, ok=None)
        events = self.trace(fault, start)
        self.assertIsNone(result, "Unexpected publication success")
        self.assertEqual(events, ["get-caller-identity", "describe-repositories", "describe-images"])
        self.assertEqual(list(self.root.glob("frontend-*")), [])

    def test_null_response(self):
        self.rejected_lookup("null")

    def test_access_denied_with_missing_marker(self):
        self.rejected_lookup("mixed")

    def test_rejected_responses(self):
        for fault in ("empty", "empty_details", "malformed", "wrong_type",
                      "duplicate_key", "denied", "RepositoryNotFoundException",
                      "ExpiredTokenException", "UnrecognizedClientException",
                      "ThrottlingException", "credentials", "timeout", "dns", "wrong_exit",
                      "wrong_operation", "extra_stderr", "extra_stdout", "bare_code", "extra_code",
                      "success_warning", "missing_registry", "missing_repo", "invalid_detail",
                      "extra_field", "duplicate_tags", "missing_digest", "bad_digest", "multiple",
                      "wrong_repo", "wrong_registry", "wrong_tag", "string_tags",
                      "missing_tags", "invalid_tag_type", "continuation"):
            with self.subTest(fault=fault):
                self.rejected_lookup(fault)

    def test_authorization_and_reuse(self):
        self.call(self.publish[:-2], ok=False)
        self.assertEqual(self.trace("unauthorized"), [])
        self.call(self.verify, ok=False)
        self.assertEqual(self.trace("missing-verify"),
                         ["get-caller-identity", "describe-repositories", "describe-images"])
        for case, fault, ok, builds in [("approved-miss", "", True, 1),
                                       ("matching-tag", "", True, 0),
                                       ("conflicting-tag", "conflict", False, 0)]:
            start = len(self.events())
            result = self.call(self.publish, fault, ok)
            events = self.trace(case, start)
            for event in ("build", "push-request", "published"):
                self.assertEqual(events.count(event), builds)
            self.assertFalse({"login","tag"}.intersection(events))
            if ok:
                self.assertEqual(result["validation_status"], "registry-verified")
                self.assertIn("verify", events)

    def test_prefixed_service_error(self):
        result = self.call(self.publish, "prefixed")
        self.assertEqual(result["registry_digest"], DIGEST)
        self.assertEqual(self.trace("prefixed").count("published"), 1)

    def test_post_push_failure(self):
        self.call(self.publish, "post_verify", False)
        events = self.trace("failed-post-push")
        self.assertEqual(events.count("published"), 1)
        self.assertEqual(events[-1], "verify")
        self.assertTrue((self.root/self.tag).is_file())

    def test_source_inputs(self):
        self.assertEqual(self.identity(), self.info)
        for name in ["frontend/index.html", "frontend/assets/css/style.css",
                     "frontend/assets/js/custom.js", "frontend/Dockerfile",
                     "scripts/deploy.sh", "scripts/build-and-push.sh", "scripts/release.py"]:
            with self.subTest(path=name):
                path = self.root / name
                original = path.read_bytes()
                path.write_bytes(original + b"\n")
                self.assertNotEqual(self.identity()["tag"], self.tag)
                path.write_bytes(original)
        policy = self.root / "scripts/build-inputs.json"
        original = policy.read_text()
        policy.write_text(original.replace('"0"', '"1"'))
        self.assertNotEqual(self.identity()["tag"], self.tag)
        policy.write_text(original)
        dockerfile = self.root / "frontend/Dockerfile"
        dockerfile.write_text(dockerfile.read_text().replace(self.info["base_digest"], DIGEST))
        self.assertNotEqual(self.identity()["tag"], self.tag)

    def test_add_rename_delete_ignore(self):
        path = self.root / "frontend/assets/new.png"
        path.write_bytes(b"static")
        added = self.identity()["tag"]
        self.assertNotEqual(added, self.tag)
        path = path.rename(path.with_name("other.png"))
        self.assertNotEqual(added, self.identity()["tag"])
        path.unlink()
        self.assertEqual(self.identity()["tag"], self.tag)
        for name in ["README.md", ".env", "terraform.tfstate", "assets/credentials.json",
                     "assets/tmp.js", "assets/config.tmp.css", "assets/README.txt"]:
            (self.root / "frontend" / name).write_text("excluded")
        self.assertEqual(self.identity()["tag"], self.tag)
        (self.root / "frontend/.dockerignore").write_text("ignored/\n")
        self.assertNotEqual(self.identity()["tag"], self.tag)

    def test_architecture(self):
        arm = self.call(["identity", "--platform", "linux/arm64"])
        self.assertNotEqual(arm["source_sha256"], self.info["source_sha256"])
        self.assertEqual(arm["cpu_architecture"], "ARM64")
        self.call(["local", "--platform", "linux/386"], ok=False)
        self.assertFalse(self.events())

    def test_invalid_or_unapproved(self):
        for script in ["deploy.sh", "build-and-push.sh"]:
            self.call([], ok=False, script=script)
        for args in [self.publish[:-2], self.publish[:-1]+["wrong"], ["publish", *AMD],
                     ["publish", *AMD, "--authorize", REPO+":"+self.tag],
                     self.verify[:-1]+["sha256:123"], self.verify[:-3]+["latest", "--digest", DIGEST],
                     self.publish+["--tag", "bad;echo unexpected"],
                     self.publish+["--previous", "invalid"], self.verify[:-2]]:
            with self.subTest(args=args):
                self.call(args, ok=False)
        self.assertEqual(self.trace("invalid-or-unapproved"), [])

    def test_publish_reuse_and_rollback(self):
        release = self.call(self.publish)
        self.assertEqual(release["image"], REPO+"@"+DIGEST)
        self.assertEqual(self.call(self.publish)["registry_digest"], DIGEST)
        (self.root/"frontend/index.html").write_text("new generation")
        self.call(self.publish, ok=False)
        self.assertEqual(self.call(self.verify)["image"], release["image"])
        self.assertEqual(self.events().count("published"), 1)
        self.assertEqual(self.events().count("build"), 1)

    def test_missing_and_conflicting(self):
        self.call(self.verify, ok=False)
        (self.root / self.tag).touch()
        for fault in ("conflict", "architecture"):
            self.call(self.publish, fault, False)
        self.call(self.verify[:-1]+["sha256:"+"c"*64], ok=False)
        self.assertNotIn("build", self.events())

    def test_registry_failures(self):
        for fault in ("account", "mutable", "scan", "denied", "auth"):
            start = len(self.events())
            self.call(self.publish, fault, False)
            events = self.trace("preflight-" + fault, start)
            self.assertFalse({"login","build","push-request","tag","published"}.intersection(events))
            self.assertFalse((self.root / self.tag).exists())
        self.assertNotIn("build", self.events())
        for fault in ("build", "push"):
            start = len(self.events())
            self.call(self.publish, fault, False)
            self.assertNotIn("published", self.trace("simulated-" + fault, start))
        self.assertEqual(self.events().count("build"), 2)
        self.assertFalse((self.root/self.tag).exists())
        start = len(self.events())
        self.call(self.publish, "mismatch", False)
        self.assertNotIn("verify", self.trace("digest-mismatch", start))
        self.assertEqual(self.events().count("published"), 1)

    def test_exact_ecr_key(self):
        key = "arn:aws:kms:us-east-1:123456789012:key/22222222-2222-2222-2222-222222222222"
        flag = ["--expected-ecr-kms-key-arn", key]
        self.env["MOCK_ENCRYPTION"] = json.dumps(dict(encryptionType="KMS", kmsKey=key))
        for args in (self.publish, self.verify):
            self.assertEqual(self.call(args + flag)["image"], REPO+"@"+DIGEST)
        self.assertEqual(self.events().count("published"), 1)

    def test_ecr_encryption_mismatch(self):
        key = "arn:aws:kms:us-east-1:123456789012:key/22222222-2222-2222-2222-222222222222"
        for mode, actual, expected in [
            ("KMS", key, None), ("AES256", None, key), ("KMS", None, key),
            ("KMS", key[:-1]+"3", key), ("AES256", key, None), ("UNKNOWN", key, key),
        ]:
            with self.subTest(mode=mode, actual=actual, expected=expected):
                self.env["MOCK_ENCRYPTION"] = json.dumps(dict(encryptionType=mode, kmsKey=actual))
                flag = [] if expected is None else ["--expected-ecr-kms-key-arn", expected]
                for args in (self.publish, self.verify):
                    start = len(self.events())
                    self.call(args + flag, ok=False)
                    self.assertEqual(self.events()[start:], ["get-caller-identity", "describe-repositories"])

    def test_ecr_key_scope(self):
        key = "arn:aws:kms:us-east-1:123456789012:key/22222222-2222-2222-2222-222222222222"
        for value in ("", key[:-1], key.replace("us-east-1", "us-west-2"),
                      key.replace("123456789012", "000000000000"), key.split("key/")[0]+"alias/aws/ecr"):
            self.call(self.publish + ["--expected-ecr-kms-key-arn", value], ok=False)
        dev = REPO.replace("webapp-test", "webapp-dev")
        self.env["REPO"] = dev
        self.env["MOCK_ENCRYPTION"] = json.dumps(dict(encryptionType="KMS", kmsKey=key))
        for args in (self.publish, self.verify):
            self.call([s.replace(REPO, dev) for s in args] + ["--expected-ecr-kms-key-arn", key], ok=False)
        self.assertEqual(self.events(), [])

    def test_concurrent_publish(self):
        with concurrent.futures.ThreadPoolExecutor(2) as pool:
            jobs = [pool.submit(self.call, self.publish, "race", None) for _ in range(2)]
            self.assertEqual(sum(bool(job.result()) for job in jobs), 1)
        self.trace("concurrent-create")
        self.assertEqual(self.events().count("build"), 2)
        self.assertEqual(self.events().count("published"), 1)
        self.assertEqual(self.call(self.verify)["registry_digest"], DIGEST)


if __name__ == "__main__":
    unittest.main()
