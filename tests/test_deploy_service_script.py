"""Offline argument-validation tests for deploy/install-service.sh."""

import os
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "deploy/install-service.sh"


class DeployServiceScriptTest(unittest.TestCase):
    def _run(self, *args: str, with_systemctl: bool = True) -> subprocess.CompletedProcess:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            env = os.environ.copy()
            env["HOME"] = str(tmp_path)
            env["XDG_CONFIG_HOME"] = str(tmp_path / ".config")
            if with_systemctl:
                stub = tmp_path / "systemctl"
                stub.write_text("#!/usr/bin/env bash\nexit 0\n", encoding="utf-8")
                stub.chmod(stub.stat().st_mode | stat.S_IXUSR)
                env["PATH"] = f"{tmp_path}:{env.get('PATH', '')}"
            return subprocess.run(
                ["bash", str(SCRIPT), *args],
                capture_output=True,
                text=True,
                env=env,
            )

    def test_help(self):
        res = self._run("--help", with_systemctl=False)
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("systemd user service", res.stdout)
        self.assertIn("--uninstall", res.stdout)

    def test_unknown_flag_rejected(self):
        res = self._run("--no-such-flag", with_systemctl=False)
        self.assertNotEqual(res.returncode, 0)
        self.assertIn("unknown option", res.stderr.lower())

    def test_invalid_port_rejected(self):
        for bad_port in ("0", "70000", "abc"):
            with self.subTest(port=bad_port):
                res = self._run("--port", bad_port)
                self.assertNotEqual(res.returncode, 0)
                self.assertIn("invalid port", res.stderr.lower())

    def test_mismatched_tls_flags_rejected(self):
        with tempfile.NamedTemporaryFile() as dummy:
            for args in (("--tls-cert", dummy.name), ("--tls-key", dummy.name)):
                with self.subTest(args=args):
                    res = self._run(*args)
                    self.assertNotEqual(res.returncode, 0)
                    self.assertIn("together", res.stderr.lower())


if __name__ == "__main__":
    unittest.main()
