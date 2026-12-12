#!/usr/bin/env python3
"""No SDK, device, display or network access required."""
import importlib.util
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest
import socket
import fcntl

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("parser", HERE / "parse.py")
parser = importlib.util.module_from_spec(spec)
spec.loader.exec_module(parser)
stage_spec = importlib.util.spec_from_file_location("stager", HERE / "stage.py")
stager = importlib.util.module_from_spec(stage_spec)
stage_spec.loader.exec_module(stager)


class ParserTests(unittest.TestCase):
    def test_real_sample(self):
        self.assertEqual(parser.parse((HERE / "fixtures/real-pass.txt").read_text()),
                         (True, "passed=27 failed=0 errors=0"))

    def test_edge_cases(self):
        for text in ("", "garbled", "FAILED (passed=1, failed=0, errors=0)",
                     "PASSED (passed=0, failed=0, errors=0)",
                     "PASSED (passed=1, failed=1, errors=0)",
                     "PASSED (passed=1, failed=0, errors=1)",
                     "PASSED (passed=1, failed=0, errors=0)\nFAILED (passed=1, failed=1, errors=0)"):
            with self.subTest(text=text):
                self.assertFalse(parser.parse(text)[0])
        self.assertTrue(parser.parse("noise\r\nPASSED (passed=2, failed=0, errors=0)\r\n")[0])


class StageTests(unittest.TestCase):
    def test_secret_excluded_before_copy(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "repo"
            dest = Path(tmp) / "stage"
            (root / "resources/strings").mkdir(parents=True)
            dest.mkdir()
            source = root / "resources/strings/secrets.xml"
            source.write_text("fixture-only-private-value")
            (root / "resources/strings/secrets.xml.template").write_text(
                '<strings><string id="SubscriptionKey"></string></strings>')
            subprocess.run(["git", "init", "-q", str(root)], check=True)
            subprocess.run(["git", "-C", str(root), "add", "."], check=True)
            stager.stage(root, dest)
            self.assertNotIn("fixture-only-private-value",
                             (dest / "resources/strings/secrets.xml").read_text())
            self.assertEqual(source.read_text(), "fixture-only-private-value")

    def test_rejects_symlinked_parent_directory(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "repo"
            dest = Path(tmp) / "stage"
            outside = Path(tmp) / "outside"
            (root / "docs").mkdir(parents=True)
            (root / "resources/strings").mkdir(parents=True)
            (root / "docs/private.txt").write_text("tracked source")
            (root / "resources/strings/secrets.xml.template").write_text(
                '<strings><string id="SubscriptionKey"></string></strings>')
            outside.mkdir()
            (outside / "private.txt").write_text("outside checkout")
            subprocess.run(["git", "init", "-q", str(root)], check=True)
            subprocess.run(["git", "-C", str(root), "add", "."], check=True)
            shutil.rmtree(root / "docs")
            (root / "docs").symlink_to(outside, target_is_directory=True)
            with self.assertRaisesRegex(ValueError, "refusing symlink"):
                stager.stage(root, dest)

    def test_rejects_nonempty_secret_template(self):
        with tempfile.TemporaryDirectory() as tmp:
            template = Path(tmp) / "secrets.xml.template"
            template.write_text(
                '<strings><string id="SubscriptionKey">not-empty</string></strings>')
            with self.assertRaisesRegex(ValueError, "empty SubscriptionKey"):
                stager.validate_template(template)


class PackageBetaTests(unittest.TestCase):
    """The beta packager must refuse a credential that cannot reach the API."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.home = Path(self.tmp.name)
        self.sdk = self.home / "sdk"
        (self.sdk / "bin").mkdir(parents=True)
        compiler = self.sdk / "bin/monkeyc"
        compiler.write_text(
            '#!/usr/bin/env bash\n'
            'while (($#)); do [[ $1 == -o ]] && out=$2; [[ $1 == -y ]] && key=$2; shift; done\n'
            'grep -q "SubscriptionKey" resources/strings/secrets.xml || exit 3\n'
            'grep -q "fixture-only-key" "$key" || exit 4\n'
            'cp resources/strings/secrets.xml "$out"\n')
        compiler.chmod(0o755)
        (self.home / "dev.key").write_text("fixture-only-key")

    def package(self, secret_text):
        secret = self.home / "secrets.xml"
        secret.write_text(secret_text)
        output = self.home / "out/beta.iq"
        result = subprocess.run(
            ["bash", str(HERE.parent / "package-beta.sh"), "--sdk", str(self.sdk),
             "--key", str(self.home / "dev.key"), "--secret", str(secret),
             "--output", str(output)],
            capture_output=True, text=True)
        return result, output

    def test_rejects_empty_or_unusable_secret(self):
        for text in ('<strings><string id="SubscriptionKey"></string></strings>',
                     '<strings><string id="SubscriptionKey">  </string></strings>',
                     '<strings><string id="SubscriptionKey"> padded </string></strings>',
                     '<strings><string id="Other">value</string></strings>',
                     '<strings><string id="SubscriptionKey">a</string>'
                     '<string id="SubscriptionKey">b</string></strings>',
                     'not xml'):
            with self.subTest(text=text):
                result, output = self.package(text)
                self.assertEqual(2, result.returncode)
                self.assertIn("missing or empty", result.stderr)
                self.assertFalse(output.exists())

    def test_accepts_a_key_without_logging_it(self):
        result, output = self.package(
            '<strings><string id="SubscriptionKey">fixture-only-value</string></strings>')
        self.assertEqual(0, result.returncode, result.stderr)
        self.assertTrue(output.exists())
        self.assertNotIn("fixture-only-value", result.stdout + result.stderr)


    def test_accepts_relative_sdk_and_key_paths(self):
        secret = self.home / "secrets.xml"
        secret.write_text(
            '<strings><string id="SubscriptionKey">fixture-only-value</string></strings>')
        result = subprocess.run(
            ["bash", str(HERE.parent / "package-beta.sh"), "--sdk", "sdk",
             "--key", "dev.key", "--secret", "secrets.xml", "--output", "out/relative.iq"],
            capture_output=True, text=True, cwd=self.home)
        self.assertEqual(0, result.returncode, result.stderr)
        self.assertTrue((self.home / "out/relative.iq").exists())

    def test_relative_sdk_is_resolved_when_cdpath_is_set(self):
        secret = self.home / "secrets.xml"
        secret.write_text(
            '<strings><string id="SubscriptionKey">fixture-only-value</string></strings>')
        result = subprocess.run(
            ["bash", str(HERE.parent / "package-beta.sh"), "--sdk", "sdk",
             "--key", "dev.key", "--secret", "secrets.xml", "--output", "out/cdpath.iq"],
            capture_output=True, text=True, cwd=self.home,
            env=dict(os.environ, CDPATH=str(self.home)))
        self.assertEqual(0, result.returncode, result.stderr)
        self.assertTrue((self.home / "out/cdpath.iq").exists())


class FakeRunnerTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.home = Path(self.tmp.name)
        scratch = self.home / "scratch"
        scratch.mkdir()
        self.sdk = self.home / "sdk"
        (self.sdk / "bin").mkdir(parents=True)
        devices = self.home / "Devices"
        manifest = (HERE.parent.parent / "manifest.xml").read_text()
        products = re.findall(r'<iq:product id="([^"]+)"', manifest)
        jungle = (HERE.parent.parent / "monkey.jungle").read_text()
        qualifiers = re.findall(
            r"(?m)^([a-zA-Z0-9]+)\.(?:excludeAnnotations|resourcePath)\s*=",
            jungle)
        for name in set(products + qualifiers):
            (devices / name).mkdir(parents=True)
        self.env = dict(os.environ, CONNECT_IQ_DEVICES=str(devices),
                        TMPDIR=str(scratch), DISPLAY=":fake")
        with socket.socket() as sock:
            sock.bind(("127.0.0.1", 0))
            self.port = sock.getsockname()[1]
        self.write("monkeyc", '#!/bin/sh\nif [ "$1" = -v ]; then echo "Connect IQ Compiler version: 9.3.0"; exit; fi\n'
                   'while [ "$1" != -o ]; do shift; done\nshift\n: > "$1"\n')
        self.write("monkeydo", '#!/bin/sh\nprintf "PASSED (passed=1, failed=0, errors=0)\\n"\n')
        self.write("simulator", '#!/bin/sh\nexit 1\n')

    def write(self, name, content):
        file = self.sdk / "bin" / name
        file.write_text(content)
        file.chmod(0o755)

    def run_runner(self, *args):
        return subprocess.run(["bash", str(HERE / "run.sh"), "--sdk", str(self.sdk),
                               "--simulator-port", str(self.port),
                               "--startup-timeout", "1", "--run-timeout", "1",
                               *args, "fenix5"], env=self.env, text=True,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=20)

    def test_compile_only(self):
        result = self.run_runner("--compile-only")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("tests=NOT RUN", result.stdout)
        self.assertFalse(list((self.home / "scratch").rglob("*.der")),
                         "temporary developer key was not cleaned up")

    def test_simulator_failure_and_cleanup(self):
        result = self.run_runner()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("simulator exited", result.stderr)

    def test_existing_listener_preserved_and_timeout_precedes_pass(self):
        # A fake server represents a pre-existing user simulator, not a Garmin run.
        server = subprocess.Popen(["python3", "-c",
            "import socket,time; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1);"
            f"s.bind(('127.0.0.1',{self.port})); s.listen(); time.sleep(12)"])
        self.addCleanup(lambda: (server.terminate(), server.wait()))
        import time
        for _ in range(40):
            with __import__("socket").socket() as sock:
                if sock.connect_ex(("127.0.0.1", self.port)) == 0:
                    break
            time.sleep(0.05)
        self.write("monkeydo", '#!/bin/sh\necho "PASSED (passed=1, failed=0, errors=0)"\nsleep 5\n')
        result = self.run_runner()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("monkeydo_exit=124", result.stdout)
        self.assertIsNone(server.poll(), "pre-existing listener was stopped")

    def test_missing_summary(self):
        self.write("monkeyc", '#!/bin/sh\nif [ "$1" = -v ]; then echo "Connect IQ Compiler version: 9.3.0"; else exit 1; fi\n')
        result = self.run_runner("--compile-only")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("compile=FAILED", result.stdout)

    def test_wrong_sdk_version_fails_before_staging(self):
        self.write("monkeyc", '#!/bin/sh\nif [ "$1" = -v ]; then echo "Connect IQ Compiler version: 9.4.0"; exit; fi\n')
        result = self.run_runner("--compile-only")
        self.assertEqual(result.returncode, 2)
        self.assertIn('expected "Connect IQ Compiler version: 9.3.0"', result.stderr)
        self.assertIn('got "Connect IQ Compiler version: 9.4.0"', result.stderr)
        self.assertFalse(list((self.home / "scratch").rglob("*")),
                         "version check must precede staging")

    def test_lock_is_independent_of_tmpdir(self):
        lock = Path("/tmp") / f"connectiq-monkeyc-tests-{os.getuid()}.lock"
        with lock.open("w") as held:
            fcntl.flock(held, fcntl.LOCK_EX | fcntl.LOCK_NB)
            result = self.run_runner("--compile-only")
        self.assertEqual(result.returncode, 2)
        self.assertIn("another simulator-test run holds", result.stderr)

    def test_launch_error_overrides_pass(self):
        server = subprocess.Popen(["python3", "-c",
            "import socket,time; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1);"
            f"s.bind(('127.0.0.1',{self.port})); s.listen(); time.sleep(12)"])
        self.addCleanup(lambda: (server.terminate(), server.wait()))
        import time
        for _ in range(40):
            with socket.socket() as sock:
                if sock.connect_ex(("127.0.0.1", self.port)) == 0:
                    break
            time.sleep(0.05)
        self.write("monkeydo", '#!/bin/sh\necho "PASSED (passed=1, failed=0, errors=0)"\nexit 127\n')
        result = self.run_runner()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("monkeydo_exit=127", result.stdout)
        self.assertIsNone(server.poll())

    def test_malformed_result(self):
        server = subprocess.Popen(["python3", "-c",
            "import socket,time; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1);"
            f"s.bind(('127.0.0.1',{self.port})); s.listen(); time.sleep(12)"])
        self.addCleanup(lambda: (server.terminate(), server.wait()))
        import time
        for _ in range(40):
            with socket.socket() as sock:
                if sock.connect_ex(("127.0.0.1", self.port)) == 0:
                    break
            time.sleep(0.05)
        self.write("monkeydo", '#!/bin/sh\necho "Ran 0 tests"\n')
        result = self.run_runner()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("missing/malformed final summary", result.stdout)


if __name__ == "__main__":
    unittest.main()
