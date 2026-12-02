# -*- coding: utf-8 -*-
"""Phase 38a: get_symbol_market_detail iran_bourse branch uses feed_health() when IRAN_BOURSE_ENABLED is on."""
import sys
import types
import unittest
from datetime import datetime, timezone, timedelta
from unittest.mock import patch

# Lightweight stubs if optional runtime packages (httpx / apscheduler) are absent in minimal test runners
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

import app.config as cfg
from app.engine import calendar as cal

TEH = timezone(timedelta(hours=3, minutes=30))


def teh(y: int, m: int, d: int, hh: int, mm: int) -> datetime:
    return datetime(y, m, d, hh, mm, tzinfo=TEH)


# 2026-11-17 is a Tuesday; 2026-11-13 is a Friday
TUE = (2026, 11, 17)
FRI = (2026, 11, 13)
BOURSE_INS_CODE = "34144395039913458"


class TestPhase38aBourseMarketDetail(unittest.TestCase):
    def test_tuesday_1000_fresh_feed_active_seq_is_open(self):
        """Tuesday 10:00 Tehran with fresh=True and seq_age=5 -> is_open=True, state=OPEN."""
        t = teh(*TUE, 10, 0)
        with patch.object(cfg, "IRAN_BOURSE_ENABLED", True), \
             patch("app.markets.iran_bourse.session.feed_health", return_value=(True, 5.0)):
            detail = cal.get_symbol_market_detail("tsetmc", BOURSE_INS_CODE, now_dt=t)
        self.assertTrue(detail["is_open"])
        self.assertEqual(detail["state"], "OPEN")
        self.assertEqual(detail["status"], "open")
        self.assertEqual(detail["status_fa"], "باز")
        self.assertEqual(detail["state_fa"], "باز")

    def test_tuesday_1400_quiet_seq_600_is_closed(self):
        """Tuesday 14:00 Tehran with seq_age=600 -> is_open=False, state=CLOSED."""
        t = teh(*TUE, 14, 0)
        with patch.object(cfg, "IRAN_BOURSE_ENABLED", True), \
             patch("app.markets.iran_bourse.session.feed_health", return_value=(True, 600.0)):
            detail = cal.get_symbol_market_detail("tsetmc", BOURSE_INS_CODE, now_dt=t)
        self.assertFalse(detail["is_open"])
        self.assertEqual(detail["state"], "CLOSED")
        self.assertEqual(detail["status"], "closed")
        self.assertEqual(detail["status_fa"], "بسته")
        self.assertEqual(detail["state_fa"], "بسته")

    def test_tuesday_1000_stale_feed_is_false_and_stale(self):
        """Tuesday 10:00 Tehran with fresh=False -> is_open=False, state=STALE, status_fa='قدیمی'."""
        t = teh(*TUE, 10, 0)
        with patch.object(cfg, "IRAN_BOURSE_ENABLED", True), \
             patch("app.markets.iran_bourse.session.feed_health", return_value=(False, 5.0)):
            detail = cal.get_symbol_market_detail("tsetmc", BOURSE_INS_CODE, now_dt=t)
        self.assertFalse(detail["is_open"])
        self.assertEqual(detail["state"], "STALE")
        self.assertEqual(detail["status"], "closed")
        self.assertEqual(detail["status_fa"], "قدیمی")
        self.assertEqual(detail["state_fa"], "قدیمی")

    def test_friday_is_closed(self):
        """Friday 10:00 Tehran -> is_open=False, state=CLOSED even if feed is fresh."""
        t = teh(*FRI, 10, 0)
        with patch.object(cfg, "IRAN_BOURSE_ENABLED", True), \
             patch("app.markets.iran_bourse.session.feed_health", return_value=(True, 5.0)):
            detail = cal.get_symbol_market_detail("tsetmc", BOURSE_INS_CODE, now_dt=t)
        self.assertFalse(detail["is_open"])
        self.assertEqual(detail["state"], "CLOSED")
        self.assertEqual(detail["status"], "closed")
        self.assertEqual(detail["status_fa"], "بسته")

    def test_iran_bourse_disabled_uses_legacy_schedule_only(self):
        """IRAN_BOURSE_ENABLED=0/False -> schedule-only behavior (ignores quiet/stale feed)."""
        t_open = teh(*TUE, 14, 0)
        t_closed = teh(*FRI, 10, 0)
        with patch.object(cfg, "IRAN_BOURSE_ENABLED", False), \
             patch("app.markets.iran_bourse.session.feed_health", return_value=(False, 999.0)) as mock_fh:
            detail_open = cal.get_symbol_market_detail("tsetmc", BOURSE_INS_CODE, now_dt=t_open)
            detail_closed = cal.get_symbol_market_detail("tsetmc", BOURSE_INS_CODE, now_dt=t_closed)
            mock_fh.assert_not_called()

        self.assertTrue(detail_open["is_open"])
        self.assertEqual(detail_open["state"], "OPEN")
        self.assertEqual(detail_open["status_fa"], "باز")

        self.assertFalse(detail_closed["is_open"])
        self.assertEqual(detail_closed["state"], "CLOSED")
        self.assertEqual(detail_closed["status_fa"], "بسته")

    def test_feed_health_exception_falls_back_to_schedule(self):
        """Any exception inside feed_health() -> fresh=seq_age=None -> schedule-only fallback."""
        t = teh(*TUE, 10, 0)
        with patch.object(cfg, "IRAN_BOURSE_ENABLED", True), \
             patch("app.markets.iran_bourse.session.feed_health", side_effect=RuntimeError("boom")):
            detail = cal.get_symbol_market_detail("tsetmc", BOURSE_INS_CODE, now_dt=t)
        self.assertTrue(detail["is_open"])
        self.assertEqual(detail["state"], "OPEN")

    def test_pin_other_markets_unchanged(self):
        """Pin test: iran_market, global_stocks, and crypto outputs are identical regardless of Bourse feed state."""
        t_tue = teh(*TUE, 14, 0)
        t_us_open = datetime(2026, 11, 17, 15, 30, tzinfo=timezone.utc)  # Tuesday 10:30 ET

        expected_crypto = {
            "symbol": "BTCUSDT",
            "category": "crypto",
            "category_fa": "رمزارز",
            "is_open": True,
            "status": "open",
            "status_fa": "باز",
            "state": "OPEN",
            "state_fa": "باز",
            "schedule": "24/7/365 Non-stop",
            "schedule_fa": "۲۴ ساعته و بدون تعطیلی (۷ روز هفته)",
            "next_open_fa": "بازار هم‌اکنون فعال و باز است",
            "source": "Binance / Global Crypto",
            "delay": "بلادرنگ (Real-Time)",
        }
        expected_iran_market = {
            "symbol": "USD_TMN",
            "category": "iran_market",
            "category_fa": "طلا، سکه و ارز آزاد تهران",
            "is_open": True,
            "status": "open",
            "status_fa": "باز",
            "state": "OPEN",
            "state_fa": "باز",
            "schedule": "24/7 Free Market",
            "schedule_fa": "بازار آزاد تهران (بروزرسانی مستمر)",
            "next_open_fa": "بازار فعال است",
            "source": "Bonbast (bonbast.com)",
            "delay": "بلادرنگ (Real-Time)",
        }
        expected_global_stocks = {
            "symbol": "AAPL",
            "category": "stock",
            "category_fa": "سهام بین‌المللی",
            "is_open": True,
            "status": "open",
            "status_fa": "باز",
            "state": "REGULAR",
            "state_fa": "باز",
            "schedule": "Monday-Friday 09:30-16:00 ET",
            "schedule_fa": "دوشنبه تا جمعه ۰۹:۳۰ تا ۱۶:۰۰ به وقت نیویورک (۱۸:۰۰ تا ۰۰:۳۰ به وقت ایران)",
            "next_open_fa": "جلسه معاملاتی فعال است",
            "source": "Yahoo Finance / Finnhub",
            "delay": "تأخیر ۱۵ دقیقه (15m Delayed)",
        }

        for enabled_flag, fh_ret in [(False, (True, 5.0)), (True, (False, 999.0))]:
            with patch.object(cfg, "IRAN_BOURSE_ENABLED", enabled_flag), \
                 patch("app.markets.iran_bourse.session.feed_health", return_value=fh_ret):
                self.assertEqual(
                    cal.get_symbol_market_detail("binance", "BTCUSDT", now_dt=t_tue),
                    expected_crypto,
                )
                self.assertEqual(
                    cal.get_symbol_market_detail("iran_market", "USD_TMN", now_dt=t_tue),
                    expected_iran_market,
                )
                self.assertEqual(
                    cal.get_symbol_market_detail("global_stocks", "AAPL", now_dt=t_us_open),
                    expected_global_stocks,
                )


if __name__ == "__main__":
    unittest.main()
