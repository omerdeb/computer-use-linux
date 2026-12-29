#!/usr/bin/env python3
import os
import subprocess
import sys
import time
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "core"))
from computer_use_linux.backends import tui


class TestTuiBackend(unittest.TestCase):
    def test_key_name_and_keys_to_bytes(self):
        self.assertEqual(tui._key_name("ctrl+c"), "C-c")
        self.assertEqual(tui._key_name("Esc"), "Escape")
        self.assertEqual(tui._key_name("Enter"), "Enter")
        self.assertIsNone(tui._key_name("enter"))
        self.assertEqual(tui._keys_to_bytes("ctrl+c"), b"\x03")
        self.assertEqual(tui._keys_to_bytes("Up"), b"\x1b[A")
        self.assertEqual(tui._keys_to_bytes("hello"), b"hello")

    def test_session_normalization_and_ansi_strip(self):
        self.assertEqual(tui._normalize_session("dev.1:main"), "dev_1_main")
        self.assertEqual(tui._normalize_session(""), "default")
        self.assertEqual(tui._pane("build"), "=build:")
        self.assertEqual(tui._sess("build"), "=build")
        self.assertEqual(tui._strip_ansi("\x1b[31mred\x1b[0m\r\nok"), "red\nok")


class TestWindowsPipeRun(unittest.TestCase):
    """`run` on Windows (cmd.exe through pipes). Popen is faked, so it runs anywhere."""

    def _run(self, communicate, returncode=0, timeout=1):
        proc = mock.Mock(pid=4242, returncode=returncode)
        proc.communicate.side_effect = communicate
        with mock.patch.object(tui.subprocess, "Popen", return_value=proc), \
                mock.patch.object(tui.subprocess, "run") as run, \
                mock.patch.object(tui, "_console_encoding", return_value="utf-8"):
            try:
                return tui.TuiBackend()._run_pipe("cmd", "default", timeout), proc, run
            finally:
                self.killed = [c.args[0] for c in run.call_args_list]

    def test_finished_command_keeps_output_and_exit_code(self):
        res, proc, run = self._run([(b"out\r\n", b"err\r\n")], returncode=3)
        self.assertEqual((res.output, res.exit_code, res.timed_out), ("out\nerr", 3, False))
        run.assert_not_called()
        proc.kill.assert_not_called()

    def test_timeout_kills_whole_tree_and_keeps_partial_output(self):
        expired = subprocess.TimeoutExpired("cmd", 1)
        res, proc, _ = self._run([expired, (b"partial\r\n", b"")], returncode=1)
        self.assertEqual((res.output, res.exit_code, res.timed_out), ("partial", -1, True))
        self.assertEqual(self.killed, [["taskkill", "/F", "/T", "/PID", "4242"]])

    def test_timeout_never_waits_for_pipes_without_a_limit(self):
        expired = subprocess.TimeoutExpired("cmd", 1)
        res, proc, _ = self._run([expired, expired])
        self.assertEqual((res.output, res.exit_code, res.timed_out), ("", -1, True))
        for call in proc.communicate.call_args_list:
            self.assertIsNotNone(call.kwargs.get("timeout"))

    def test_interrupt_kills_tree_and_propagates(self):
        with self.assertRaises(KeyboardInterrupt):
            self._run([KeyboardInterrupt()])
        self.assertEqual(self.killed, [["taskkill", "/F", "/T", "/PID", "4242"]])

    def test_kill_tree_falls_back_when_taskkill_is_missing(self):
        proc = mock.Mock(pid=4242)
        with mock.patch.object(tui.subprocess, "run", side_effect=FileNotFoundError):
            tui._kill_tree(proc)
        proc.kill.assert_called_once_with()

    @unittest.skipUnless(sys.platform == "win32", "needs a real cmd.exe")
    def test_real_timeout_returns_promptly(self):
        backend = tui.TuiBackend()
        backend.tmux = None
        started = time.monotonic()
        res = backend.run("echo before& ping -n 20 127.0.0.1 >nul", timeout=1)
        self.assertLess(time.monotonic() - started, 10)
        self.assertEqual((res.output, res.exit_code, res.timed_out), ("before", -1, True))


if __name__ == "__main__":
    unittest.main()
