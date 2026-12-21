# -*- coding: utf-8 -*-
"""Tests for NR0b-1: hashed heartbeat history JSONL and report gaps section."""

import hashlib
import io
import json
import os
import tempfile
import time
import unittest
from contextlib import redirect_stdout
from datetime import datetime
from unittest.mock import patch

from fastapi.testclient import TestClient

import app.config as config
import server
from app.routes import devices
from scripts import delivery_report
from server import app


def _local_epoch(year: int, month: int, day: int, hour: int, minute: int = 0) -> float:
    return datetime(year, month, day, hour, minute).timestamp()


def _fmt_local(ts: float) -> str:
    return datetime.fromtimestamp(ts).strftime("%Y-%m-%d %H:%M:%S")


class TestHeartbeatHistory(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.dir = self._tmp.name
        self.health_file = os.path.join(self.dir, "device_health.json")
        self.history_file = os.path.join(self.dir, "device_heartbeat_history.jsonl")

        self._orig_health_file = devices.DEVICE_HEALTH_FILE
        self._orig_history_file = devices.DEVICE_HEARTBEAT_HISTORY_FILE
        self._orig_health = dict(devices.DEVICE_HEALTH)
        self._orig_write_count = devices._heartbeat_history_write_count

        devices.DEVICE_HEALTH_FILE = self.health_file
        devices.DEVICE_HEARTBEAT_HISTORY_FILE = self.history_file
        devices.DEVICE_HEALTH.clear()
        devices._heartbeat_history_write_count = 0

        self.api_key = "test_nr0b1_api_key_123"
        self.headers = {"X-API-Key": self.api_key}

    def tearDown(self):
        devices.DEVICE_HEALTH_FILE = self._orig_health_file
        devices.DEVICE_HEARTBEAT_HISTORY_FILE = self._orig_history_file
        devices.DEVICE_HEALTH.clear()
        devices.DEVICE_HEALTH.update(self._orig_health)
        devices._heartbeat_history_write_count = self._orig_write_count
        self._tmp.cleanup()

    def test_heartbeat_appends_hashed_entry_without_pii(self):
        secret_uid = "Alice.Secret@Example.com"
        secret_tail = "Zx9Ab1"
        expected_hash = hashlib.sha256(secret_uid.strip().lower().encode("utf-8")).hexdigest()[:8]

        with patch.object(config, "API_KEY", self.api_key), \
             patch.object(server, "API_KEY", self.api_key):
            client = TestClient(app)
            res = client.post(
                "/api/device/heartbeat",
                json={
                    "user_id": f"  {secret_uid}  ",
                    "fcm_token_tail": f"full_token_prefix_{secret_tail}",
                    "app_version": "3.9.0",
                    "notifications_enabled": True,
                    "battery_unrestricted": True,
                    "fgs_running": True,
                },
                headers=self.headers,
            )

        self.assertEqual(res.status_code, 200)
        received_at = int(res.json()["received_at"])

        with open(self.history_file, "r", encoding="utf-8") as f:
            raw = f.read()
        lines = [line for line in raw.splitlines() if line.strip()]
        self.assertEqual(len(lines), 1)

        entry = json.loads(lines[0])
        self.assertEqual(set(entry.keys()), {"u", "t"})
        self.assertEqual(entry["u"], expected_hash)
        self.assertEqual(entry["t"], received_at)

        self.assertNotIn("alice", raw.lower())
        self.assertNotIn("example.com", raw.lower())
        self.assertNotIn(secret_tail, raw)
        self.assertNotIn("full_token_prefix", raw)

    def test_rotation_by_write_count_drops_entries_older_than_7_days(self):
        now_ts = int(time.time())
        old_ts = now_ts - (8 * 24 * 3600)
        recent_ts = now_ts - (2 * 24 * 3600)
        old_hash = "1111aaaa"
        recent_hash = "2222bbbb"

        with open(self.history_file, "w", encoding="utf-8") as f:
            f.write(json.dumps({"u": old_hash, "t": old_ts}) + "\n")
            f.write("{broken json line\n")
            f.write(json.dumps({"u": recent_hash, "t": recent_ts}) + "\n")

        with patch.object(devices, "HEARTBEAT_HISTORY_ROTATE_EVERY", 1), \
             patch.object(config, "API_KEY", self.api_key), \
             patch.object(server, "API_KEY", self.api_key):
            client = TestClient(app)
            res = client.post(
                "/api/device/heartbeat",
                json={"user_id": "new_user_nr0b1"},
                headers=self.headers,
            )

        self.assertEqual(res.status_code, 200)
        self.assertFalse(os.path.exists(self.history_file + ".tmp"))

        with open(self.history_file, "r", encoding="utf-8") as f:
            entries = [json.loads(line) for line in f if line.strip()]

        hashes = [e["u"] for e in entries]
        expected_new = hashlib.sha256(b"new_user_nr0b1").hexdigest()[:8]
        self.assertNotIn(old_hash, hashes)
        self.assertIn(recent_hash, hashes)
        self.assertIn(expected_new, hashes)

    def test_rotation_by_file_size_drops_entries_older_than_7_days(self):
        now_ts = int(time.time())
        old_ts = now_ts - (10 * 24 * 3600)
        recent_ts = now_ts - 3600

        with open(self.history_file, "w", encoding="utf-8") as f:
            for i in range(10):
                f.write(json.dumps({"u": f"{i:08x}", "t": old_ts}) + "\n")
            f.write(json.dumps({"u": "deadbeef", "t": recent_ts}) + "\n")

        with patch.object(devices, "HEARTBEAT_HISTORY_ROTATE_EVERY", 999999), \
             patch.object(devices, "HEARTBEAT_HISTORY_MAX_BYTES", 100):
            devices.append_device_heartbeat_history("size_rotate_user", now_ts)

        self.assertFalse(os.path.exists(self.history_file + ".tmp"))
        with open(self.history_file, "r", encoding="utf-8") as f:
            entries = [json.loads(line) for line in f if line.strip()]

        hashes = [e["u"] for e in entries]
        expected_new = hashlib.sha256(b"size_rotate_user").hexdigest()[:8]
        self.assertNotIn("00000000", hashes)
        self.assertIn("deadbeef", hashes)
        self.assertIn(expected_new, hashes)

    def test_history_write_failure_does_not_break_heartbeat(self):
        # Point history file to a directory so open(..., "a") raises IsADirectoryError.
        bad_history_dir = os.path.join(self.dir, "history_is_a_dir")
        os.makedirs(bad_history_dir, exist_ok=True)
        devices.DEVICE_HEARTBEAT_HISTORY_FILE = bad_history_dir

        with patch.object(config, "API_KEY", self.api_key), \
             patch.object(server, "API_KEY", self.api_key):
            client = TestClient(app)
            res = client.post(
                "/api/device/heartbeat",
                json={"user_id": "resilient_user", "fgs_running": True},
                headers=self.headers,
            )

        self.assertEqual(res.status_code, 200)
        self.assertEqual(res.json().get("status"), "ok")
        self.assertIn("resilient_user", devices.DEVICE_HEALTH)

    def test_delivery_report_missing_empty_and_corrupted_history(self):
        # Missing
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = delivery_report.main(["--dir", self.dir, "--hours", "24"])
        self.assertEqual(rc, 0)
        self.assertIn("missing (device_heartbeat_history.jsonl not found)", buf.getvalue())

        # Empty
        with open(self.history_file, "w", encoding="utf-8") as f:
            f.write("   \n\n")
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = delivery_report.main(["--dir", self.dir, "--hours", "24"])
        self.assertEqual(rc, 0)
        self.assertIn("empty file", buf.getvalue())

        # Corrupted
        with open(self.history_file, "w", encoding="utf-8") as f:
            f.write("not json\n")
            f.write('{"u":"secret@example.com","t":123}\n')
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = delivery_report.main(["--dir", self.dir, "--hours", "24"])
        self.assertEqual(rc, 0)
        out = buf.getvalue()
        self.assertIn("corrupted JSONL (2 invalid line(s), 0 valid records)", out)
        self.assertNotIn("secret@example.com", out)

    def test_delivery_report_heartbeat_gaps_and_no_pii(self):
        now = _local_epoch(2026, 12, 21, 12, 0)
        t_old = _local_epoch(2026, 12, 19, 10, 0)  # outside 24h
        t1 = _local_epoch(2026, 12, 21, 1, 0)
        t2 = _local_epoch(2026, 12, 21, 1, 20)     # 20m gap (<=45m)
        t3 = _local_epoch(2026, 12, 21, 3, 20)     # 2.0h gap (>45m)
        t4 = _local_epoch(2026, 12, 21, 5, 0)      # 1.7h gap (>45m)
        h_gap = "a1b2c3d4"
        h_ok = "0f1e2d3c"

        with open(self.history_file, "w", encoding="utf-8") as f:
            f.write(json.dumps({"u": h_gap, "t": t_old}) + "\n")
            f.write(json.dumps({"u": h_gap, "t": t3}) + "\n")   # intentionally unsorted
            f.write(json.dumps({"u": h_gap, "t": t1}) + "\n")
            f.write(json.dumps({"u": h_gap, "t": t4}) + "\n")
            f.write(json.dumps({"u": h_gap, "t": t2}) + "\n")
            f.write(json.dumps({"u": h_ok, "t": t1}) + "\n")
            f.write(json.dumps({"u": h_ok, "t": t1 + 15 * 60}) + "\n")
            f.write("{bad json\n")
            f.write(json.dumps({"u": "leaked_user@example.com", "t": t1}) + "\n")

        out = delivery_report.build_report(self.dir, hours=24, now=now)
        self.assertIn("--- Heartbeat Gaps (device_heartbeat_history.jsonl) ---", out)
        self.assertIn("filter: kept=6, out_of_window=1, invalid_lines=2", out)
        self.assertIn(f"{h_gap} | count=4 | max_gap=2.0h | gaps>45m=2", out)
        self.assertIn(f"gap 2.0h: {_fmt_local(t2)} -> {_fmt_local(t3)}", out)
        self.assertIn(f"gap 1.7h: {_fmt_local(t3)} -> {_fmt_local(t4)}", out)
        self.assertIn(f"{h_ok} | count=2 | max_gap=15.0m | gaps>45m=0", out)
        self.assertNotIn("leaked_user@example.com", out)


if __name__ == "__main__":
    unittest.main()
