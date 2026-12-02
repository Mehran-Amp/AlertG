# -*- coding: utf-8 -*-
"""
Phase 37b — Bonbast data freshness measurement & rate-limited logging tests.
Verifies:
1. Exact UTC parsing of `last_modified` ('Month DD, YYYY HH:MM', e.g. 'December 02, 2026 09:10') with fake clock.
2. Safe `None` return (no exceptions) for missing, malformed, or non-dict payloads.
3. Rate-limited `[Bonbast][freshness]` logging (at most once per 180 seconds) and cache update in
   `IRAN_MARKET_CACHE['bonbast_age']` / `IRAN_MARKET_CACHE['__bonbast_age__']`.
4. `WARN` level + `stale=true` when `age_s > 1800` (e.g. `age_s=2000`).
5. Zero change in `compute_bonbast_symbol_price` and `fetch_iran` output (even when `age_s > 1800`).
"""
import logging
import sys
import types
import unittest
from datetime import datetime, timezone
from unittest.mock import AsyncMock, MagicMock, patch

try:
    import httpx  # noqa: F401
except ModuleNotFoundError:
    _httpx_stub = types.ModuleType("httpx")
    _httpx_stub.AsyncClient = MagicMock
    _httpx_stub.Timeout = MagicMock
    _httpx_stub.Limits = MagicMock
    _httpx_stub.HTTPError = Exception
    _httpx_stub.TimeoutException = Exception
    sys.modules["httpx"] = _httpx_stub

try:
    import apscheduler  # noqa: F401
except ModuleNotFoundError:
    _aps = MagicMock()
    sys.modules["apscheduler"] = _aps
    sys.modules["apscheduler.schedulers"] = _aps
    sys.modules["apscheduler.schedulers.asyncio"] = _aps

try:
    import pydantic  # noqa: F401
except ModuleNotFoundError:
    _pyd = MagicMock()
    _pyd.BaseModel = object
    sys.modules["pydantic"] = _pyd

import app.markets.iran as iran_mod
from app.markets.iran import (
    _record_bonbast_freshness,
    bonbast_data_age_seconds,
    compute_bonbast_symbol_price,
    fetch_iran,
    resolve_direct_bonbast_bulk,
)
from app.state import IRAN_MARKET_CACHE


class TestBonbastFreshness(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        IRAN_MARKET_CACHE.clear()
        iran_mod._last_bonbast_freshness_log_ts = None

    def tearDown(self):
        IRAN_MARKET_CACHE.clear()
        iran_mod._last_bonbast_freshness_log_ts = None

    def test_01_parses_last_modified_utc_with_fake_clock(self):
        bb_map = {
            "usd1": "70500",
            "last_modified": "December 02, 2026 09:10",
        }
        # Fake clock: 2026-12-02 09:25:30 UTC -> 15 min 30 sec = 930.0s
        fake_now_dt = datetime(2026, 12, 2, 9, 25, 30, tzinfo=timezone.utc)
        age = bonbast_data_age_seconds(bb_map, now_utc=fake_now_dt)
        self.assertEqual(age, 930.0)

        # Also works when now_utc is passed as epoch float
        age_epoch = bonbast_data_age_seconds(bb_map, now_utc=fake_now_dt.timestamp())
        self.assertEqual(age_epoch, 930.0)

    def test_02_returns_none_for_missing_or_malformed_without_raising(self):
        fake_now_dt = datetime(2026, 12, 2, 9, 25, 30, tzinfo=timezone.utc)

        self.assertIsNone(bonbast_data_age_seconds(None, now_utc=fake_now_dt))
        self.assertIsNone(bonbast_data_age_seconds({}, now_utc=fake_now_dt))
        self.assertIsNone(bonbast_data_age_seconds({"usd1": "70500"}, now_utc=fake_now_dt))
        self.assertIsNone(bonbast_data_age_seconds({"last_modified": ""}, now_utc=fake_now_dt))
        self.assertIsNone(bonbast_data_age_seconds({"last_modified": "   "}, now_utc=fake_now_dt))
        self.assertIsNone(bonbast_data_age_seconds({"last_modified": "2026-12-02 09:10"}, now_utc=fake_now_dt))
        self.assertIsNone(bonbast_data_age_seconds({"last_modified": "NotADate 99, 2026 99:99"}, now_utc=fake_now_dt))
        self.assertIsNone(bonbast_data_age_seconds({"last_modified": 123456789}, now_utc=fake_now_dt))
        self.assertIsNone(bonbast_data_age_seconds(["not", "a", "dict"], now_utc=fake_now_dt))  # type: ignore[arg-type]

    def test_03_logs_at_most_once_per_180_seconds_and_stores_cache_age(self):
        bb_map = {
            "usd1": "70500",
            "last_modified": "December 02, 2026 09:10",
        }
        base_dt = datetime(2026, 12, 2, 9, 12, 0, tzinfo=timezone.utc)  # age = 120s
        t0 = 1_000_000.0

        with self.assertLogs(iran_mod.logger, level="INFO") as cm:
            age1 = _record_bonbast_freshness(bb_map, now_utc=base_dt, mono_now=t0)
            # Second call 60s later (< 180s): cache updates, no new log line emitted
            age2 = _record_bonbast_freshness(
                bb_map,
                now_utc=datetime(2026, 12, 2, 9, 13, 0, tzinfo=timezone.utc),
                mono_now=t0 + 60.0,
            )
            # Third call 179.9s later (< 180s): still throttled
            age3 = _record_bonbast_freshness(
                bb_map,
                now_utc=datetime(2026, 12, 2, 9, 14, 0, tzinfo=timezone.utc),
                mono_now=t0 + 179.9,
            )
            # Fourth call at 180.0s (>= 180s): emits second log line
            age4 = _record_bonbast_freshness(
                bb_map,
                now_utc=datetime(2026, 12, 2, 9, 15, 0, tzinfo=timezone.utc),
                mono_now=t0 + 180.0,
            )

        self.assertEqual(age1, 120.0)
        self.assertEqual(age2, 180.0)
        self.assertEqual(age3, 240.0)
        self.assertEqual(age4, 300.0)
        self.assertEqual(IRAN_MARKET_CACHE.get("bonbast_age"), 300.0)
        self.assertEqual(IRAN_MARKET_CACHE.get("__bonbast_age__"), 300.0)

        freshness_lines = [m for m in cm.output if "[Bonbast][freshness]" in m]
        self.assertEqual(len(freshness_lines), 2)
        self.assertIn("age_s=120", freshness_lines[0])
        self.assertIn("last_modified=\"December 02, 2026 09:10\"", freshness_lines[0])
        self.assertIn("stale=false", freshness_lines[0])
        self.assertIn("age_s=300", freshness_lines[1])

    def test_04_warns_with_stale_true_when_age_exceeds_1800s(self):
        # 09:10:00 + 2000s (33m 20s) = 09:43:20 UTC
        bb_map = {
            "usd1": "70500",
            "last_modified": "December 02, 2026 09:10",
        }
        now_dt = datetime(2026, 12, 2, 9, 43, 20, tzinfo=timezone.utc)

        with self.assertLogs(iran_mod.logger, level="WARNING") as cm:
            age = _record_bonbast_freshness(bb_map, now_utc=now_dt, mono_now=2_000_000.0)

        self.assertEqual(age, 2000.0)
        self.assertEqual(IRAN_MARKET_CACHE.get("bonbast_age"), 2000.0)
        self.assertEqual(IRAN_MARKET_CACHE.get("__bonbast_age__"), 2000.0)
        self.assertEqual(len(cm.records), 1)
        self.assertEqual(cm.records[0].levelno, logging.WARNING)
        self.assertIn("[Bonbast][freshness]", cm.output[0])
        self.assertIn("WARN", cm.output[0])
        self.assertIn("age_s=2000", cm.output[0])
        self.assertIn("stale=true", cm.output[0])

    async def test_05_resolve_direct_bonbast_bulk_and_fetch_iran_preserve_exact_pricing(self):
        # Even with a very old last_modified (age_s = 2000 > 1800), prices and LIVE state are untouched
        stale_bb_payload = {
            "usd1": "71200",
            "gol18": "4560000",
            "mithqal": "19750000",
            "iqd1": "5400",
            "last_modified": "December 02, 2026 09:10",
        }

        # 1. compute_bonbast_symbol_price is completely unaffected by last_modified
        self.assertEqual(compute_bonbast_symbol_price("USDTMN", "usd1", stale_bb_payload), 71200.0)
        self.assertEqual(compute_bonbast_symbol_price("GERAM18", "gol18", stale_bb_payload), 4560000.0)
        self.assertEqual(compute_bonbast_symbol_price("GERAM24", "gol18", stale_bb_payload), 6080000)
        self.assertEqual(compute_bonbast_symbol_price("IQDTMN", "iqd1", stale_bb_payload), 54.0)

        # 2. Mock httpx client for resolve_direct_bonbast_bulk -> records freshness and returns full dict
        html_resp = MagicMock()
        html_resp.status_code = 200
        html_resp.text = "var param: 'test_token_123';"
        html_resp.cookies = {"st_bb": "1"}

        json_resp = MagicMock()
        json_resp.status_code = 200
        json_resp.json.return_value = stale_bb_payload

        fake_client = MagicMock()
        fake_client.get = AsyncMock(return_value=html_resp)
        fake_client.post = AsyncMock(return_value=json_resp)

        fake_now_epoch = datetime(2026, 12, 2, 9, 43, 20, tzinfo=timezone.utc).timestamp()
        with patch("app.markets.iran.time.time", return_value=fake_now_epoch), \
             patch.object(iran_mod, "IRAN_BRIDGE_URL", ""), \
             patch.object(iran_mod, "IRAN_BRIDGE_TOKEN", ""):
            bulk = await resolve_direct_bonbast_bulk(fake_client)
            self.assertEqual(bulk, stale_bb_payload)
            self.assertEqual(IRAN_MARKET_CACHE.get("bonbast_age"), 2000.0)
            self.assertEqual(IRAN_MARKET_CACHE.get("__bonbast_age__"), 2000.0)

            # Clear per-symbol cache so fetch_iran computes price from bulk payload
            traces = []
            price = await fetch_iran(
                fake_client,
                "iran_market",
                "USD_TMN",
                AsyncMock(return_value=None),
                traces,
                collect_all_traces=False,
            )

        self.assertEqual(price, 71200.0)
        self.assertEqual(len(traces), 1)
        self.assertEqual(traces[0]["parsed_price"], 71200.0)
        self.assertEqual(traces[0]["state"], "LIVE")
        self.assertTrue(traces[0]["success"])


if __name__ == "__main__":
    unittest.main()
