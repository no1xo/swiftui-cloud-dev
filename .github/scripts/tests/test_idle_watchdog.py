#!/usr/bin/env python3
"""Regression tests for the GitHub Actions inactivity watchdog."""
from __future__ import annotations

import subprocess
import sys
import unittest
from pathlib import Path


WATCHDOG = Path(__file__).resolve().parents[1] / "idle_watchdog.py"


class IdleWatchdogTests(unittest.TestCase):
    def run_watchdog(self, idle_seconds: float, child_code: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [
                sys.executable,
                str(WATCHDOG),
                "--idle-seconds",
                str(idle_seconds),
                "--",
                sys.executable,
                "-c",
                child_code,
            ],
            capture_output=True,
            text=True,
            timeout=8,
            check=False,
        )

    def test_propagates_child_output_and_exit_status(self) -> None:
        result = self.run_watchdog(
            2,
            'print("watchdog-output", flush=True); raise SystemExit(7)',
        )
        self.assertEqual(result.returncode, 7)
        self.assertIn("watchdog-output", result.stdout)

    def test_terminates_command_after_inactivity(self) -> None:
        result = self.run_watchdog(0.5, "import time; time.sleep(5)")
        self.assertEqual(result.returncode, 124)
        self.assertIn("no output or process-group activity for 0.5s", result.stdout)

    def test_cpu_activity_resets_inactivity_deadline(self) -> None:
        result = self.run_watchdog(
            0.8,
            (
                'import time\n'
                'deadline = time.monotonic() + 1.8\n'
                'value = 0\n'
                'while time.monotonic() < deadline:\n'
                '    value += 1\n'
                'print("cpu-work-complete", flush=True)\n'
            ),
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("cpu-work-complete", result.stdout)

    def test_output_resets_inactivity_deadline(self) -> None:
        result = self.run_watchdog(
            2,
            (
                'import time; print("first", flush=True); time.sleep(1.3); '
                'print("second", flush=True); time.sleep(1.3)'
            ),
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("first", result.stdout)
        self.assertIn("second", result.stdout)


if __name__ == "__main__":
    unittest.main()
