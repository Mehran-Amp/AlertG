import unittest

from app.i18n import SUPPORTED_LANGUAGES, _STRINGS, normalize_lang, resolve_user_lang, t
from app.models import Alert
from app.engine.market_events_translator import SUPPORTED_LANG_NAMES
from app.engine.market_events import (
    format_telegram_event_reminder_card,
    format_telegram_market_event_card,
)
from app.notifier.telegram import (
    format_telegram_history_card,
    format_telegram_macro_history_card,
)


class TestBackendMultilingualNotifications(unittest.TestCase):
    def test_all_10_languages_have_100_percent_key_parity(self):
        en_keys = set(_STRINGS["en"].keys())
        self.assertEqual(len(SUPPORTED_LANGUAGES), 10)
        for lang in SUPPORTED_LANGUAGES:
            self.assertIn(lang, _STRINGS, f"Missing language map: {lang}")
            lang_keys = set(_STRINGS[lang].keys())
            self.assertEqual(lang_keys, en_keys, f"Key mismatch for {lang}: missing={en_keys - lang_keys}, extra={lang_keys - en_keys}")
            for k, val in _STRINGS[lang].items():
                self.assertTrue(val.strip(), f"Empty string for {lang}.{k}")

    def test_market_events_translator_matches_official_10_languages(self):
        non_en = {l for l in SUPPORTED_LANGUAGES if l != "en"}
        self.assertEqual(set(SUPPORTED_LANG_NAMES.keys()), non_en)

    def test_normalize_and_resolve_user_lang(self):
        self.assertEqual(normalize_lang("fa-IR"), "fa")
        self.assertEqual(normalize_lang("ZH_CN"), "zh")
        self.assertEqual(normalize_lang("ckb"), "ckb")
        self.assertEqual(normalize_lang("unknown_xx", default="en"), "en")

        alert = Alert(
            id="a1",
            user_id="u1",
            exchange="binance",
            symbol="BTCUSDT",
            target_price=90000.0,
            language="tr",
        )
        # User profile takes precedence over alert default
        self.assertEqual(resolve_user_lang(alert=alert, user_profile={"language": "ar"}), "ar")
        self.assertEqual(resolve_user_lang(alert=alert, user_profile={}), "tr")

    def test_telegram_cards_render_in_all_10_languages(self):
        alert = Alert(
            id="a1",
            user_id="u1",
            exchange="binance",
            symbol="BTCUSDT",
            target_price=90000.0,
            condition="ABOVE",
            trigger_mode="oneShot",
            language="en",
        )
        sample_ev = {
            "id": "ev1",
            "category": "macro",
            "title": "US CPI",
            "market": "USD",
            "summary": "CPI release",
            "time_utc": "2026-12-01 13:30 UTC",
        }

        for lang in SUPPORTED_LANGUAGES:
            card = format_telegram_history_card(alert, 91000.0, 90000.0, 89000.0, lang=lang)
            self.assertIn(t(lang, "alert_triggered_header"), card)
            self.assertIn("BTC/USDT", card)

            macro_card = format_telegram_macro_history_card(
                symbol="CPIAUCSL",
                price=3.1,
                source="FRED",
                trigger_reason="CPI released",
                lang=lang,
            )
            self.assertIn(t(lang, "indicator"), macro_card)

            ev_card = format_telegram_market_event_card(sample_ev, lang=lang)
            self.assertIn(t(lang, "upcoming_event_header"), ev_card)

            rem_card = format_telegram_event_reminder_card(sample_ev, is_advance_notice=True, lang=lang)
            self.assertIn(t(lang, "reminder_30m_header"), rem_card)

    def test_default_none_lang_remains_english(self):
        alert = Alert(
            id="a2",
            user_id="u1",
            exchange="binance",
            symbol="BTCUSDT",
            target_price=90000.0,
            condition="ABOVE",
            trigger_mode="oneShot",
            language="fa",
        )
        card = format_telegram_history_card(alert, 91000.0, 90000.0)
        self.assertIn("ALERT TRIGGERED | HISTORY CARD", card)


if __name__ == "__main__":
    unittest.main()
