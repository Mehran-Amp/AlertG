# -*- coding: utf-8 -*-
"""
Phase A1 (32c) — Unit tests for `app/ops/disk_quota.py`.

Covers:
  1. Real `du`-style walk on a fake directory tree (nested files, symlinks skipped,
     missing/unreadable root never raises).
  2. Default env works with no config (`DISK_QUOTA_BYTES` defaults to 2_900_000_000).
  3. Structured `[Ops][disk] used=... quota=... pct=...` logging.
  4. Cache behavior within TTL (does not re-walk until TTL expires or force_refresh=True).
  5. Throttled Telegram admin alert at >=85%, immediate escalation + hourly repeat at >=95%,
     and recovery notice when usage drops below 85%.
  6. Never raises when measurement or Telegram notification throws an error.
  7. Never deletes or modifies any file in the watched tree.
"""
import asyncio
import logging
import os
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from app.ops.disk_quota import (
    DEFAULT_DISK_QUOTA_BYTES,
    DiskQuotaMonitor,
    measure_directory_bytes,
)


class _FakeClock:
    def __init__(self, t: float = 1_000_000.0):
        self.t = t

    def __call__(self) -> float:
        return self.t


class TestDiskQuotaMonitor(unittest.TestCase):
    def _run(self, coro):
        return asyncio.run(coro)

    def test_measure_directory_bytes_walks_tree_skips_symlinks_and_never_deletes(self):
        with TemporaryDirectory() as td:
            root = Path(td)
            (root / "a.bin").write_bytes(b"x" * 1000)
            sub = root / "nested" / "deep"
            sub.mkdir(parents=True)
            (sub / "b.bin").write_bytes(b"y" * 2500)

            # Symlink pointing to a file must not double-count
            link_path = root / "link_to_b.bin"
            try:
                os.symlink(sub / "b.bin", link_path)
            except (OSError, NotImplementedError):
                pass

            total = measure_directory_bytes(str(root))
            self.assertEqual(total, 3500)
            # Confirm nothing was deleted
            self.assertTrue((root / "a.bin").exists())
            self.assertTrue((sub / "b.bin").exists())

    def test_measure_directory_bytes_missing_path_never_raises(self):
        total = measure_directory_bytes("/nonexistent/path/that/does/not/exist/anipricealert_a1")
        self.assertEqual(total, 0)

    def test_default_env_works_with_no_config(self):
        clean_env = {
            k: v
            for k, v in os.environ.items()
            if not k.startswith("DISK_QUOTA_")
        }
        with patch.dict(os.environ, clean_env, clear=True):
            mon = DiskQuotaMonitor()
            self.assertEqual(mon.status()["quota_bytes"], DEFAULT_DISK_QUOTA_BYTES)
            self.assertEqual(mon.status()["interval_seconds"], 600.0)
            self.assertTrue(len(mon.status()["watch_path"]) > 0)

    def test_logs_structured_line_and_caches_within_ttl(self):
        with TemporaryDirectory() as td:
            root = Path(td)
            (root / "data.bin").write_bytes(b"0" * 500)
            clk = _FakeClock(10_000.0)
            calls = {"n": 0}

            def counting_measure(p: str) -> int:
                calls["n"] += 1
                return measure_directory_bytes(p)

            alerts = []

            async def notify(msg: str):
                alerts.append(msg)

            mon = DiskQuotaMonitor(
                watch_path=str(root),
                quota_bytes=1000,
                cache_ttl_seconds=60.0,
                measure_fn=counting_measure,
                notify_fn=notify,
                clock=clk,
            )

            with self.assertLogs("anipricealert.ops", level=logging.INFO) as cm:
                r1 = self._run(mon.check_once())

            self.assertTrue(r1["ok"])
            self.assertEqual(r1["used_bytes"], 500)
            self.assertEqual(r1["quota_bytes"], 1000)
            self.assertAlmostEqual(r1["pct"], 50.0, places=1)
            self.assertEqual(r1["level"], "ok")
            self.assertFalse(r1["alert_triggered"])
            self.assertEqual(alerts, [])
            self.assertEqual(calls["n"], 1)
            self.assertTrue(
                any("[Ops][disk] used=500 quota=1000 pct=50.0%" in out for out in cm.output),
                f"Expected structured log line, got: {cm.output}",
            )

            # Second call within TTL uses cache without re-walking
            clk.t += 20.0
            r2 = self._run(mon.check_once())
            self.assertEqual(calls["n"], 1)
            self.assertEqual(r2["used_bytes"], 500)

            # After TTL expires, re-walks filesystem
            clk.t += 65.0
            (root / "more.bin").write_bytes(b"1" * 200)
            r3 = self._run(mon.check_once())
            self.assertEqual(calls["n"], 2)
            self.assertEqual(r3["used_bytes"], 700)

    def test_thresholds_85_warn_95_hourly_repeat_and_recovery(self):
        clk = _FakeClock(50_000.0)
        usage = {"bytes": 840}
        alerts = []

        async def notify(msg: str):
            alerts.append(msg)

        mon = DiskQuotaMonitor(
            watch_path="/tmp/fake_home",
            quota_bytes=1000,
            warn_pct=85.0,
            crit_pct=95.0,
            warn_repeat_seconds=21600.0,
            crit_repeat_seconds=3600.0,
            cache_ttl_seconds=0.0,
            measure_fn=lambda _p: usage["bytes"],
            notify_fn=notify,
            clock=clk,
        )

        # 84% -> ok, no alert
        r0 = self._run(mon.check_once())
        self.assertEqual(r0["level"], "ok")
        self.assertFalse(r0["alert_triggered"])
        self.assertEqual(len(alerts), 0)

        # 86% -> warn alert sent immediately
        usage["bytes"] = 860
        clk.t += 600.0
        r1 = self._run(mon.check_once())
        self.assertEqual(r1["level"], "warn")
        self.assertTrue(r1["alert_triggered"])
        self.assertEqual(len(alerts), 1)
        self.assertIn("86.0%", alerts[0])

        # 88% after 10 minutes -> throttled (still inside 6h warn window)
        usage["bytes"] = 880
        clk.t += 600.0
        r2 = self._run(mon.check_once())
        self.assertEqual(r2["level"], "warn")
        self.assertFalse(r2["alert_triggered"])
        self.assertEqual(len(alerts), 1)

        # 96% after 10 more minutes -> escalates immediately to critical!
        usage["bytes"] = 960
        clk.t += 600.0
        r3 = self._run(mon.check_once())
        self.assertEqual(r3["level"], "crit")
        self.assertTrue(r3["alert_triggered"])
        self.assertEqual(len(alerts), 2)
        self.assertIn("96.0%", alerts[1])

        # 97% after 30 minutes (< 1h) -> throttled
        usage["bytes"] = 970
        clk.t += 1800.0
        r4 = self._run(mon.check_once())
        self.assertFalse(r4["alert_triggered"])
        self.assertEqual(len(alerts), 2)

        # 97% after 61 minutes (>= 1h) -> critical hourly repeat fires!
        clk.t += 1860.0
        r5 = self._run(mon.check_once())
        self.assertTrue(r5["alert_triggered"])
        self.assertEqual(len(alerts), 3)

        # Drops to 60% -> sends recovery notice and resets alert level
        usage["bytes"] = 600
        clk.t += 600.0
        r6 = self._run(mon.check_once())
        self.assertEqual(r6["level"], "ok")
        self.assertTrue(r6["recovery_sent"])
        self.assertEqual(len(alerts), 4)
        self.assertIsNone(mon.status()["alert_level"])

        # Spikes back to 86% -> alerts immediately because recovery cleared state
        usage["bytes"] = 860
        clk.t += 600.0
        r7 = self._run(mon.check_once())
        self.assertTrue(r7["alert_triggered"])
        self.assertEqual(len(alerts), 5)

    def test_never_raises_on_measurement_or_notify_exception(self):
        clk = _FakeClock(90_000.0)

        def broken_measure(_p: str) -> int:
            raise RuntimeError("boom filesystem")

        mon_err = DiskQuotaMonitor(
            watch_path="/tmp/fake",
            quota_bytes=1000,
            cache_ttl_seconds=0.0,
            measure_fn=broken_measure,
            clock=clk,
        )
        res_err = self._run(mon_err.check_once())
        self.assertFalse(res_err["ok"])
        self.assertEqual(res_err["level"], "error")
        self.assertFalse(res_err["alert_triggered"])

        async def broken_notify(_msg: str):
            raise ConnectionError("telegram unreachable")

        mon_tg = DiskQuotaMonitor(
            watch_path="/tmp/fake",
            quota_bytes=1000,
            cache_ttl_seconds=0.0,
            measure_fn=lambda _p: 960,
            notify_fn=broken_notify,
            clock=clk,
        )
        res_tg = self._run(mon_tg.check_once())
        self.assertTrue(res_tg["ok"])
        self.assertEqual(res_tg["level"], "crit")
        self.assertFalse(res_tg["alert_triggered"])


if __name__ == "__main__":
    unittest.main()
