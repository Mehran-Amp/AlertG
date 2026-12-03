"""Verifies dynamic, DST-aware next_open_fa calculation for global markets (US stocks, Forex, Commodities)."""

import sys
import types
import unittest
from datetime import datetime

for _mod_name in ("httpx", "apscheduler", "apscheduler.schedulers", "apscheduler.schedulers.asyncio"):
    if _mod_name not in sys.modules:
        try:
            __import__(_mod_name)
        except ModuleNotFoundError:
            _stub = types.ModuleType(_mod_name)
            if _mod_name == "httpx":
                _stub.AsyncClient = object
            elif _mod_name.endswith(".asyncio"):
                _stub.AsyncIOScheduler = object
            sys.modules[_mod_name] = _stub

from app.engine.calendar import NY_TZ, get_symbol_market_detail


class TestGlobalMarketNextOpen(unittest.TestCase):
    def test_us_stocks_next_open_weekday_and_dst(self):
        # Winter (EST, UTC-5): Tuesday 17:00 ET (after close) -> Wednesday 09:30 ET == Wednesday 18:00 Tehran
        tue_after_est = datetime(2026, 12, 1, 17, 0, tzinfo=NY_TZ)
        d1 = get_symbol_market_detail("global_stocks", "AAPL", now_dt=tue_after_est)
        self.assertFalse(d1["is_open"])
        self.assertEqual(d1["next_open_fa"], "جلسه بعدی: چهارشنبه ساعت ۱۸:۰۰ به وقت ایران")

        # Winter (EST, UTC-5): Wednesday 08:00 ET (pre-market) -> same-day Wednesday 09:30 ET == Wednesday 18:00 Tehran
        wed_pre_est = datetime(2026, 12, 2, 8, 0, tzinfo=NY_TZ)
        d2 = get_symbol_market_detail("global_stocks", "AAPL", now_dt=wed_pre_est)
        self.assertFalse(d2["is_open"])
        self.assertEqual(d2["next_open_fa"], "جلسه بعدی: چهارشنبه ساعت ۱۸:۰۰ به وقت ایران")

        # Winter (EST, UTC-5): Saturday 11:00 ET -> Monday 09:30 ET == Monday 18:00 Tehran
        sat_est = datetime(2026, 12, 5, 11, 0, tzinfo=NY_TZ)
        d3 = get_symbol_market_detail("global_stocks", "AAPL", now_dt=sat_est)
        self.assertFalse(d3["is_open"])
        self.assertEqual(d3["next_open_fa"], "جلسه بعدی: دوشنبه ساعت ۱۸:۰۰ به وقت ایران")

        # Summer (EDT, UTC-4): Saturday 2026-07-11 11:00 ET -> Monday 09:30 EDT == Monday 17:00 Tehran
        sat_edt = datetime(2026, 7, 11, 11, 0, tzinfo=NY_TZ)
        d4 = get_symbol_market_detail("global_stocks", "AAPL", now_dt=sat_edt)
        self.assertFalse(d4["is_open"])
        self.assertEqual(d4["next_open_fa"], "جلسه بعدی: دوشنبه ساعت ۱۷:۰۰ به وقت ایران")

    def test_forex_next_open_matches_exact_sunday_1700_et(self):
        # Winter (EST, UTC-5): Saturday -> Sunday 17:00 EST == Monday 01:30 Tehran
        sat_est = datetime(2026, 12, 5, 12, 0, tzinfo=NY_TZ)
        d_est = get_symbol_market_detail("forex", "EURUSD", now_dt=sat_est)
        self.assertFalse(d_est["is_open"])
        self.assertEqual(d_est["next_open_fa"], "جلسه بعدی: دوشنبه ساعت ۰۱:۳۰ به وقت ایران (17:00 ET)")

        # Summer (EDT, UTC-4): Saturday -> Sunday 17:00 EDT == Monday 00:30 Tehran
        sat_edt = datetime(2026, 7, 11, 12, 0, tzinfo=NY_TZ)
        d_edt = get_symbol_market_detail("forex", "EURUSD", now_dt=sat_edt)
        self.assertFalse(d_edt["is_open"])
        self.assertEqual(d_edt["next_open_fa"], "جلسه بعدی: دوشنبه ساعت ۰۰:۳۰ به وقت ایران (17:00 ET)")

    def test_commodity_next_open_weekend_and_daily_break(self):
        # Winter weekend (EST): Saturday -> Sunday 18:00 EST == Monday 02:30 Tehran
        sat_est = datetime(2026, 12, 5, 12, 0, tzinfo=NY_TZ)
        d_wknd = get_symbol_market_detail("commodity", "GC=F", now_dt=sat_est)
        self.assertFalse(d_wknd["is_open"])
        self.assertEqual(d_wknd["next_open_fa"], "جلسه بعدی: دوشنبه ساعت ۰۲:۳۰ به وقت ایران")

        # Winter daily maintenance break (Tuesday 17:15 EST) -> Tuesday 18:00 EST == Wednesday 02:30 Tehran
        tue_break = datetime(2026, 12, 1, 17, 15, tzinfo=NY_TZ)
        d_break = get_symbol_market_detail("commodity", "GC=F", now_dt=tue_break)
        self.assertFalse(d_break["is_open"])
        self.assertEqual(d_break["state"], "DAILY_BREAK")
        self.assertEqual(d_break["next_open_fa"], "جلسه بعدی: چهارشنبه ساعت ۰۲:۳۰ به وقت ایران")


if __name__ == "__main__":
    unittest.main()
