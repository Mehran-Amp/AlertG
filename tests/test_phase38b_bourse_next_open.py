"""Phase 38b tests: `next_open_fa` in `get_symbol_market_detail` for `iran_bourse` (TSETMC).

Verifies that:
1. When `iran_bourse` is closed and `IRAN_MARKET_CACHE['__markets_status__']` has a fresh
   (<= 900s) entry with a future `tse.next_open`, `next_open_fa` formats as
   `جلسه بعدی: <روز هفته فارسی> ساعت <HH:MM فارسی>` (no Jalali date), with zero network calls.
2. When the cache entry is older than 900 seconds, it falls back to
   `جلسه بعدی: ساعت ۰۸:۳۰ روز کاری بعد`.
3. When the cache is empty, malformed, unparseable, or `next_open` is in the past/equal to `now`,
   it falls back to `جلسه بعدی: ساعت ۰۸:۳۰ روز کاری بعد`.
4. When `iran_bourse` is open, `next_open_fa` stays `جلسه معاملاتی فعال است` regardless of cache.
5. Pin test: `iran_market`, `global_stocks`, and `crypto` outputs are unaffected by
   `IRAN_MARKET_CACHE['__markets_status__']`.
"""

import time
import unittest
from datetime import datetime, timezone
from unittest.mock import patch

import app.config as config
from app.engine.calendar import TEHRAN_TZ, get_symbol_market_detail
from app.state import IRAN_MARKET_CACHE

FALLBACK_NEXT_OPEN_FA = "جلسه بعدی: ساعت ۰۸:۳۰ روز کاری بعد"
ACTIVE_NEXT_OPEN_FA = "جلسه معاملاتی فعال است"
AYAR_INSCODE = "34144395039913458"


class TestPhase38bBourseNextOpen(unittest.TestCase):
    def setUp(self):
        self._saved_markets_status = IRAN_MARKET_CACHE.get("__markets_status__")
        IRAN_MARKET_CACHE.pop("__markets_status__", None)

    def tearDown(self):
        if self._saved_markets_status is None:
            IRAN_MARKET_CACHE.pop("__markets_status__", None)
        else:
            IRAN_MARKET_CACHE["__markets_status__"] = self._saved_markets_status

    def _put_tse_next_open(self, next_open_value, age_seconds: float = 0.0):
        IRAN_MARKET_CACHE["__markets_status__"] = (
            0.0,
            time.time() - age_seconds,
            {"tse": {"status": "closed", "next_open": next_open_value}},
        )

    def test_fresh_cache_future_next_open_formats_persian_weekday_and_time(self):
        # Thursday 2026-11-19 14:00 IRST (weekend -> bourse closed)
        now_thursday = datetime(2026, 11, 19, 14, 0, tzinfo=TEHRAN_TZ)
        # Next open: Saturday 2026-11-21 09:00 IRST
        self._put_tse_next_open("2026-11-21T09:00:00+03:30", age_seconds=30.0)

        with patch.object(config, "IRAN_BOURSE_ENABLED", False):
            detail = get_symbol_market_detail("tsetmc", AYAR_INSCODE, now_dt=now_thursday)

        self.assertFalse(detail["is_open"])
        self.assertEqual(detail["state"], "CLOSED")
        self.assertEqual(detail["status"], "closed")
        self.assertEqual(detail["status_fa"], "بسته")
        self.assertEqual(detail["state_fa"], "بسته")
        self.assertEqual(detail["next_open_fa"], "جلسه بعدی: شنبه ساعت ۰۹:۰۰")

    def test_fresh_cache_converts_utc_iso_and_all_weekday_names(self):
        # Sunday 2026-11-22 19:30 IRST (after close -> bourse closed)
        now_sunday = datetime(2026, 11, 22, 19, 30, tzinfo=TEHRAN_TZ)
        cases = [
            # Monday 2026-11-23 09:00 IRST == 05:30Z
            ("2026-11-23T05:30:00Z", "جلسه بعدی: دوشنبه ساعت ۰۹:۰۰"),
            # Tuesday 2026-11-24 08:45 IRST
            ("2026-11-24T08:45:00+03:30", "جلسه بعدی: سه‌شنبه ساعت ۰۸:۴۵"),
            # Wednesday 2026-11-25 09:00 IRST
            ("2026-11-25T09:00:00+03:30", "جلسه بعدی: چهارشنبه ساعت ۰۹:۰۰"),
            # Sunday 2026-11-29 09:00 IRST
            ("2026-11-29T09:00:00+03:30", "جلسه بعدی: یکشنبه ساعت ۰۹:۰۰"),
        ]
        with patch.object(config, "IRAN_BOURSE_ENABLED", False):
            for iso_val, expected_fa in cases:
                self._put_tse_next_open(iso_val, age_seconds=5.0)
                detail = get_symbol_market_detail("tsetmc", AYAR_INSCODE, now_dt=now_sunday)
                self.assertEqual(detail["next_open_fa"], expected_fa, f"Failed for {iso_val}")

    def test_stale_cache_older_than_900s_uses_fallback(self):
        now_thursday = datetime(2026, 11, 19, 14, 0, tzinfo=TEHRAN_TZ)
        self._put_tse_next_open("2026-11-21T09:00:00+03:30", age_seconds=905.0)

        with patch.object(config, "IRAN_BOURSE_ENABLED", False):
            detail = get_symbol_market_detail("tsetmc", AYAR_INSCODE, now_dt=now_thursday)

        self.assertFalse(detail["is_open"])
        self.assertEqual(detail["next_open_fa"], FALLBACK_NEXT_OPEN_FA)

    def test_fresh_cache_at_890s_still_valid(self):
        now_thursday = datetime(2026, 11, 19, 14, 0, tzinfo=TEHRAN_TZ)
        self._put_tse_next_open("2026-11-21T09:00:00+03:30", age_seconds=890.0)

        with patch.object(config, "IRAN_BOURSE_ENABLED", False):
            detail = get_symbol_market_detail("tsetmc", AYAR_INSCODE, now_dt=now_thursday)

        self.assertEqual(detail["next_open_fa"], "جلسه بعدی: شنبه ساعت ۰۹:۰۰")

    def test_empty_malformed_unparseable_and_past_cache_use_fallback(self):
        now_thursday = datetime(2026, 11, 19, 14, 0, tzinfo=TEHRAN_TZ)

        bad_entries = [
            None,  # empty cache
            "not-a-tuple",
            (0.0, time.time()),  # missing markets dict
            (0.0, "bad-ts", {"tse": {"next_open": "2026-11-21T09:00:00+03:30"}}),
            (0.0, float("nan"), {"tse": {"next_open": "2026-11-21T09:00:00+03:30"}}),
            (0.0, time.time(), "not-a-dict"),
            (0.0, time.time(), {}),  # no 'tse' key
            (0.0, time.time(), {"tse": None}),
            (0.0, time.time(), {"tse": {"next_open": None}}),
            (0.0, time.time(), {"tse": {"next_open": ""}}),
            (0.0, time.time(), {"tse": {"next_open": "not-an-iso-date"}}),
            (0.0, time.time(), {"tse": {"next_open": "2026-11-21"}}),  # date without time
            # Strictly in the past relative to now_thursday
            (0.0, time.time(), {"tse": {"next_open": "2026-11-18T09:00:00+03:30"}}),
            # Equal to now_thursday (not strictly in the future)
            (0.0, time.time(), {"tse": {"next_open": "2026-11-19T14:00:00+03:30"}}),
        ]

        with patch.object(config, "IRAN_BOURSE_ENABLED", False):
            for entry in bad_entries:
                if entry is None:
                    IRAN_MARKET_CACHE.pop("__markets_status__", None)
                else:
                    IRAN_MARKET_CACHE["__markets_status__"] = entry
                detail = get_symbol_market_detail("tsetmc", AYAR_INSCODE, now_dt=now_thursday)
                self.assertEqual(
                    detail["next_open_fa"],
                    FALLBACK_NEXT_OPEN_FA,
                    f"Expected fallback for cache entry: {entry!r}",
                )

    def test_open_market_keeps_active_session_label_even_when_cache_populated(self):
        # Saturday 2026-11-21 10:00 IRST (core session open)
        now_sat_open = datetime(2026, 11, 21, 10, 0, tzinfo=TEHRAN_TZ)
        self._put_tse_next_open("2026-11-22T09:00:00+03:30", age_seconds=5.0)

        with patch.object(config, "IRAN_BOURSE_ENABLED", False):
            detail = get_symbol_market_detail("tsetmc", AYAR_INSCODE, now_dt=now_sat_open)

        self.assertTrue(detail["is_open"])
        self.assertEqual(detail["state"], "OPEN")
        self.assertEqual(detail["next_open_fa"], ACTIVE_NEXT_OPEN_FA)

    def test_stale_afternoon_closed_uses_cached_next_open_without_altering_state(self):
        # Saturday 2026-11-21 15:00 IRST with enabled=True and silent feed -> CLOSED
        now_sat_afternoon = datetime(2026, 11, 21, 15, 0, tzinfo=TEHRAN_TZ)
        self._put_tse_next_open("2026-11-22T09:00:00+03:30", age_seconds=10.0)

        with patch.object(config, "IRAN_BOURSE_ENABLED", True), patch(
            "app.markets.iran_bourse.session.feed_health",
            return_value=(True, 600.0),
        ):
            detail = get_symbol_market_detail("tsetmc", AYAR_INSCODE, now_dt=now_sat_afternoon)

        self.assertFalse(detail["is_open"])
        self.assertEqual(detail["state"], "CLOSED")
        self.assertEqual(detail["status_fa"], "بسته")
        self.assertEqual(detail["next_open_fa"], "جلسه بعدی: یکشنبه ساعت ۰۹:۰۰")

    def test_pin_other_markets_unchanged_when_markets_status_cached(self):
        now_utc = datetime(2026, 11, 19, 10, 30, tzinfo=timezone.utc)  # Thu 14:00 IRST

        with patch.object(config, "IRAN_BOURSE_ENABLED", False):
            IRAN_MARKET_CACHE.pop("__markets_status__", None)
            baseline_iran_fx = get_symbol_market_detail("iran_market", "USD_TMN", now_dt=now_utc)
            baseline_iran_tse = get_symbol_market_detail("iran_market", "FOOLAD", now_dt=now_utc)
            baseline_global = get_symbol_market_detail("global_stocks", "AAPL", now_dt=now_utc)
            baseline_crypto = get_symbol_market_detail("binance", "BTCUSDT", now_dt=now_utc)

            self._put_tse_next_open("2026-11-21T09:00:00+03:30", age_seconds=10.0)
            after_iran_fx = get_symbol_market_detail("iran_market", "USD_TMN", now_dt=now_utc)
            after_iran_tse = get_symbol_market_detail("iran_market", "FOOLAD", now_dt=now_utc)
            after_global = get_symbol_market_detail("global_stocks", "AAPL", now_dt=now_utc)
            after_crypto = get_symbol_market_detail("binance", "BTCUSDT", now_dt=now_utc)

        self.assertEqual(after_iran_fx, baseline_iran_fx)
        self.assertEqual(after_iran_tse, baseline_iran_tse)
        self.assertEqual(after_global, baseline_global)
        self.assertEqual(after_crypto, baseline_crypto)


if __name__ == "__main__":
    unittest.main()
