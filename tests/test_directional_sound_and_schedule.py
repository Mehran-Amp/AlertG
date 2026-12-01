#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Tests for dual directional Up/Down ringtones (`upper_sound` / `lower_sound`),
7-day schedule clamping, API create/sync persistence, and Telegram day/hour
interval formatting.
"""

import time
import unittest
from unittest.mock import AsyncMock, patch

import app.state as state
import app.storage as storage
from app.engine.checker import check_alerts_job
from app.models import Alert, AlertCreate
from app.notifier.telegram import format_alert_registered_telegram_msg
from app.routes.alerts import create_alert, sync_user_alerts
from app.security import _clamp_interval, _normalize_sync_item


class TestDirectionalSoundAndSchedule(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self._orig_alerts = list(storage.ALERTS_DB)
        self._orig_profiles = dict(storage.USER_PROFILES_DB)
        self._orig_cache = dict(state.PRICE_CACHE)
        self._orig_http_client = state.http_client
        state.http_client = AsyncMock()
        storage.ALERTS_DB.clear()
        state.PRICE_CACHE.clear()
        self._disk_patch_checker = patch(
            "app.engine.checker.save_alerts_to_disk_async",
            new_callable=AsyncMock,
        )
        self._disk_patch_routes = patch(
            "app.routes.alerts.save_alerts_to_disk_async",
            new_callable=AsyncMock,
        )
        self._disk_patch_checker.start()
        self._disk_patch_routes.start()

    def tearDown(self):
        for p in (self._disk_patch_checker, self._disk_patch_routes):
            try:
                p.stop()
            except Exception:
                pass
        storage.ALERTS_DB.clear()
        storage.ALERTS_DB.extend(self._orig_alerts)
        storage.USER_PROFILES_DB.clear()
        storage.USER_PROFILES_DB.update(self._orig_profiles)
        state.PRICE_CACHE.clear()
        state.PRICE_CACHE.update(self._orig_cache)
        state.http_client = self._orig_http_client

    async def test_checker_dispatches_upper_sound_on_rise_and_lower_sound_on_drop(self):
        alert = Alert(
            id="dual_sound_rule_1",
            user_id="user_dual_sound",
            exchange="binance",
            symbol="BTCUSDT",
            target_price=60500.0,
            condition="BOTHSIDES",
            condition_type="absolutePriceChange",
            direction="bothSides",
            delta_absolute=500.0,
            base_price=60000.0,
            counter_currency="USDT",
            trigger_mode="recurring",
            is_active=True,
            check_interval_seconds=0,
            sound="alarm_siren",
            upper_sound="bullish_rise",
            lower_sound="digital_pulse",
            fcm_token="valid_fcm_token_dual_sound_123456789012345678901234567890",
            last_checked_at=0.0,
        )
        storage.ALERTS_DB.append(alert)

        with patch("app.engine.checker.get_cached_price", new_callable=AsyncMock) as mock_price, \
             patch("app.engine.checker.enqueue_alert_push", new_callable=AsyncMock) as mock_push:
            # 1. Upward trigger (+500) -> must send upper_sound
            mock_price.return_value = 60500.0
            await check_alerts_job()
            self.assertEqual(mock_push.call_count, 1)
            up_payload = mock_push.call_args_list[0].args[3]
            self.assertEqual(up_payload["sound"], "bullish_rise")

            # 2. Downward trigger (-500 from rolled base 60500 -> 60000) -> must send lower_sound
            alert.last_checked_at = 0.0
            alert.last_triggered_at = time.time() - 120.0
            mock_price.return_value = 60000.0
            await check_alerts_job()
            self.assertEqual(mock_push.call_count, 2)
            down_payload = mock_push.call_args_list[1].args[3]
            self.assertEqual(down_payload["sound"], "digital_pulse")

    async def test_checker_falls_back_to_primary_sound_when_directional_sounds_unset(self):
        alert = Alert(
            id="legacy_sound_rule_1",
            user_id="user_dual_sound",
            exchange="binance",
            symbol="BTCUSDT",
            target_price=61000.0,
            condition="ABOVE",
            condition_type="priceThreshold",
            direction="above",
            base_price=60000.0,
            counter_currency="USDT",
            trigger_mode="oneShot",
            is_active=True,
            check_interval_seconds=0,
            sound="coin_chime",
            upper_sound=None,
            lower_sound=None,
            fcm_token="valid_fcm_token_dual_sound_123456789012345678901234567890",
            last_checked_at=0.0,
        )
        storage.ALERTS_DB.append(alert)

        with patch("app.engine.checker.get_cached_price", new_callable=AsyncMock) as mock_price, \
             patch("app.engine.checker.enqueue_alert_push", new_callable=AsyncMock) as mock_push:
            mock_price.return_value = 61500.0
            await check_alerts_job()
            self.assertEqual(mock_push.call_count, 1)
            payload = mock_push.call_args_list[0].args[3]
            self.assertEqual(payload["sound"], "coin_chime")

    async def test_create_alert_and_sync_persist_upper_and_lower_sounds(self):
        payload = AlertCreate(
            id="dual_api_1",
            user_id="user_dual_api",
            exchange="binance",
            symbol="ETHUSDT",
            target_price=3500.0,
            condition="BOTHSIDES",
            condition_type="percentChange",
            direction="bothSides",
            percent=2.5,
            base_price=3000.0,
            check_interval_seconds=86400 * 3,
            sound="alarm_siren",
            upper_sound="bullish_rise",
            lower_sound="bearish_drop",
            fcm_token="valid_fcm_token_dual_api_123456789012345678901234567890",
        )
        res = await create_alert(payload)
        self.assertEqual(res.id, "dual_api_1")
        self.assertEqual(res.upper_sound, "bullish_rise")
        self.assertEqual(res.lower_sound, "bearish_drop")
        stored = next(a for a in storage.ALERTS_DB if a.id == "dual_api_1")
        self.assertEqual(stored.upper_sound, "bullish_rise")
        self.assertEqual(stored.lower_sound, "bearish_drop")
        self.assertEqual(stored.check_interval_seconds, 86400 * 3)

        # Update via sync_user_alerts preserves directional sounds and multi-day schedule
        sync_res = await sync_user_alerts(
            {
                "user_id": "user_dual_api",
                "fcm_token": payload.fcm_token,
                "alerts": [
                    {
                        "id": "dual_api_1",
                        "user_id": "user_dual_api",
                        "exchange": "binance",
                        "symbol": "ETHUSDT",
                        "target_price": 3500.0,
                        "condition": "BOTHSIDES",
                        "condition_type": "percentChange",
                        "direction": "bothSides",
                        "percent": 2.5,
                        "base_price": 3000.0,
                        "check_interval_seconds": 86400 * 7,
                        "sound": "alarm_siren",
                        "upper_sound": "crystal_bell",
                        "lower_sound": "alarm_siren",
                    }
                ],
            }
        )
        self.assertEqual(sync_res["status"], "success")
        synced = next(a for a in storage.ALERTS_DB if a.id == "dual_api_1")
        self.assertEqual(synced.upper_sound, "crystal_bell")
        self.assertEqual(synced.lower_sound, "alarm_siren")
        self.assertEqual(synced.check_interval_seconds, 86400 * 7)

    def test_clamp_interval_supports_up_to_seven_days_and_normalize_sync_keeps_sounds(self):
        self.assertEqual(_clamp_interval(3600), 3600)
        self.assertEqual(_clamp_interval(86400), 86400)
        self.assertEqual(_clamp_interval(86400 * 7), 86400 * 7)
        self.assertEqual(_clamp_interval(86400 * 14), 86400 * 7)

        normalized = _normalize_sync_item(
            {
                "id": "sync_norm_1",
                "exchange": "binance",
                "symbol": "BTCUSDT",
                "target_price": 65000.0,
                "condition": "ABOVE",
                "upper_sound": "bullish_rise",
                "lower_sound": "alarm_siren",
                "check_interval_seconds": 86400 * 2,
            }
        )
        self.assertEqual(normalized["upper_sound"], "bullish_rise")
        self.assertEqual(normalized["lower_sound"], "alarm_siren")
        self.assertEqual(normalized["check_interval_seconds"], 86400 * 2)

    def test_telegram_registered_msg_formats_days_and_hours(self):
        day_alert = Alert(
            id="tg_day_1",
            user_id="user_tg",
            exchange="binance",
            symbol="BTCUSDT",
            target_price=65000.0,
            condition="ABOVE",
            condition_type="priceThreshold",
            direction="above",
            check_interval_seconds=86400 * 2,
        )
        msg_day = format_alert_registered_telegram_msg(day_alert)
        self.assertIn("2d", msg_day)

        hour_alert = Alert(
            id="tg_hour_1",
            user_id="user_tg",
            exchange="binance",
            symbol="BTCUSDT",
            target_price=65000.0,
            condition="ABOVE",
            condition_type="priceThreshold",
            direction="above",
            check_interval_seconds=3600,
        )
        msg_hour = format_alert_registered_telegram_msg(hour_alert)
        self.assertIn("1h", msg_hour)


if __name__ == "__main__":
    unittest.main()
