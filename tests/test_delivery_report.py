# -*- coding: utf-8 -*-
"""Unit tests for scripts/delivery_report.py (NR0)."""

import hashlib
import io
import json
import os
import tempfile
import unittest
from contextlib import redirect_stdout
from datetime import datetime

from scripts import delivery_report


def _local_epoch(year: int, month: int, day: int, hour: int, minute: int = 0) -> float:
    return datetime(year, month, day, hour, minute).timestamp()


class TestDeliveryReport(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.dir = self._tmp.name

    def tearDown(self):
        self._tmp.cleanup()

    def _write(self, name: str, content: str) -> None:
        with open(os.path.join(self.dir, name), "w", encoding="utf-8") as f:
            f.write(content)

    def test_missing_files_do_not_crash(self):
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = delivery_report.main(["--dir", self.dir, "--hours", "24"])
        self.assertEqual(rc, 0)
        out = buf.getvalue()
        self.assertIn("missing (delivery_journal.json not found)", out)
        self.assertIn("missing (fcm_outbox.json not found)", out)
        self.assertIn("missing (device_health.json not found)", out)

    def test_empty_and_corrupted_files_do_not_crash(self):
        self._write("delivery_journal.json", "   \n")
        self._write("fcm_outbox.json", "{not valid json")
        self._write("device_health.json", "[]")

        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = delivery_report.main(["--dir", self.dir])
        self.assertEqual(rc, 0)
        out = buf.getvalue()
        self.assertIn("empty file", out)
        self.assertIn("corrupted JSON", out)
        self.assertIn("unexpected JSON root type (list, expected object)", out)

    def test_empty_journal_object(self):
        self._write("delivery_journal.json", "{}")
        self._write("fcm_outbox.json", "{}")
        self._write("device_health.json", "{}")

        out = delivery_report.build_report(self.dir, hours=24, now=_local_epoch(2026, 12, 19, 10, 0))
        self.assertIn("empty object (0 entries)", out)
        self.assertIn("active_entries : 0", out)
        self.assertIn("devices: 0", out)

    def test_journal_stats_window_night_and_edge_cases(self):
        now = _local_epoch(2026, 12, 19, 10, 0)
        day_ts = _local_epoch(2026, 12, 19, 9, 0)
        night_23 = _local_epoch(2026, 12, 18, 23, 30)
        night_03 = _local_epoch(2026, 12, 19, 3, 15)
        old_ts = _local_epoch(2026, 12, 17, 2, 0)  # outside 24h window

        journal = {
            # Day acked in 5s (<=10s)
            "d1": {
                "alert_id": "a1",
                "state": "acked",
                "queued_at": day_ts,
                "sent_at": day_ts + 1,
                "acked_at": day_ts + 6,
                "telegram_fallback_sent": False,
            },
            # Night acked in 30s (10s-60s)
            "d2": {
                "alert_id": "a2",
                "state": "acked",
                "queued_at": night_23,
                "sent_at": night_23 + 1,
                "acked_at": night_23 + 31,
            },
            # Night acked in 120s (>60s)
            "d3": {
                "alert_id": "a3",
                "state": "acked",
                "queued_at": night_03,
                "sent_at": night_03 + 2,
                "acked_at": night_03 + 122,
            },
            # Acked with missing sent_at (must not crash or skew latency)
            "d4": {
                "alert_id": "a4",
                "state": "acked",
                "queued_at": day_ts,
                "sent_at": None,
                "acked_at": day_ts + 10,
            },
            # Unacked with Telegram fallback
            "d5": {
                "alert_id": "a5",
                "state": "unacked",
                "queued_at": night_03,
                "sent_at": night_03 + 1,
                "acked_at": None,
                "telegram_fallback_sent": True,
            },
            # Null fields inside entry
            "d6": {
                "alert_id": None,
                "state": None,
                "queued_at": day_ts,
                "sent_at": None,
                "acked_at": None,
                "telegram_fallback_sent": None,
            },
            # Missing queued_at (skipped under --hours)
            "d7": {
                "alert_id": "a7",
                "state": "sent",
                "queued_at": None,
                "sent_at": day_ts,
            },
            # Outside 24h window (excluded)
            "d8": {
                "alert_id": "a8",
                "state": "unacked",
                "queued_at": old_ts,
                "sent_at": old_ts + 1,
                "telegram_fallback_sent": True,
            },
            # Non-dict malformed entry
            "d9": "corrupt-entry",
        }
        self._write("delivery_journal.json", json.dumps(journal))

        out = delivery_report.build_report(self.dir, hours=24, now=now)
        self.assertIn("kept=6, out_of_window=1, missing_queued_at=1, invalid_entries=1", out)
        # Overall: 3 acked latency samples (5s, 30s, 120s) + 1 missing
        self.assertIn("states                 : acked=4, unacked=1, unknown=1", out)
        self.assertIn("acked latency (n=3, missing sent_at/acked_at=1):", out)
        self.assertIn("<=10s                : 1 (33.3%)", out)
        self.assertIn("10s-60s              : 1 (33.3%) [cumulative <=60s: 2 (66.7%)]", out)
        self.assertIn(">60s                 : 1 (33.3%)", out)
        self.assertIn("avg / median / p95   : 51.67s / 30.00s / 120.00s", out)
        # Night bucket: d2 (acked 30s), d3 (acked 120s), d5 (unacked + telegram fallback)
        self.assertIn("[Night (23:00-07:00 server local, by queued_at)]", out)
        self.assertIn("states                 : acked=2, unacked=1", out)
        self.assertIn("telegram_fallback_sent : 1", out)
        self.assertIn("avg / median / p95   : 75.00s / 75.00s / 120.00s", out)

    def test_outbox_counts_active_and_resend_distribution(self):
        now = 1_700_000_000.0
        outbox = {
            "e1": {"resend_count": 0, "attempts": 1, "phase": "awaiting_ack", "expires_at": now + 3600},
            "e2": {"resend_count": 1, "attempts": 0, "phase": "awaiting_ack", "expires_at": now + 3600},
            "e3": {"resend_count": 1, "attempts": 2, "phase": "resending", "expires_at": now + 3600},
            "e4": {"resend_count": None, "attempts": 0, "phase": "pending", "expires_at": now + 3600},
            "e5": {"resend_count": 2, "expires_at": now - 10},  # expired
            "e6": 12345,  # invalid entry
            "secret_entry": {
                "user_id": "sensitive_user@example.com",
                "fallback_chat_id": "999888777",
                "resend_count": 0,
                "expires_at": now + 3600,
            },
        }
        self._write("fcm_outbox.json", json.dumps(outbox))

        out = delivery_report.build_report(self.dir, now=now)
        self.assertIn("active_entries : 5", out)
        self.assertIn("expired_skipped: 1", out)
        self.assertIn("invalid_entries: 1", out)
        self.assertIn("resend_count   : 0=2, 1=2, unknown=1", out)
        self.assertNotIn("sensitive_user@example.com", out)
        self.assertNotIn("999888777", out)

    def test_devices_hashing_silent_label_and_no_pii_leak(self):
        now = 1_700_000_000.0
        secret_uid = "alice.secret@example.com"
        secret_tail = "Zx9Ab1"
        fresh_uid = "bob_fresh_user_id"
        fresh_tail = "Qw7Er2"

        devices = {
            secret_uid: {
                "user_id": secret_uid,
                "fcm_token_tail": secret_tail,
                "received_at": now - (60 * 60),  # 60m old -> SILENT
                "battery_unrestricted": False,
                "fgs_running": False,
                "notifications_enabled": True,
                "app_version": "3.9.2",
            },
            fresh_uid: {
                "user_id": fresh_uid,
                "fcm_token_tail": fresh_tail,
                "received_at": now - (10 * 60),  # 10m old -> not silent
                "battery_unrestricted": True,
                "fgs_running": True,
                "notifications_enabled": None,
                "app_version": None,
            },
        }
        self._write("device_health.json", json.dumps(devices))

        out = delivery_report.build_report(self.dir, now=now)
        expected_silent_hash = hashlib.sha256(secret_uid.encode("utf-8")).hexdigest()[:8]
        expected_fresh_hash = hashlib.sha256(fresh_uid.encode("utf-8")).hexdigest()[:8]

        self.assertIn("devices: 2 (silent>45m: 1)", out)
        self.assertIn(f"{expected_silent_hash} | age=1.0h [SILENT] | batt=false | fgs=false | notif=true | ver=3.9.2", out)
        self.assertIn(f"{expected_fresh_hash} | age=10.0m | batt=true | fgs=true | notif=n/a | ver=n/a", out)

        # Strict PII check
        self.assertNotIn(secret_uid, out)
        self.assertNotIn("alice", out)
        self.assertNotIn("example.com", out)
        self.assertNotIn(secret_tail, out)
        self.assertNotIn(fresh_uid, out)
        self.assertNotIn(fresh_tail, out)

    def test_invalid_cli_args_return_2(self):
        rc_bad_dir = delivery_report.main(["--dir", os.path.join(self.dir, "nope")])
        self.assertEqual(rc_bad_dir, 2)
        rc_bad_hours = delivery_report.main(["--dir", self.dir, "--hours", "0"])
        self.assertEqual(rc_bad_hours, 2)


if __name__ == "__main__":
    unittest.main()
