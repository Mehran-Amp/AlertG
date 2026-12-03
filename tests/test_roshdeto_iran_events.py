import json
import os
import tempfile
import unittest
from datetime import datetime, timezone
from unittest.mock import AsyncMock, MagicMock, patch

from app import config
from app.engine import market_events as me
from app.engine import market_events_sources as sources
from app.engine import market_events_translator as translator
from app.routes import market_events as me_route
import app.storage as storage


SAMPLE_ROSHDETO_HTML = """
<div class="timeline">
  <div x-show="(filterType===''||filterType==='economic') && (filterImportance===''||filterImportance==='critical')">
    <span>16</span><span>آذر</span>
    <a href="/calendar/economic-political/iran-budget-proposal-1406">
      <h3>ارائه لایحه بودجه ۱۴۰۶ به مجلس</h3>
      <p>تقدیم لایحه بودجه سال ۱۴۰۶ کل کشور توسط دولت به مجلس شورای اسلامی.</p>
    </a>
  </div>
  <div x-show="(filterType===''||filterType==='market') && (filterImportance===''||filterImportance==='high')">
    <span>۱۴</span><span>آذر</span>
    <a href="/calendar/economic-political/iran-gold-coin-presale-azar-1405">
      <h3>پیش‌فروش سکه طلا — آذر ۱۴۰۵</h3>
      <p>برگزاری مرحله جدید پیش‌فروش سکه طلا در مرکز مبادله ارز و طلای ایران.</p>
    </a>
  </div>
  <div x-show="(filterType===''||filterType==='political') && (filterImportance===''||filterImportance==='medium')">
    <span>22</span><span>آذر</span>
    <a href="/calendar/economic-political/iran-majlis-commission-vote">
      <h3>بررسی کلیات لایحه در کمیسیون تلفیق مجلس</h3>
      <p>آغاز بررسی جزئیات بودجه و مالیات شرکت‌های بورسی در مجلس.</p>
    </a>
  </div>
  <div x-show="(filterType===''||filterType==='economic') && (filterImportance===''||filterImportance==='critical')">
    <span>25</span><span>آذر</span>
    <a href="/calendar/economic-political/fed-fomc-december-2026">
      <h3>جلسه FOMC فدرال رزرو</h3>
      <p>تصمیم‌گیری نرخ بهره آمریکا.</p>
    </a>
  </div>
  <div x-show="(filterType===''||filterType==='economic') && (filterImportance===''||filterImportance==='high')">
    <span>20</span><span>آذر</span>
    <a href="/calendar/economic-political/ecb-rate-december-2026">
      <h3>جلسه بانک مرکزی اروپا (ECB)</h3>
      <p>تصمیم‌گیری نرخ بهره منطقه یورو.</p>
    </a>
  </div>
  <div x-show="(filterType===''||filterType==='market') && (filterImportance===''||filterImportance==='low')">
    <span>18</span><span>آذر</span>
    <a href="/calendar/economic-political/iran-minor-notice">
      <h3>اطلاعیه عادی بورس</h3>
      <p>اطلاعیه کم‌اهمیت.</p>
    </a>
  </div>
  <div x-show="(filterType===''||filterType==='economic') && (filterImportance===''||filterImportance==='high')">
    <span>1</span><span>آذر</span>
    <a href="/calendar/economic-political/iran-past-event">
      <h3>رویداد گذشته ایران</h3>
      <p>رویداد منقضی‌شده.</p>
    </a>
  </div>
</div>
"""


class TestRoshdetoJalaliAndParser(unittest.TestCase):
    def test_jalali_gregorian_roundtrip(self):
        self.assertEqual(sources.jalali_to_gregorian(1405, 1, 1), (2026, 3, 21))
        self.assertEqual(sources.gregorian_to_jalali(2026, 3, 21), (1405, 1, 1))

        self.assertEqual(sources.jalali_to_gregorian(1405, 9, 16), (2026, 12, 7))
        self.assertEqual(sources.gregorian_to_jalali(2026, 12, 7), (1405, 9, 16))

        self.assertEqual(sources.jalali_to_gregorian(1405, 10, 11), (2027, 1, 1))
        self.assertEqual(sources.gregorian_to_jalali(2027, 1, 1), (1405, 10, 11))

        # Jalali leap year 1403 has Esfand 30 -> 2025-03-20
        self.assertEqual(sources.jalali_to_gregorian(1403, 12, 30), (2025, 3, 20))
        self.assertEqual(sources.gregorian_to_jalali(2025, 3, 20), (1403, 12, 30))

    def test_parse_roshdeto_html_extracts_iran_events_and_filters_global_duplicates(self):
        # 2026-12-02 10:00 UTC == 1405/09/11
        now = datetime(2026, 12, 2, 10, 0, tzinfo=timezone.utc)
        parsed = sources.parse_roshdeto_calendar_html(SAMPLE_ROSHDETO_HTML, 1405, 9, now_dt=now)

        self.assertEqual(len(parsed), 3)
        titles = [e["title"] for e in parsed]
        self.assertIn("ارائه لایحه بودجه ۱۴۰۶ به مجلس", titles)
        self.assertIn("پیش‌فروش سکه طلا — آذر ۱۴۰۵", titles)
        self.assertIn("بررسی کلیات لایحه در کمیسیون تلفیق مجلس", titles)

        # Global Fed/ECB duplicates, low-impact items, and expired dates must be excluded
        for ev in parsed:
            self.assertNotIn("FOMC", ev["title"])
            self.assertNotIn("ECB", ev["title"])
            self.assertEqual(ev["category"], "iran")
            self.assertEqual(ev["source"], "Roshdeto")
            self.assertEqual(ev["source_lang"], "fa")
            self.assertEqual(ev["badge_color"], "#D97706")
            self.assertTrue(ev["url"].startswith("https://roshdeto.ir/calendar/economic-political/"))

        budget = next(e for e in parsed if "بودجه" in e["title"])
        self.assertEqual(budget["symbol"], "BUDGET")
        self.assertEqual(budget["impact"], "high")
        self.assertEqual(budget["time_utc"], "2026-12-07 05:30 UTC")
        self.assertEqual(
            budget["start_utc"],
            int(datetime(2026, 12, 7, 5, 30, tzinfo=timezone.utc).timestamp()),
        )

        gold = next(e for e in parsed if "سکه" in e["title"])
        self.assertEqual(gold["symbol"], "GOLD-IR")
        self.assertEqual(gold["time_utc"], "2026-12-05 05:30 UTC")

        pol = next(e for e in parsed if "کمیسیون" in e["title"])
        self.assertEqual(pol["symbol"], "IR-POL")
        self.assertEqual(pol["impact"], "medium")


class TestIranEventsTranslationAndGating(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self._orig_cache_file = translator.TRANSLATION_CACHE_FILE
        self._orig_loaded = translator._CACHE_LOADED
        self._orig_cache = dict(translator._TRANSLATION_CACHE)
        self._orig_api_key = config.DEEPSEEK_API_KEY
        self._orig_events = list(me.MARKET_EVENTS_CACHE)
        self._orig_update = me.LAST_EVENTS_UPDATE
        self._orig_profiles = dict(storage.USER_PROFILES_DB)
        self._orig_disp = dict(me.DISPATCHED_EVENTS)
        self._orig_user_disp = {k: set(v) for k, v in me.USER_DISPATCHED_EVENTS.items()}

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
        me.MARKET_EVENTS_CACHE = self._orig_events
        me.LAST_EVENTS_UPDATE = self._orig_update
        storage.USER_PROFILES_DB.clear()
        storage.USER_PROFILES_DB.update(self._orig_profiles)
        me.DISPATCHED_EVENTS.clear()
        me.DISPATCHED_EVENTS.update(self._orig_disp)
        me.USER_DISPATCHED_EVENTS.clear()
        me.USER_DISPATCHED_EVENTS.update(self._orig_user_disp)
        for p in (self._tmp.name, self._tmp.name + ".tmp"):
            if os.path.exists(p):
                os.remove(p)

    async def test_iran_events_never_call_deepseek_or_translate_in_any_language(self):
        # SUPPORTED_LANG_NAMES must stay strictly the 9 non-en languages
        self.assertNotIn("en", translator.SUPPORTED_LANG_NAMES)
        self.assertEqual(len(translator.SUPPORTED_LANG_NAMES), 9)

        iran_ev = {
            "id": "iran_budget_1406",
            "category": "iran",
            "market": "اقتصاد کلان و بودجه ایران",
            "title": "ارائه لایحه بودجه ۱۴۰۶ به مجلس",
            "summary": "تقدیم لایحه بودجه به مجلس.",
            "source_lang": "fa",
            "lang": "fa",
        }
        macro_ev = {
            "id": "macro_cpi_1",
            "category": "macro",
            "market": "US Macro",
            "title": "US CPI Release",
            "summary": "Monthly inflation report.",
            "source_lang": "en",
            "lang": "en",
        }
        config.DEEPSEEK_API_KEY = "test_key"

        mock_resp = MagicMock()
        mock_resp.status_code = 200
        mock_resp.json.return_value = {
            "choices": [
                {
                    "message": {
                        "content": json.dumps({
                            "macro_cpi_1": {
                                "title": "إصدار مؤشر CPI الأمريكي",
                                "summary": "تقرير التضخم الشهري.",
                                "market": "الاقتصاد الكلي الأمريكي",
                            }
                        })
                    }
                }
            ]
        }
        mock_client = MagicMock()
        mock_client.post = AsyncMock(return_value=mock_resp)

        # Iran events alone -> ZERO DeepSeek calls across ALL languages (fa, en, ar, tr, de, etc.)
        for target_lang in ("fa", "en", "ar", "ckb", "tr", "de", "fr", "es", "ru", "zh"):
            res = await translator.translate_events_for_language([iran_ev], target_lang, client=mock_client)
            self.assertEqual(mock_client.post.await_count, 0, msg=f"AI called for Iran event in lang={target_lang}")
            self.assertEqual(res[0]["title"], "ارائه لایحه بودجه ۱۴۰۶ به مجلس")
            self.assertEqual(res[0]["summary"], "تقدیم لایحه بودجه به مجلس.")
            self.assertEqual(res[0]["lang"], "fa")

        # Mixed batch [macro_ev, iran_ev] for Arabic -> ONLY macro_ev is sent to DeepSeek; iran_ev stays untouched
        mixed_ar = await translator.translate_events_for_language([macro_ev, iran_ev], "ar", client=mock_client)
        self.assertEqual(mock_client.post.await_count, 1)
        sent_body = mock_client.post.await_args.kwargs["json"]
        sent_user_items = json.loads(sent_body["messages"][1]["content"])
        self.assertEqual([item["id"] for item in sent_user_items], ["macro_cpi_1"])
        self.assertEqual(mixed_ar[0]["title"], "إصدار مؤشر CPI الأمريكي")
        self.assertEqual(mixed_ar[1]["title"], "ارائه لایحه بودجه ۱۴۰۶ به مجلس")
        self.assertEqual(mixed_ar[1]["lang"], "fa")

    async def test_market_events_route_gates_iran_events_strictly(self):
        future_ts = int(datetime.now(timezone.utc).timestamp()) + 86400
        me.MARKET_EVENTS_CACHE = [
            {
                "id": "macro_1",
                "category": "macro",
                "market": "US Macro",
                "title": "US CPI Release",
                "summary": "High impact",
                "impact": "high",
                "time_utc": "2026-12-10 13:30 UTC",
                "start_utc": future_ts,
                "badge_color": "#0284C7",
                "symbol": "USD",
            },
            {
                "id": "iran_1",
                "category": "iran",
                "market": "اقتصاد کلان ایران",
                "title": "انتشار نرخ تورم آبان",
                "summary": "گزارش مرکز آمار ایران.",
                "impact": "high",
                "time_utc": "2026-12-10 05:30 UTC",
                "start_utc": future_ts + 3600,
                "badge_color": "#D97706",
                "symbol": "CPI-IR",
                "source_lang": "fa",
            },
        ]
        me.LAST_EVENTS_UPDATE = datetime.now(timezone.utc)
        config.DEEPSEEK_API_KEY = "test_key"

        # English without include_iran -> Iran event MUST NOT appear (even if category=['iran'] is passed)
        res_en_default = await me_route.fetch_market_events(
            category=None, lang="en", include_iran=False, refresh=False
        )
        self.assertEqual([e["id"] for e in res_en_default["events"]], ["macro_1"])

        res_en_cat_blocked = await me_route.fetch_market_events(
            category=["iran"], lang="en", include_iran=False, refresh=False
        )
        self.assertEqual(res_en_cat_blocked["events"], [])

        # English WITH include_iran=True -> Iran event appears verbatim with ZERO AI translation calls
        with patch.object(me_route, "translate_events_for_language", new_callable=AsyncMock) as mock_tr:
            res_en_opt_in = await me_route.fetch_market_events(
                category=None, lang="en", include_iran=True, refresh=False
            )
            mock_tr.assert_not_awaited()
        self.assertEqual([e["id"] for e in res_en_opt_in["events"]], ["macro_1", "iran_1"])
        iran_item = next(e for e in res_en_opt_in["events"] if e["id"] == "iran_1")
        self.assertEqual(iran_item["title"], "انتشار نرخ تورم آبان")

        # Persian lang=fa -> Iran event appears automatically even if include_iran=False
        config.DEEPSEEK_API_KEY = ""
        res_fa = await me_route.fetch_market_events(
            category=None, lang="fa", include_iran=False, refresh=False
        )
        self.assertEqual([e["id"] for e in res_fa["events"]], ["macro_1", "iran_1"])

    async def test_notification_dispatch_respects_iran_visibility_gating(self):
        future_ts = int(datetime.now(timezone.utc).timestamp()) + 86400
        me.MARKET_EVENTS_CACHE = [
            {
                "id": "iran_notif_1",
                "category": "iran",
                "market": "بورس و فرابورس تهران",
                "title": "عرضه اولیه نماد جدید",
                "summary": "عرضه اولیه در بورس تهران.",
                "impact": "high",
                "time_utc": "2026-12-10 05:30 UTC",
                "start_utc": future_ts,
                "badge_color": "#D97706",
                "symbol": "TSE",
                "source_lang": "fa",
            }
        ]
        me.DISPATCHED_EVENTS.clear()
        me.USER_DISPATCHED_EVENTS.clear()
        storage.USER_PROFILES_DB.clear()
        storage.USER_PROFILES_DB.update({
            "fa_user": {
                "user_id": "fa_user",
                "language": "fa",
                "telegram_chat_id": "111",
                "events_telegram_enabled": True,
            },
            "en_blocked": {
                "user_id": "en_blocked",
                "language": "en",
                "telegram_chat_id": "222",
                "events_telegram_enabled": True,
                "iran_markets_enabled": False,
            },
            "en_opt_in": {
                "user_id": "en_opt_in",
                "language": "en",
                "telegram_chat_id": "333",
                "events_telegram_enabled": True,
                "iran_markets_enabled": True,
            },
            "fa_muted_iran": {
                "user_id": "fa_muted_iran",
                "language": "fa",
                "telegram_chat_id": "444",
                "events_telegram_enabled": True,
                "events_iran_enabled": False,
            },
        })

        sent_chats = []

        async def _fake_send(_client, chat_id, _text):
            sent_chats.append(str(chat_id))
            return True

        with (
            patch.object(me, "TELEGRAM_BOT_TOKEN", "dummy_token"),
            patch.object(me, "send_telegram_alert", side_effect=_fake_send),
            patch.object(me, "save_events_state"),
        ):
            await me.check_and_dispatch_event_notifications(MagicMock())

        self.assertIn("111", sent_chats)
        self.assertIn("333", sent_chats)
        self.assertNotIn("222", sent_chats)
        self.assertNotIn("444", sent_chats)
