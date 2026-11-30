import json
import os
import tempfile
import unittest
from datetime import datetime, timezone
from unittest.mock import AsyncMock, MagicMock, patch

from app import config
from app.engine import market_events_sources as sources
from app.engine import market_events_translator as translator


class TestMarketEventsLiveSources(unittest.TestCase):
    def test_faireconomy_parser_extracts_macro_and_energy_and_drops_expired(self):
        now = datetime(2026, 6, 10, 12, 0, tzinfo=timezone.utc)
        payload = [
            {
                "title": "CPI m/m",
                "country": "USD",
                "date": "2026-06-11T08:30:00-04:00",  # 12:30 UTC (upcoming)
                "impact": "High",
                "forecast": "0.3%",
                "previous": "0.2%",
            },
            {
                "title": "Crude Oil Inventories",
                "country": "USD",
                "date": "2026-06-10T10:30:00-04:00",  # 14:30 UTC (upcoming)
                "impact": "Medium",
                "forecast": "-1.2M",
                "previous": "2.1M",
            },
            {
                "title": "Low Impact Speech",
                "country": "USD",
                "date": "2026-06-11T10:00:00-04:00",
                "impact": "Low",
                "forecast": "",
                "previous": "",
            },
            {
                "title": "Old CPI Release",
                "country": "USD",
                "date": "2026-06-08T08:30:00-04:00",  # Expired (>2h ago)
                "impact": "High",
                "forecast": "0.2%",
                "previous": "0.2%",
            },
        ]

        parsed = sources.parse_faireconomy_payload(payload, now_dt=now)
        self.assertEqual(len(parsed), 2)

        cpi = next(e for e in parsed if e["category"] == "macro")
        self.assertEqual(cpi["symbol"], "USD")
        self.assertEqual(cpi["forecast"], "0.3%")
        self.assertEqual(cpi["previous"], "0.2%")
        self.assertEqual(cpi["time_utc"], "2026-06-11 12:30 UTC")
        self.assertEqual(cpi["start_utc"], int(datetime(2026, 6, 11, 12, 30, tzinfo=timezone.utc).timestamp()))

        oil = next(e for e in parsed if e["category"] == "energy")
        self.assertEqual(oil["symbol"], "WTI")
        self.assertEqual(oil["forecast"], "-1.2M")

    def test_nasdaq_earnings_parser_filters_megacaps(self):
        now = datetime(2026, 6, 10, 12, 0, tzinfo=timezone.utc)
        payload = {
            "data": {
                "rows": [
                    {
                        "symbol": "NVDA",
                        "name": "NVIDIA Corporation",
                        "time": "time-after-hours",
                        "epsForecast": "$0.92",
                        "lastYearEPS": "$0.68",
                        "fiscalQuarterEnding": "Apr/2026",
                    },
                    {
                        "symbol": "TINYCO",
                        "name": "Tiny Microcap Corp",
                        "time": "time-pre-market",
                        "epsForecast": "$0.01",
                        "lastYearEPS": "$0.00",
                    },
                ]
            }
        }

        parsed = sources.parse_nasdaq_earnings_payload(payload, "2026-06-12", now_dt=now)
        self.assertEqual(len(parsed), 1)
        nvda = parsed[0]
        self.assertEqual(nvda["category"], "stocks")
        self.assertEqual(nvda["symbol"], "NVDA")
        self.assertEqual(nvda["forecast"], "$0.92")
        self.assertIn("AMC", nvda["time_utc"])

    def test_defillama_unlocks_parser_extracts_large_unlock(self):
        now = datetime(2026, 6, 10, 12, 0, tzinfo=timezone.utc)
        future_ts = int(datetime(2026, 6, 15, 0, 0, tzinfo=timezone.utc).timestamp())
        payload = [
            {
                "name": "Sui",
                "symbol": "SUI",
                "price": 3.0,
                "nextEvent": {
                    "date": future_ts,
                    "toUnlock": [20_000_000],  # $60M
                },
            },
            {
                "name": "TinyCoin",
                "symbol": "TINY",
                "price": 0.1,
                "nextEvent": {
                    "date": future_ts,
                    "toUnlock": [100_000],  # $10k -> filtered out
                },
            },
        ]

        parsed = sources.parse_defillama_unlocks_payload(payload, now_dt=now)
        self.assertEqual(len(parsed), 1)
        self.assertEqual(parsed[0]["category"], "crypto")
        self.assertEqual(parsed[0]["symbol"], "SUI")
        self.assertIn("$60.0M", parsed[0]["title"])
        self.assertEqual(parsed[0]["start_utc"], future_ts)


class TestMarketEventsTranslator(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self._orig_cache_file = translator.TRANSLATION_CACHE_FILE
        self._orig_loaded = translator._CACHE_LOADED
        self._orig_cache = dict(translator._TRANSLATION_CACHE)
        self._orig_api_key = config.DEEPSEEK_API_KEY

        self._tmp = tempfile.NamedTemporaryFile(suffix=".json", delete=False)
        self._tmp.close()
        os.remove(self._tmp.name)
        translator.TRANSLATION_CACHE_FILE = self._tmp.name
        translator._TRANSLATION_CACHE.clear()
        translator._CACHE_LOADED = True

    def tearDown(self):
        translator.TRANSLATION_CACHE_FILE = self._orig_cache_file
        translator._CACHE_LOADED = self._orig_loaded
        translator._TRANSLATION_CACHE.clear()
        translator._TRANSLATION_CACHE.update(self._orig_cache)
        config.DEEPSEEK_API_KEY = self._orig_api_key
        for p in (self._tmp.name, self._tmp.name + ".tmp"):
            if os.path.exists(p):
                os.remove(p)

    async def test_english_skips_translation_and_missing_key_falls_back_cleanly(self):
        events = [
            {"id": "ev1", "title": "US CPI m/m", "summary": "High-impact USD release.", "market": "US Macro & Forex"}
        ]
        config.DEEPSEEK_API_KEY = ""
        res_en = await translator.translate_events_for_language(events, "en")
        self.assertEqual(res_en[0]["title"], "US CPI m/m")

        res_fa_no_key = await translator.translate_events_for_language(events, "fa")
        self.assertEqual(res_fa_no_key[0]["title"], "US CPI m/m")
        self.assertEqual(res_fa_no_key[0]["lang"], "en")

    async def test_deepseek_batch_translation_is_cached_on_disk(self):
        events = [
            {"id": "ev1", "title": "US CPI m/m", "summary": "Forecast: 0.3% | Previous: 0.2%.", "market": "US Macro & Forex"}
        ]
        config.DEEPSEEK_API_KEY = "test_deepseek_key"

        mock_resp = MagicMock()
        mock_resp.status_code = 200
        mock_resp.json.return_value = {
            "choices": [
                {
                    "message": {
                        "content": json.dumps({
                            "ev1": {
                                "title": "شاخص تورم ماهانه آمریکا (CPI)",
                                "summary": "پیش‌بینی: 0.3% | قبلی: 0.2%.",
                                "market": "اقتصاد کلان آمریکا و فارکس",
                            }
                        }, ensure_ascii=False)
                    }
                }
            ]
        }

        mock_client = MagicMock()
        mock_client.post = AsyncMock(return_value=mock_resp)

        # First call invokes DeepSeek once and persists cache
        first = await translator.translate_events_for_language(events, "fa", client=mock_client)
        self.assertEqual(mock_client.post.await_count, 1)
        self.assertEqual(first[0]["title"], "شاخص تورم ماهانه آمریکا (CPI)")
        self.assertEqual(first[0]["lang"], "fa")
        # Original input list must remain unmodified
        self.assertEqual(events[0]["title"], "US CPI m/m")

        # Second call hits memory/disk cache -> ZERO additional DeepSeek calls
        second = await translator.translate_events_for_language(events, "fa", client=mock_client)
        self.assertEqual(mock_client.post.await_count, 1)
        self.assertEqual(second[0]["title"], "شاخص تورم ماهانه آمریکا (CPI)")

        # Simulate server restart: reload from disk file -> still hits disk cache with 0 API calls
        translator._TRANSLATION_CACHE.clear()
        translator._CACHE_LOADED = False
        third = await translator.translate_events_for_language(events, "fa", client=mock_client)
        self.assertEqual(mock_client.post.await_count, 1)
        self.assertEqual(third[0]["title"], "شاخص تورم ماهانه آمریکا (CPI)")
