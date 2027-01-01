import datetime
import importlib.util
import io
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock


def load_health():
    root = Path(__file__).resolve().parents[1]
    module_path = root / "hosts" / "homelab-pi" / "health-check.py"
    spec = importlib.util.spec_from_file_location("health_check_test", module_path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class HealthCheckNotificationTests(unittest.TestCase):
    def test_build_message_new_errors(self):
        health = load_health()
        message, state = health.build_notification_message(
            "homelab-pi",
            "2026-12-28 10:00 CET",
            ["service: bazarr.service: inactive"],
            [],
            1,
            "http://10.201.0.2:3000",
        )
        self.assertIn("[homelab-pi] ERROR (2026-12-28 10:00 CET)", message)
        self.assertIn("Active errors (1):", message)
        self.assertIn("- service: bazarr.service: inactive", message)
        self.assertIn("Dashboard: http://10.201.0.2:3000", message)
        self.assertEqual(state, ["service: bazarr.service: inactive"])

    def test_build_message_cleared(self):
        health = load_health()
        message, state = health.build_notification_message(
            "homelab-pi",
            "2026-12-28 10:01 CET",
            [],
            ["service: bazarr.service: inactive"],
            2,
            "http://10.201.0.2:3000",
        )
        self.assertIn("ERROR CLEARED", message)
        self.assertIn("No active errors (2 warnings remaining)", message)
        self.assertEqual(state, [])

    def test_build_message_partial_resolution(self):
        health = load_health()
        message, state = health.build_notification_message(
            "homelab-pi",
            "2026-12-28 10:02 CET",
            ["service: jellyfin.service: inactive"],
            ["service: bazarr.service: inactive", "service: jellyfin.service: inactive"],
            0,
            "http://10.201.0.2:3000",
        )
        self.assertIn("ERROR PARTIALLY RESOLVED", message)
        self.assertIn("Resolved issues:", message)
        self.assertIn("- service: bazarr.service: inactive", message)
        self.assertIn("Active errors (1):", message)
        self.assertEqual(state, ["service: jellyfin.service: inactive"])

    def test_notify_errors_writes_state_on_success(self):
        health = load_health()
        with tempfile.TemporaryDirectory() as tmp:
            state = Path(tmp) / "state.json"
            uptime = Path(tmp) / "uptime"
            uptime.write_text("900.00 1000.00\n")
            sent = []

            def sender(message):
                sent.append(message)
                return True

            health.notify_errors(
                {"warnings": 0},
                [{"severity": "error", "check": "service", "message": "bazarr.service: inactive"}],
                enabled=True,
                state_path=state,
                uptime_path=uptime,
                boot_grace_seconds=420,
                send_func=sender,
                hostname="homelab-pi",
                now=datetime.datetime(2026, 12, 28, 10, 0, tzinfo=datetime.timezone.utc),
                dashboard_url="http://10.201.0.2:3000",
            )

            self.assertEqual(len(sent), 1)
            self.assertIn("bazarr.service: inactive", sent[0])
            data = json.loads(state.read_text())
            self.assertEqual(data["errors"], ["service: bazarr.service: inactive"])

    def test_notify_errors_does_not_resend_same_state(self):
        health = load_health()
        with tempfile.TemporaryDirectory() as tmp:
            state = Path(tmp) / "state.json"
            state.write_text(json.dumps({"errors": ["service: bazarr.service: inactive"]}))
            uptime = Path(tmp) / "uptime"
            uptime.write_text("900.00 1000.00\n")
            sent = []

            health.notify_errors(
                {"warnings": 0},
                [{"severity": "error", "check": "service", "message": "bazarr.service: inactive"}],
                enabled=True,
                state_path=state,
                uptime_path=uptime,
                boot_grace_seconds=420,
                send_func=lambda message: sent.append(message) or True,
                hostname="homelab-pi",
                now=datetime.datetime(2026, 12, 28, 10, 0, tzinfo=datetime.timezone.utc),
                dashboard_url="http://10.201.0.2:3000",
            )

            self.assertEqual(sent, [])

    def test_notify_errors_respects_boot_grace(self):
        health = load_health()
        with tempfile.TemporaryDirectory() as tmp:
            state = Path(tmp) / "state.json"
            uptime = Path(tmp) / "uptime"
            uptime.write_text("100.00 100.00\n")
            sent = []

            health.notify_errors(
                {"warnings": 0},
                [{"severity": "error", "check": "service", "message": "bazarr.service: inactive"}],
                enabled=True,
                state_path=state,
                uptime_path=uptime,
                boot_grace_seconds=420,
                send_func=lambda message: sent.append(message) or True,
                hostname="homelab-pi",
                now=datetime.datetime(2026, 12, 28, 10, 0, tzinfo=datetime.timezone.utc),
                dashboard_url="http://10.201.0.2:3000",
            )

            self.assertEqual(sent, [])
            self.assertFalse(state.exists())

    def test_notify_errors_does_not_overwrite_state_when_send_fails(self):
        health = load_health()
        with tempfile.TemporaryDirectory() as tmp:
            state = Path(tmp) / "state.json"
            state.write_text(json.dumps({"errors": ["service: old: inactive"]}))
            uptime = Path(tmp) / "uptime"
            uptime.write_text("900.00 1000.00\n")

            health.notify_errors(
                {"warnings": 0},
                [{"severity": "error", "check": "service", "message": "bazarr.service: inactive"}],
                enabled=True,
                state_path=state,
                uptime_path=uptime,
                boot_grace_seconds=420,
                send_func=lambda message: False,
                hostname="homelab-pi",
                now=datetime.datetime(2026, 12, 28, 10, 0, tzinfo=datetime.timezone.utc),
                dashboard_url="http://10.201.0.2:3000",
            )

            data = json.loads(state.read_text())
            self.assertEqual(data["errors"], ["service: old: inactive"])

    def test_load_notification_errors_handles_corrupt_state(self):
        health = load_health()
        with tempfile.TemporaryDirectory() as tmp:
            state = Path(tmp) / "state.json"
            state.write_text("{not json")
            self.assertEqual(health.load_notification_errors(state), [])


if __name__ == "__main__":
    unittest.main()
