#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Tests for Price Change (`absolutePriceChange`) across Both way, Above only,
and Below only directions, recurring rolling base_price anchor, API validation,
sync preservation, and Telegram registration formatting.
"""

import time
import unittest
from unittest.mock import AsyncMock, patch

from fastapi import HTTPException

import app.state as state
import app.storage as storage
from app.engine.checker import check_alerts_job, check_crypto_alerts_job
from app.models import Alert, AlertCreate
from app.notifier.telegram import (
    format_alert_registered_telegram_msg,
    format_telegram_history_card,
)
from app.routes.alerts import (
    _trigger_signature,
    create_alert,
    sync_user_alerts,
)


class TestAbsolutePriceChange(unittest.IsolatedAsyncioTestCase):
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

    def _make_alert(
        self,
        *,
        rule_id: str,
        exchange: str = "binance",
        symbol: str = "BTCUSDT",
        condition: str = "BOTHSIDES",
        direction: str = "bothSides",
        delta_absolute: float = 500.0,
        base_price: float = 60000.0,
        target_price: float = 60500.0,
        trigger_mode: str = "recurring",
        counter_currency: str = "USDT",
    ) -> Alert:
        return Alert(
            id=rule_id,
            user_id="user_delta_test",
            exchange=exchange,
            symbol=symbol,
            target_price=target_price,
            condition=condition,
            condition_type="absolutePriceChange",
            direction=direction,
            delta_absolute=delta_absolute,
            base_price=base_price,
            counter_currency=counter_currency,
            trigger_mode=trigger_mode,
            is_active=True,
            check_interval_seconds=0,
            fcm_token="valid_fcm_token_delta_test_123456789012345678901234567890",
            last_checked_at=0.0,
        )

    async def test_both_sides_up_and_down_rolls_base_price(self):
        alert = self._make_alert(
            rule_id="abs_both_1",
            condition="BOTHSIDES",
            direction="bothSides",
            delta_absolute=500.0,
            base_price=60000.0,
            target_price=60500.0,
        )
        storage.ALERTS_DB.append(alert)

        with patch("app.engine.checker.get_cached_price", new_callable=AsyncMock) as mock_price, \
             patch("app.engine.checker.enqueue_alert_push", new_callable=AsyncMock) as mock_push:
            # 1. Below +500 threshold -> no trigger
            mock_price.return_value = 60499.0
            await check_alerts_job()
            self.assertEqual(mock_push.call_count, 0)
            self.assertEqual(alert.base_price, 60000.0)

            # 2. Reaches +500 -> triggers upward, rolls base_price to 60500
            alert.last_checked_at = 0.0
            mock_price.return_value = 60500.0
            await check_alerts_job()
            self.assertEqual(mock_push.call_count, 1)
            self.assertTrue(alert.is_active)
            self.assertEqual(alert.base_price, 60500.0)
            self.assertEqual(alert.target_price, 61000.0)
            first_title = mock_push.call_args_list[0].args[1]
            self.assertIn("+$500.00", first_title)
            self.assertNotIn("%", first_title)
            self.assertIn("▲", first_title)

            # 3. Slight move after cooldown -> must NOT spam trigger
            alert.last_checked_at = 0.0
            alert.last_triggered_at = time.time() - 120.0
            mock_price.return_value = 60620.0
            await check_alerts_job()
            self.assertEqual(mock_push.call_count, 1)
            self.assertEqual(alert.base_price, 60500.0)

            # 4. Another +500 from new base (60500 -> 61000) -> triggers 2nd time
            alert.last_checked_at = 0.0
            mock_price.return_value = 61000.0
            await check_alerts_job()
            self.assertEqual(mock_push.call_count, 2)
            self.assertEqual(alert.base_price, 61000.0)

            # 5. Drops -500 from new base (61000 -> 60500) -> triggers downward!
            alert.last_checked_at = 0.0
            alert.last_triggered_at = time.time() - 120.0
            mock_price.return_value = 60500.0
            await check_alerts_job()
            self.assertEqual(mock_push.call_count, 3)
            self.assertEqual(alert.base_price, 60500.0)
            third_title = mock_push.call_args_list[2].args[1]
            self.assertIn("-$500.00", third_title)
            self.assertNotIn("%", third_title)
            self.assertIn("▼", third_title)

    async def test_above_only_ignores_drop_and_rolls_upward(self):
        alert = self._make_alert(
            rule_id="abs_above_1",
            condition="ABOVE",
            direction="above",
            delta_absolute=500.0,
            base_price=60000.0,
            target_price=60500.0,
        )
        storage.ALERTS_DB.append(alert)

        with patch("app.engine.checker.get_cached_price", new_callable=AsyncMock) as mock_price, \
             patch("app.engine.checker.enqueue_alert_push", new_callable=AsyncMock) as mock_push:
            # Drop of -1000 must NOT trigger Above only
            mock_price.return_value = 59000.0
            await check_alerts_job()
            self.assertEqual(mock_push.call_count, 0)
            self.assertEqual(alert.base_price, 60000.0)

            # Rise to 60500 triggers and rolls base to 60500
            alert.last_checked_at = 0.0
            mock_price.return_value = 60500.0
            await check_alerts_job()
            self.assertEqual(mock_push.call_count, 1)
            self.assertEqual(alert.base_price, 60500.0)

            # Rise to 60800 (< 61000) does not trigger
            alert.last_checked_at = 0.0
            alert.last_triggered_at = time.time() - 120.0
            mock_price.return_value = 60800.0
            await check_alerts_job()
            self.assertEqual(mock_push.call_count, 1)

            # Rise to 61000 triggers again
            alert.last_checked_at = 0.0
            mock_price.return_value = 61000.0
            await check_alerts_job()
            self.assertEqual(mock_push.call_count, 2)
            self.assertEqual(alert.base_price, 61000.0)

    async def test_below_only_on_forex_ignores_rise_and_rolls_downward(self):
        alert = self._make_alert(
            rule_id="abs_below_fx",
            exchange="global_stocks",
            symbol="EURUSD=X",
            condition="BELOW",
            direction="below",
            delta_absolute=0.0050,
            base_price=1.1000,
            target_price=1.0950,
            counter_currency="USD",
        )
        storage.ALERTS_DB.append(alert)

        with patch("app.engine.checker.is_market_open", return_value=True), \
             patch("app.engine.checker.get_cached_price", new_callable=AsyncMock) as mock_price, \
             patch("app.engine.checker.enqueue_alert_push", new_callable=AsyncMock) as mock_push:
            # Rise must NOT trigger Below only
            mock_price.return_value = 1.1100
            await check_alerts_job()
            self.assertEqual(mock_push.call_count, 0)

            # Drop by 0.0050 triggers and rolls base to 1.0950
            alert.last_checked_at = 0.0
            mock_price.return_value = 1.0950
            await check_alerts_job()
            self.assertEqual(mock_push.call_count, 1)
            self.assertAlmostEqual(alert.base_price, 1.0950, places=6)
            self.assertAlmostEqual(alert.target_price, 1.0900, places=6)

            # Drop another 0.0050 triggers again
            alert.last_checked_at = 0.0
            alert.last_triggered_at = time.time() - 120.0
            mock_price.return_value = 1.0900
            await check_alerts_job()
            self.assertEqual(mock_push.call_count, 2)
            self.assertAlmostEqual(alert.base_price, 1.0900, places=6)

    async def test_crypto_dedicated_job_evaluates_absolute_price_change_with_zero_target(self):
        alert = self._make_alert(
            rule_id="abs_crypto_zero_target",
            condition="BOTHSIDES",
            direction="bothSides",
            delta_absolute=250.0,
            base_price=60000.0,
            target_price=0.0,
        )
        storage.ALERTS_DB.append(alert)

        with patch("app.engine.checker.get_cached_price", new_callable=AsyncMock) as mock_price, \
             patch("app.engine.checker.enqueue_alert_push", new_callable=AsyncMock) as mock_push:
            mock_price.return_value = 60250.0
            await check_crypto_alerts_job()
            self.assertEqual(mock_push.call_count, 1)
            self.assertEqual(alert.base_price, 60250.0)

    async def test_stale_sync_preserves_server_rolled_anchor(self):
        alert = self._make_alert(
            rule_id="abs_sync_roll",
            condition="BOTHSIDES",
            direction="bothSides",
            delta_absolute=500.0,
            base_price=60500.0,
            target_price=61000.0,
        )
        alert.last_triggered_at = 1795950000.0
        alert.last_eval_price = 60500.0
        storage.ALERTS_DB.append(alert)

        # Client sends stale base_price=60000 before refreshing from server
        sync_payload = {
            "user_id": "user_delta_test",
            "fcm_token": alert.fcm_token,
            "alerts": [
                {
                    "id": "abs_sync_roll",
                    "user_id": "user_delta_test",
                    "exchange": "binance",
                    "symbol": "BTCUSDT",
                    "target_price": 60500.0,
                    "condition": "BOTHSIDES",
                    "condition_type": "absolutePriceChange",
                    "direction": "bothSides",
                    "delta_absolute": 500.0,
                    "base_price": 60000.0,
                    "trigger_mode": "recurring",
                    "is_active": True,
                    "check_interval_seconds": 60,
                    "fcm_token": alert.fcm_token,
                }
            ],
        }
        await sync_user_alerts(sync_payload)

        synced = next(a for a in storage.ALERTS_DB if a.id == "abs_sync_roll")
        self.assertEqual(synced.base_price, 60500.0)
        self.assertEqual(synced.target_price, 61000.0)
        self.assertEqual(synced.last_triggered_at, 1795950000.0)
        self.assertEqual(synced.last_eval_price, 60500.0)

    async def test_create_alert_rejects_missing_or_non_positive_delta_absolute(self):
        for bad_delta in (None, 0.0, -50.0):
            payload = AlertCreate(
                id="abs_bad",
                user_id="user_delta_test",
                exchange="binance",
                symbol="BTCUSDT",
                target_price=60500.0,
                condition="BOTHSIDES",
                condition_type="absolutePriceChange",
                direction="bothSides",
                delta_absolute=bad_delta,
                base_price=60000.0,
                trigger_mode="recurring",
            )
            with self.assertRaises(HTTPException) as ctx:
                await create_alert(payload)
            self.assertEqual(ctx.exception.status_code, 400)

    def test_trigger_signature_distinguishes_delta_absolute(self):
        a1 = self._make_alert(rule_id="s1", delta_absolute=500.0)
        a2 = self._make_alert(rule_id="s2", delta_absolute=1000.0)
        self.assertNotEqual(_trigger_signature(a1), _trigger_signature(a2))

    def test_telegram_registration_formats_signed_delta(self):
        both = self._make_alert(rule_id="t1", condition="BOTHSIDES", delta_absolute=500.0)
        above = self._make_alert(rule_id="t2", condition="ABOVE", delta_absolute=500.0)
        below = self._make_alert(rule_id="t3", condition="BELOW", delta_absolute=500.0)

        self.assertIn("±$500", format_alert_registered_telegram_msg(both))
        self.assertIn("+$500", format_alert_registered_telegram_msg(above))
        self.assertIn("-$500", format_alert_registered_telegram_msg(below))

    def test_telegram_history_card_shows_real_move_and_direction_arrow(self):
        both = self._make_alert(rule_id="tg_hist", condition="BOTHSIDES", delta_absolute=500.0)
        up_card = format_telegram_history_card(
            both,
            current_price=60500.0,
            triggered_target=60500.0,
            previous_price=60000.0,
            lang="en",
        )
        self.assertIn("+0.83%", up_card)
        self.assertIn("🟢 ▲", up_card)

        down_card = format_telegram_history_card(
            both,
            current_price=59500.0,
            triggered_target=59500.0,
            previous_price=60000.0,
            lang="en",
        )
        self.assertIn("-0.83%", down_card)
        self.assertIn("🔴 ▼", down_card)


if __name__ == "__main__":
    unittest.main()
