#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Unit tests for condition-distinct, sentence-free, note-first notifications
and shortened Persian/English symbol names across backend checker dispatch.
"""

import sys
import time
import types
import unittest
from datetime import datetime, timezone
from unittest.mock import AsyncMock, MagicMock, patch

for _mod in (
    "httpx",
    "pydantic",
    "apscheduler",
    "apscheduler.schedulers",
    "apscheduler.schedulers.asyncio",
    "firebase_admin",
    "firebase_admin.credentials",
    "firebase_admin.messaging",
    "firebase_admin.exceptions",
):
    if _mod not in sys.modules:
        try:
            __import__(_mod)
        except ImportError:
            _m = MagicMock()
            if _mod == "pydantic":
                class BaseModel:
                    pass
                _m.BaseModel = BaseModel
                _m.Field = lambda *a, **kw: kw.get("default", None)
            sys.modules[_mod] = _m

if "fastapi" not in sys.modules:
    try:
        __import__("fastapi")
    except ImportError:
        _fa = types.ModuleType("fastapi")
        _fa.__path__ = []
        class _HTTPException(Exception):
            def __init__(self, status_code=500, detail="", **kwargs):
                super().__init__(detail)
                self.status_code = status_code
                self.detail = detail
        _fa.HTTPException = _HTTPException
        _fa.APIRouter = MagicMock
        _fa.FastAPI = MagicMock
        _fa.Request = MagicMock
        _fa.Response = MagicMock
        _fa.Header = MagicMock()
        _fa.Depends = MagicMock()
        _fa.Query = lambda default=None, **kw: default
        sys.modules["fastapi"] = _fa
        _resp = types.ModuleType("fastapi.responses")
        _resp.JSONResponse = MagicMock
        _resp.HTMLResponse = MagicMock
        _resp.Response = MagicMock
        sys.modules["fastapi.responses"] = _resp

import app.state as state
import app.storage as storage
from app.engine import checker
from app.models import Alert


class TestNotificationRedesign(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self._orig_alerts = list(storage.ALERTS_DB)
        self._orig_profiles = dict(storage.USER_PROFILES_DB)
        self._orig_cache = dict(state.PRICE_CACHE)
        self._orig_http_client = state.http_client
        state.http_client = AsyncMock()
        storage.ALERTS_DB.clear()
        storage.USER_PROFILES_DB.clear()
        state.PRICE_CACHE.clear()
        self._disk_patch = patch(
            "app.engine.checker.save_alerts_to_disk_async",
            new_callable=AsyncMock,
        )
        self._disk_patch.start()

    def tearDown(self):
        try:
            self._disk_patch.stop()
        except Exception:
            pass
        storage.ALERTS_DB.clear()
        storage.ALERTS_DB.extend(self._orig_alerts)
        storage.USER_PROFILES_DB.clear()
        storage.USER_PROFILES_DB.update(self._orig_profiles)
        state.PRICE_CACHE.clear()
        state.PRICE_CACHE.update(self._orig_cache)
        state.http_client = self._orig_http_client

    async def test_absolute_price_change_shows_signed_delta_no_percent_and_note_first(self):
        alert = Alert(
            id="redesign_abs_1",
            user_id="u_redesign",
            exchange="binance",
            symbol="BTCUSDT",
            target_price=60500.0,
            condition="ABOVE",
            condition_type="absolutePriceChange",
            direction="above",
            delta_absolute=500.0,
            base_price=60000.0,
            counter_currency="USDT",
            trigger_mode="oneShot",
            is_active=True,
            language="en",
            note="Take partial profit",
            check_interval_seconds=0,
            last_checked_at=0.0,
        )
        tr = {
            "source": "binance",
            "success": True,
            "parsed_price": 60500.0,
            "asOf": int(time.time()),
            "state": "LIVE",
            "currency": "USDT",
        }
        push = AsyncMock()
        with patch.object(checker, "enqueue_alert_push", push), \
             patch.object(checker, "get_category_cache_ttl", return_value=0.0), \
             patch.object(checker, "fetch_price_with_trace", new=AsyncMock(return_value=(60500.0, [tr]))):
            await checker.evaluate_ready_alerts(None, [alert], time.time())

        self.assertEqual(push.await_count, 1)
        _a, title, body, data = push.await_args.args[:4]
        self.assertEqual(title, "🟢 BTC/USDT +$500.00 $60,500.00 ▲")
        self.assertNotIn("%", title)
        lines = body.split("\n")
        self.assertEqual(lines[0], "📝 Take partial profit")
        self.assertIn("📏 Step: $500.00", lines[1])
        self.assertIn("📊 Prev: $60,000.00", lines[1])
        self.assertEqual(lines[2], "🏛️ Binance")
        self.assertEqual(data["condition_type"], "absolutePriceChange")
        self.assertEqual(data["delta_absolute"], "500")
        self.assertEqual(data["previous_price"], "60000")

    async def test_percent_change_retains_percent_and_note_first_in_persian(self):
        alert = Alert(
            id="redesign_pct_1",
            user_id="u_redesign",
            exchange="binance",
            symbol="ETHUSDT",
            target_price=0.0,
            condition="ABOVE",
            condition_type="percentChange",
            direction="above",
            percent=3.0,
            base_price=3000.0,
            counter_currency="USDT",
            trigger_mode="oneShot",
            is_active=True,
            language="fa",
            note="سیو سود",
            check_interval_seconds=0,
            last_checked_at=0.0,
        )
        tr = {
            "source": "binance",
            "success": True,
            "parsed_price": 3090.0,
            "asOf": int(time.time()),
            "state": "LIVE",
            "currency": "USDT",
        }
        push = AsyncMock()
        with patch.object(checker, "enqueue_alert_push", push), \
             patch.object(checker, "get_category_cache_ttl", return_value=0.0), \
             patch.object(checker, "fetch_price_with_trace", new=AsyncMock(return_value=(3090.0, [tr]))):
            await checker.evaluate_ready_alerts(None, [alert], time.time())

        self.assertEqual(push.await_count, 1)
        _a, title, body, data = push.await_args.args[:4]
        self.assertEqual(title, "🟢 ETH/USDT +3.00% $3,090.00 ▲")
        lines = body.split("\n")
        self.assertEqual(lines[0], "📝 سیو سود")
        self.assertEqual(lines[1], "🎯 هدف: 3% · 📊 قبلی: $3,000.00")
        self.assertEqual(lines[2], "🏛️ Binance")
        self.assertEqual(data["condition_type"], "percentChange")
        self.assertEqual(data["percent"], "3")

    async def test_price_threshold_omits_percent_and_verbose_sentences(self):
        alert = Alert(
            id="redesign_thresh_1",
            user_id="u_redesign",
            exchange="binance",
            symbol="BTCUSDT",
            target_price=70000.0,
            condition="ABOVE",
            condition_type="priceThreshold",
            direction="above",
            last_eval_price=68000.0,
            counter_currency="USDT",
            trigger_mode="oneShot",
            is_active=True,
            language="fa",
            check_interval_seconds=0,
            last_checked_at=0.0,
        )
        tr = {
            "source": "binance",
            "success": True,
            "parsed_price": 70500.0,
            "asOf": int(time.time()),
            "state": "LIVE",
            "currency": "USDT",
        }
        push = AsyncMock()
        with patch.object(checker, "enqueue_alert_push", push), \
             patch.object(checker, "get_category_cache_ttl", return_value=0.0), \
             patch.object(checker, "fetch_price_with_trace", new=AsyncMock(return_value=(70500.0, [tr]))):
            await checker.evaluate_ready_alerts(None, [alert], time.time())

        self.assertEqual(push.await_count, 1)
        _a, title, body, _data = push.await_args.args[:4]
        self.assertEqual(title, "🟢 BTC/USDT $70,500.00 ▲")
        self.assertNotIn("%", title + body)
        self.assertNotIn("عبور", body)
        self.assertEqual(body, "🎯 هدف: $70,000.00 · 📊 قبلی: $68,000.00\n🏛️ Binance")

    async def test_iran_bourse_queue_and_volume_formats_with_short_ticker_and_note_first(self):
        tr_queue = {
            "source": "tsetmc-gateway",
            "success": True,
            "parsed_price": 4210.0,
            "asOf": int(time.time()),
            "state": "LIVE",
            "alert_eligible": True,
            "traded_today": True,
            "ticker": "فولاد",
            "name": "فولاد مبارکه اصفهان",
            "prev_close": 4090.0,
            "currency": "IRR",
            "queue": "buy",
            "upper_limit": 4210,
            "lower_limit": 3970,
            "best_bid": {"price": 4210, "volume": 3_000_000, "orders": 12},
            "best_ask": None,
            "volume": 5_000_000,
        }
        q_alert = Alert(
            id="redesign_q_1",
            user_id="u_redesign",
            exchange="tsetmc",
            symbol="46348559193224090",
            market_symbol="فولاد",
            condition="ABOVE",
            condition_type="queueBuy",
            target_price=0.0,
            trigger_mode="oneShot",
            is_active=True,
            language="fa",
            note="ورود پله اول",
            last_checked_at=0.0,
        )
        push = AsyncMock()
        with patch.object(checker, "enqueue_alert_push", push), \
             patch.object(checker, "get_category_cache_ttl", return_value=0.0), \
             patch.object(checker, "fetch_price_with_trace", new=AsyncMock(return_value=(4210.0, [tr_queue]))):
            await checker.evaluate_ready_alerts(None, [q_alert], time.time())

        _a, q_title, q_body, _data = push.await_args.args[:4]
        self.assertTrue(q_title.startswith("🟢 فولاد ·"))
        self.assertIn("صف خرید", q_title)
        self.assertNotIn("%", q_title)
        q_lines = q_body.split("\n")
        self.assertEqual(q_lines[0], "📝 ورود پله اول")
        self.assertIn("📦 صف:", q_lines[1])
        self.assertEqual(q_lines[-1], "🏛️ بورس ایران")

        state.PRICE_CACHE.clear()
        tr_vol = {
            **tr_queue,
            "queue": None,
            "best_ask": {"price": 4110, "volume": 1000, "orders": 1},
            "volume": 12_500_000,
        }
        v_alert = Alert(
            id="redesign_vol_1",
            user_id="u_redesign",
            exchange="tsetmc",
            symbol="46348559193224090",
            market_symbol="فولاد",
            condition="ABOVE",
            condition_type="volumeAbove",
            target_price=10_000_000.0,
            trigger_mode="oneShot",
            is_active=True,
            language="fa",
            last_checked_at=0.0,
        )
        push.reset_mock()
        with patch.object(checker, "enqueue_alert_push", push), \
             patch.object(checker, "get_category_cache_ttl", return_value=0.0), \
             patch.object(checker, "fetch_price_with_trace", new=AsyncMock(return_value=(4210.0, [tr_vol]))):
            await checker.evaluate_ready_alerts(None, [v_alert], time.time())

        _a, v_title, v_body, _data = push.await_args.args[:4]
        self.assertTrue(v_title.startswith("📊 فولاد ·"))
        self.assertNotIn("%", v_title)
        self.assertIn("🎯 هدف:", v_body)

    def test_shorten_push_symbol_strips_long_persian_descriptors(self):
        self.assertEqual(
            checker._shorten_push_symbol("دلار آمریکا (اسکناس بازار آزاد)"),
            "دلار آمریکا",
        )
        self.assertEqual(
            checker._shorten_push_symbol("طلای ۱۸ عیار (هر گرم)"),
            "طلای ۱۸ عیار",
        )
        self.assertEqual(
            checker._shorten_push_symbol("سکه تمام بهار آزادی (طرح قدیم)"),
            "سکه بهار آزادی",
        )
        self.assertEqual(
            checker._shorten_push_symbol("فولاد مبارکه اصفهان", ticker="فولاد", category="iran_bourse"),
            "فولاد",
        )

    async def test_macro_new_release_and_threshold_are_sentence_free_and_note_first(self):
        cpi_alert = Alert(
            id="redesign_macro_rel",
            user_id="u_redesign",
            exchange="global_stocks",
            symbol="CPI",
            condition="NEW_RELEASE",
            condition_type="newRelease",
            alert_nature="macro",
            check_interval_seconds=86400,
            created_at=datetime.now(timezone.utc).isoformat(),
            last_macro_release_date="2026-09-01",
            last_macro_value=310.2,
            last_eval_price=310.2,
            last_eval_asof=1700000000,
            language="fa",
            note="گزارش تورم آمریکا",
        )
        storage.ALERTS_DB.append(cpi_alert)
        cpi_trace = {
            "parsed_price": 312.5,
            "asOf": 1700086400,
            "date": "2026-10-01",
            "source": "FRED",
            "currency": "pts",
            "success": True,
        }
        push = AsyncMock()
        with patch.object(checker, "enqueue_alert_push", push), \
             patch.object(checker, "fetch_price_with_trace", new=AsyncMock(return_value=(312.5, [cpi_trace]))):
            await checker.check_macro_alerts_job()

        self.assertEqual(push.await_count, 1)
        _a, title, body, payload = push.await_args.args[:4]
        self.assertEqual(title, "📊 CPI · 312.5 pts ▲")
        self.assertNotIn("مقدار جدید منتشر شد", title + body)
        lines = body.split("\n")
        self.assertEqual(lines[0], "📝 گزارش تورم آمریکا")
        self.assertEqual(lines[1], "📊 قبلی: 310.2 pts · 📅 2026-10-01")
        self.assertEqual(lines[2], "🏛️ FRED")
        self.assertEqual(payload["condition_type"], "newRelease")

        storage.ALERTS_DB.clear()
        yield_alert = Alert(
            id="redesign_macro_thr",
            user_id="u_redesign",
            exchange="global_stocks",
            symbol="US10Y",
            target_price=4.5,
            condition="ABOVE",
            condition_type="thresholdCross",
            alert_nature="macro",
            created_at=datetime.now(timezone.utc).isoformat(),
            last_eval_price=4.3,
            last_macro_value=4.3,
            language="en",
            note="Bond breakout",
        )
        storage.ALERTS_DB.append(yield_alert)
        yield_trace = {
            "parsed_price": 4.55,
            "asOf": int(time.time()),
            "date": "2026-10-09",
            "source": "FRED",
            "currency": "%",
            "success": True,
        }
        push.reset_mock()
        with patch.object(checker, "enqueue_alert_push", push), \
             patch.object(checker, "fetch_price_with_trace", new=AsyncMock(return_value=(4.55, [yield_trace]))):
            await checker.check_macro_alerts_job()

        self.assertEqual(push.await_count, 1)
        _a, y_title, y_body, y_payload = push.await_args.args[:4]
        self.assertEqual(y_title, "📊 US10Y · 4.55% ▲")
        self.assertNotIn("عبور از آستانه", y_title + y_body)
        y_lines = y_body.split("\n")
        self.assertEqual(y_lines[0], "📝 Bond breakout")
        self.assertIn("🎯 Target: 4.5%", y_lines[1])
        self.assertIn("📊 Prev: 4.3%", y_lines[1])
        self.assertEqual(y_payload["target_value"], "4.5")


if __name__ == "__main__":
    unittest.main()
