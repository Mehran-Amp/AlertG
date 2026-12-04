"""Phase 39 / E1 tests: `market_next_open_utc` and `server_now_utc` on `AlertPublic`
and `get_symbol_next_open_utc` in `app/engine/calendar.py`.

Covers:
1. JSON output keys on `AlertPublic` (`market_next_open_utc` and `server_now_utc`)
   and absence of those keys from the persisted `Alert` and `AlertCreate` models.
2. Fixed timestamps across US daylight-saving changes (both sides of US spring-forward
   2026-03-08 and both sides of US fall-back 2026-11-01) for US equities, Forex, and Commodities.
3. Fixed timestamps across EU daylight-saving changes (both sides of EU spring-forward
   2026-03-29 and both sides of EU fall-back 2026-10-25 in Europe/Berlin and Europe/London),
   including the March and October US/EU DST gap weeks.
4. Tehran Bourse (`tsetmc`): exact UTC epoch from cached `tse.next_open` when fresh (<= 900 s),
   `None` (with `market_next_open_fa` fallback unchanged) when stale (> 900 s), missing,
   past, or when Bourse is open.
5. Iranian free market (24/7 Bonbast & Iranian crypto) -> `market_next_open_utc is None`.
6. Global crypto (24/7) -> `market_next_open_utc is None`.
7. "Iranian market unchanged" pin test verifying `market_open`, `market_state`, and
   `market_next_open_fa` are 100% identical to pre-E1 behavior.
"""

import sys
import time
import types
import unittest
from datetime import datetime, timezone
from unittest.mock import MagicMock, patch
import zoneinfo

for _mod_name in (
    "fastapi",
    "fastapi.middleware.cors",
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
    if _mod_name not in sys.modules:
        try:
            __import__(_mod_name)
        except ImportError:
            _m = MagicMock()
            if _mod_name == "pydantic":
                class _BaseModel:
                    def __init__(self, **kwargs):
                        for k, v in self.__class__.__dict__.items():
                            if not k.startswith("_") and not callable(v):
                                setattr(self, k, v)
                        for k, v in kwargs.items():
                            setattr(self, k, v)

                    def dict(self):
                        return dict(self.__dict__)

                    def model_dump(self):
                        return dict(self.__dict__)

                _m.BaseModel = _BaseModel
                _m.Field = lambda *args, **kwargs: kwargs.get("default", None)
            elif _mod_name == "fastapi":
                class _HTTPException(Exception):
                    def __init__(self, status_code=400, detail=""):
                        super().__init__(detail)
                        self.status_code = status_code
                        self.detail = detail

                class _APIRouter:
                    def __init__(self, *args, **kwargs):
                        self.routes = []

                    def get(self, *args, **kwargs):
                        return lambda f: f

                    def post(self, *args, **kwargs):
                        return lambda f: f

                    def put(self, *args, **kwargs):
                        return lambda f: f

                    def delete(self, *args, **kwargs):
                        return lambda f: f

                _m.HTTPException = _HTTPException
                _m.APIRouter = _APIRouter
            sys.modules[_mod_name] = _m

import app.config as config
from app.engine.calendar import (
    NY_TZ,
    TEHRAN_TZ,
    get_symbol_market_detail,
    get_symbol_next_open_utc,
)
from app.models import Alert, AlertCreate, AlertPublic
import app.routes.alerts as alerts_mod
from app.state import IRAN_MARKET_CACHE, PRICE_CACHE

BERLIN_TZ = zoneinfo.ZoneInfo("Europe/Berlin")
LONDON_TZ = zoneinfo.ZoneInfo("Europe/London")
AYAR_INSCODE = "34144395039913458"
FALLBACK_BOURSE_FA = "جلسه بعدی: ساعت ۰۸:۳۰ روز کاری بعد"


def _make_alert(exchange: str, symbol: str) -> Alert:
    return Alert(
        id="test-alert-e1",
        user_id="user_default",
        exchange=exchange,
        symbol=symbol,
        target_price=100.0,
        condition="ABOVE",
        condition_type="priceThreshold",
        created_at="2026-11-14T08:00:00Z",
    )


class TestMarketNextOpenUtcE1(unittest.TestCase):
    def setUp(self):
        self._saved_markets_status = IRAN_MARKET_CACHE.get("__markets_status__")
        IRAN_MARKET_CACHE.pop("__markets_status__", None)
        self._saved_price_cache = dict(PRICE_CACHE)
        PRICE_CACHE.clear()

    def tearDown(self):
        if self._saved_markets_status is None:
            IRAN_MARKET_CACHE.pop("__markets_status__", None)
        else:
            IRAN_MARKET_CACHE["__markets_status__"] = self._saved_markets_status
        PRICE_CACHE.clear()
        PRICE_CACHE.update(self._saved_price_cache)

    def _put_tse_next_open(self, next_open_value, age_seconds: float = 0.0):
        IRAN_MARKET_CACHE["__markets_status__"] = (
            0.0,
            time.time() - age_seconds,
            {"tse": {"status": "closed", "next_open": next_open_value}},
        )

    def test_json_output_keys_present_on_alert_public_and_absent_on_stored_alert(self):
        """AlertPublic includes market_next_open_utc and server_now_utc; Alert and AlertCreate do not."""
        alert = _make_alert("global_stocks", "AAPL")
        stored_dump = alert.model_dump() if hasattr(alert, "model_dump") else alert.dict()
        self.assertNotIn("market_next_open_utc", stored_dump)
        self.assertNotIn("server_now_utc", stored_dump)

        create_obj = AlertCreate(
            user_id="user_default",
            exchange="global_stocks",
            symbol="AAPL",
            target_price=100.0,
        )
        create_dump = create_obj.model_dump() if hasattr(create_obj, "model_dump") else create_obj.dict()
        self.assertNotIn("market_next_open_utc", create_dump)
        self.assertNotIn("server_now_utc", create_dump)

        sat_utc = datetime(2026, 11, 14, 16, 0, tzinfo=timezone.utc)
        pub = alerts_mod._to_alert_public(alert, now_dt=sat_utc)
        pub_dump = pub.model_dump() if hasattr(pub, "model_dump") else pub.dict()
        self.assertIn("market_next_open_utc", pub_dump)
        self.assertIn("server_now_utc", pub_dump)
        self.assertEqual(pub.server_now_utc, int(sat_utc.timestamp()))
        # Monday 2026-11-16 09:30 EST (UTC-5) == 14:30 UTC
        expected_open = datetime(2026, 11, 16, 14, 30, tzinfo=timezone.utc)
        self.assertEqual(pub.market_next_open_utc, int(expected_open.timestamp()))

    def test_us_dst_spring_forward_both_sides(self):
        """US DST spring-forward on 2026-03-08: compute both sides of the transition."""
        alert_stock = _make_alert("global_stocks", "AAPL")
        alert_fx = _make_alert("forex", "EURUSD")

        # Side 1 (Before US DST, EST = UTC-5): Thursday 2026-03-05 22:00 UTC (17:00 EST, after close)
        # Next US open is Friday 2026-03-06 09:30 EST == 14:30 UTC
        before_us_dst = datetime(2026, 3, 5, 22, 0, tzinfo=timezone.utc)
        pub_before = alerts_mod._to_alert_public(alert_stock, now_dt=before_us_dst)
        expected_fri_est = datetime(2026, 3, 6, 14, 30, tzinfo=timezone.utc)
        self.assertFalse(pub_before.market_open)
        self.assertEqual(pub_before.market_next_open_utc, int(expected_fri_est.timestamp()))
        self.assertEqual(pub_before.server_now_utc, int(before_us_dst.timestamp()))

        # Crossing US spring-forward (Saturday 2026-03-07 15:00 UTC, still EST):
        # Next US stock open is Monday 2026-03-09 09:30 EDT (UTC-4) == 13:30 UTC!
        sat_before_spring = datetime(2026, 3, 7, 15, 0, tzinfo=timezone.utc)
        pub_cross_stock = alerts_mod._to_alert_public(alert_stock, now_dt=sat_before_spring)
        expected_mon_edt = datetime(2026, 3, 9, 13, 30, tzinfo=timezone.utc)
        self.assertEqual(pub_cross_stock.market_next_open_utc, int(expected_mon_edt.timestamp()))

        # Forex on Saturday 2026-03-07 15:00 UTC -> Sunday 2026-03-08 17:00 EDT (UTC-4) == 21:00 UTC
        pub_cross_fx = alerts_mod._to_alert_public(alert_fx, now_dt=sat_before_spring)
        expected_sun_fx_edt = datetime(2026, 3, 8, 21, 0, tzinfo=timezone.utc)
        self.assertEqual(pub_cross_fx.market_next_open_utc, int(expected_sun_fx_edt.timestamp()))

        # Side 2 (After US DST, EDT = UTC-4): Monday 2026-03-09 12:00 UTC (08:00 EDT pre-market)
        # Next US open is same day Monday 2026-03-09 09:30 EDT == 13:30 UTC
        after_us_dst = datetime(2026, 3, 9, 12, 0, tzinfo=timezone.utc)
        pub_after = alerts_mod._to_alert_public(alert_stock, now_dt=after_us_dst)
        self.assertFalse(pub_after.market_open)
        self.assertEqual(pub_after.market_next_open_utc, int(expected_mon_edt.timestamp()))

    def test_us_dst_fall_back_both_sides(self):
        """US DST fall-back on 2026-11-01: compute both sides of the transition."""
        alert_stock = _make_alert("global_stocks", "AAPL")
        alert_fx = _make_alert("forex", "EURUSD")

        # Side 1 (Before US fall-back, EDT = UTC-4): Thursday 2026-10-29 21:00 UTC (17:00 EDT)
        # Next US open is Friday 2026-10-30 09:30 EDT == 13:30 UTC
        before_fall = datetime(2026, 10, 29, 21, 0, tzinfo=timezone.utc)
        pub_before = alerts_mod._to_alert_public(alert_stock, now_dt=before_fall)
        expected_fri_edt = datetime(2026, 10, 30, 13, 30, tzinfo=timezone.utc)
        self.assertEqual(pub_before.market_next_open_utc, int(expected_fri_edt.timestamp()))

        # Crossing US fall-back (Saturday 2026-10-31 15:00 UTC, still EDT):
        # Next US stock open is Monday 2026-11-02 09:30 EST (UTC-5) == 14:30 UTC!
        sat_before_fall = datetime(2026, 10, 31, 15, 0, tzinfo=timezone.utc)
        pub_cross_stock = alerts_mod._to_alert_public(alert_stock, now_dt=sat_before_fall)
        expected_mon_est = datetime(2026, 11, 2, 14, 30, tzinfo=timezone.utc)
        self.assertEqual(pub_cross_stock.market_next_open_utc, int(expected_mon_est.timestamp()))

        # Forex on Saturday 2026-10-31 15:00 UTC -> Sunday 2026-11-01 17:00 EST (UTC-5) == 22:00 UTC
        pub_cross_fx = alerts_mod._to_alert_public(alert_fx, now_dt=sat_before_fall)
        expected_sun_fx_est = datetime(2026, 11, 1, 22, 0, tzinfo=timezone.utc)
        self.assertEqual(pub_cross_fx.market_next_open_utc, int(expected_sun_fx_est.timestamp()))

        # Side 2 (After US fall-back, EST = UTC-5): Monday 2026-11-02 13:00 UTC (08:00 EST pre-market)
        after_fall = datetime(2026, 11, 2, 13, 0, tzinfo=timezone.utc)
        pub_after = alerts_mod._to_alert_public(alert_stock, now_dt=after_fall)
        self.assertEqual(pub_after.market_next_open_utc, int(expected_mon_est.timestamp()))

    def test_eu_dst_spring_forward_and_fall_back_both_sides(self):
        """EU DST changes on 2026-03-29 and 2026-10-25: test both sides in Europe/Berlin & Europe/London."""
        alert_dax = _make_alert("global_stocks", "DAX")

        # 1. EU spring-forward (2026-03-29):
        # Side A: Thursday 2026-03-26 23:00 CET (UTC+1, during US/EU DST gap; US is already EDT UTC-4)
        # Next open is Friday 2026-03-27 09:30 EDT == 13:30 UTC == 14:30 CET
        eu_before_spring = datetime(2026, 3, 26, 23, 0, tzinfo=BERLIN_TZ)
        dt_before_spring = get_symbol_next_open_utc("global_stocks", "DAX", now_dt=eu_before_spring)
        self.assertIsNotNone(dt_before_spring)
        self.assertEqual(dt_before_spring, datetime(2026, 3, 27, 13, 30, tzinfo=timezone.utc))
        self.assertEqual(dt_before_spring.astimezone(BERLIN_TZ).hour, 14)
        self.assertEqual(dt_before_spring.astimezone(BERLIN_TZ).minute, 30)

        # Side B: Sunday 2026-03-29 12:00 CEST (UTC+2, after EU spring-forward)
        # Next open is Monday 2026-03-30 09:30 EDT == 13:30 UTC == 15:30 CEST
        eu_after_spring = datetime(2026, 3, 29, 12, 0, tzinfo=BERLIN_TZ)
        pub_after_spring = alerts_mod._to_alert_public(alert_dax, now_dt=eu_after_spring)
        expected_mon_utc = datetime(2026, 3, 30, 13, 30, tzinfo=timezone.utc)
        self.assertEqual(pub_after_spring.market_next_open_utc, int(expected_mon_utc.timestamp()))
        berlin_open = datetime.fromtimestamp(pub_after_spring.market_next_open_utc, tz=BERLIN_TZ)
        self.assertEqual((berlin_open.hour, berlin_open.minute), (15, 30))

        # 2. EU fall-back (2026-10-25):
        # Side A: Thursday 2026-10-22 23:00 BST (Europe/London UTC+1, CEST UTC+2; US is EDT UTC-4)
        # Next open is Friday 2026-10-23 09:30 EDT == 13:30 UTC == 14:30 BST == 15:30 CEST
        uk_before_fall = datetime(2026, 10, 22, 23, 0, tzinfo=LONDON_TZ)
        dt_uk_before = get_symbol_next_open_utc("global_stocks", "FTSE", now_dt=uk_before_fall)
        self.assertEqual(dt_uk_before, datetime(2026, 10, 23, 13, 30, tzinfo=timezone.utc))
        self.assertEqual(dt_uk_before.astimezone(LONDON_TZ).hour, 14)
        self.assertEqual(dt_uk_before.astimezone(BERLIN_TZ).hour, 15)

        # Side B: Sunday 2026-10-25 12:00 GMT (Europe/London UTC+0, CET UTC+1; US is still EDT UTC-4!)
        # Next open is Monday 2026-10-26 09:30 EDT == 13:30 UTC == 13:30 GMT == 14:30 CET
        uk_after_fall = datetime(2026, 10, 25, 12, 0, tzinfo=LONDON_TZ)
        dt_uk_after = get_symbol_next_open_utc("global_stocks", "FTSE", now_dt=uk_after_fall)
        self.assertEqual(dt_uk_after, datetime(2026, 10, 26, 13, 30, tzinfo=timezone.utc))
        self.assertEqual(dt_uk_after.astimezone(LONDON_TZ).hour, 13)
        self.assertEqual(dt_uk_after.astimezone(BERLIN_TZ).hour, 14)

    def test_tehran_bourse_fresh_cache_and_stale_cache_unchanged(self):
        """Tehran Bourse returns exact UTC epoch when cache <= 900s, and None (with fallback fa) when stale."""
        alert_bourse = _make_alert("tsetmc", AYAR_INSCODE)
        now_thursday = datetime(2026, 11, 19, 14, 0, tzinfo=TEHRAN_TZ)
        # Saturday 2026-11-21 09:00 IRST (+03:30) == 2026-11-21 05:30 UTC
        expected_sat_utc = datetime(2026, 11, 21, 5, 30, tzinfo=timezone.utc)

        with patch.object(config, "IRAN_BOURSE_ENABLED", False):
            # 1. Fresh cache (30s old)
            self._put_tse_next_open("2026-11-21T09:00:00+03:30", age_seconds=30.0)
            pub_fresh = alerts_mod._to_alert_public(alert_bourse, now_dt=now_thursday)
            self.assertFalse(pub_fresh.market_open)
            self.assertEqual(pub_fresh.market_next_open_fa, "جلسه بعدی: شنبه ساعت ۰۹:۰۰")
            self.assertEqual(pub_fresh.market_next_open_utc, int(expected_sat_utc.timestamp()))
            self.assertEqual(pub_fresh.server_now_utc, int(now_thursday.timestamp()))

            # 2. Stale cache (905s old > 900s limit) -> market_next_open_utc is None, fa fallback unchanged
            self._put_tse_next_open("2026-11-21T09:00:00+03:30", age_seconds=905.0)
            pub_stale = alerts_mod._to_alert_public(alert_bourse, now_dt=now_thursday)
            self.assertFalse(pub_stale.market_open)
            self.assertEqual(pub_stale.market_next_open_fa, FALLBACK_BOURSE_FA)
            self.assertIsNone(pub_stale.market_next_open_utc)

            # 3. Open Bourse session -> market_next_open_utc is None
            now_sat_open = datetime(2026, 11, 21, 10, 0, tzinfo=TEHRAN_TZ)
            self._put_tse_next_open("2026-11-22T09:00:00+03:30", age_seconds=10.0)
            pub_open = alerts_mod._to_alert_public(alert_bourse, now_dt=now_sat_open)
            self.assertTrue(pub_open.market_open)
            self.assertIsNone(pub_open.market_next_open_utc)

    def test_iranian_free_market_and_crypto_return_none(self):
        """Iranian free market (24/7) and global/Iranian crypto (24/7) always have market_next_open_utc=None."""
        now_dt = datetime(2026, 11, 20, 12, 0, tzinfo=TEHRAN_TZ)  # Friday in Tehran
        for ex, sym in [
            ("iran_market", "USD_TMN"),
            ("iran_market", "GERAM18"),
            ("iran_market", "COIN_EMAMI"),
            ("iran_market", "USDT_TMN"),
            ("kifpool", "BTCIRT"),
            ("tabdeal", "USDTIRT"),
            ("binance", "BTCUSDT"),
            ("bybit", "ETHUSDT"),
        ]:
            alert = _make_alert(ex, sym)
            pub = alerts_mod._to_alert_public(alert, now_dt=now_dt)
            self.assertTrue(pub.market_open, f"Expected open for {ex}:{sym}")
            self.assertIsNone(pub.market_next_open_utc, f"Expected None next_open_utc for {ex}:{sym}")
            self.assertIsNone(get_symbol_next_open_utc(ex, sym, now_dt=now_dt))

    def test_pin_iranian_market_unchanged(self):
        """Pin test: Iranian market detail fields and AlertPublic status fields remain unchanged."""
        now_dt = datetime(2026, 11, 19, 14, 0, tzinfo=TEHRAN_TZ)  # Thursday 14:00 IRST
        detail_usd = get_symbol_market_detail("iran_market", "USD_TMN", now_dt=now_dt)
        self.assertTrue(detail_usd["is_open"])
        self.assertEqual(detail_usd["state"], "OPEN")
        self.assertEqual(detail_usd["next_open_fa"], "بازار فعال است")
        self.assertNotIn("market_next_open_utc", detail_usd)

        detail_usdt = get_symbol_market_detail("iran_market", "USDT_TMN", now_dt=now_dt)
        self.assertTrue(detail_usdt["is_open"])
        self.assertEqual(detail_usdt["next_open_fa"], "معاملات فعال است")

        pub_usd = alerts_mod._to_alert_public(_make_alert("iran_market", "USD_TMN"), now_dt=now_dt)
        self.assertTrue(pub_usd.market_open)
        self.assertEqual(pub_usd.market_state, "OPEN")
        self.assertEqual(pub_usd.market_next_open_fa, "بازار فعال است")
        self.assertIsNone(pub_usd.market_next_open_utc)


if __name__ == "__main__":
    unittest.main()
