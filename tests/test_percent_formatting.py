"""Unit tests for capped percentage movement display formatting."""

import importlib
import sys
import unittest
from types import SimpleNamespace
from unittest.mock import MagicMock

from app.engine.formatter import format_percent_display

try:
    import app.notifier.telegram as tg_bot
except ImportError:
    _mocked = []
    for _mod in (
        "fastapi",
        "fastapi.responses",
        "pydantic",
        "httpx",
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
                importlib.import_module(_mod)
            except ImportError:
                sys.modules[_mod] = MagicMock()
                _mocked.append(_mod)
    try:
        import app.notifier.telegram as tg_bot
    finally:
        for _mod in _mocked:
            sys.modules.pop(_mod, None)


class TestFormatPercentDisplay(unittest.TestCase):
    def test_caps_tiny_positive_and_negative_percentages_to_3_decimals(self):
        self.assertEqual(format_percent_display(0.0021681003744592367), "+0.002%")
        self.assertEqual(format_percent_display(-0.0021681003744592367), "-0.002%")
        self.assertEqual(format_percent_display(0.002168, sign="+"), "+0.002%")
        self.assertEqual(format_percent_display(0.002168, sign="-"), "-0.002%")

    def test_preserves_two_decimals_for_normal_moves_and_rounds_boundaries(self):
        self.assertEqual(format_percent_display(1.5), "+1.50%")
        self.assertEqual(format_percent_display(-2.345), "-2.35%")
        self.assertEqual(format_percent_display(0.0099), "+0.01%")
        self.assertEqual(format_percent_display(0.0004), "+0.00%")
        self.assertEqual(format_percent_display(0.0), "+0.00%")
        self.assertEqual(format_percent_display(None), "")

    def test_telegram_card_caps_price_movement_decimals(self):
        alert = SimpleNamespace(
            symbol="BTCUSDT",
            exchange="binance",
            counter_currency="USDT",
            condition_type="above",
            direction="above",
            base_price=100000.0,
            target_price=100000.0,
            note="",
            language="en",
        )
        msg = tg_bot.format_telegram_history_card(
            alert=alert,
            current_price=100002.16810037446,
            triggered_target=100000.0,
            lang="en",
        )
        self.assertIn("+0.002%", msg)
        self.assertNotIn("0.002168", msg)

        down_msg = tg_bot.format_telegram_history_card(
            alert=alert,
            current_price=99997.83189962554,
            triggered_target=100000.0,
            lang="en",
        )
        self.assertIn("-0.002%", down_msg)
        self.assertNotIn("0.002168", down_msg)


if __name__ == "__main__":
    unittest.main()
