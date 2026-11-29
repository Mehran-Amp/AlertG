"""Phase 31a: Market status fields on AlertPublic (`market_open`, `market_state`, `market_next_open_fa`).

Verifies that:
- `AlertPublic` exposes optional `market_open`, `market_state`, and
  `market_next_open_fa` computed on-the-fly in `_to_alert_public` without
  adding those fields to the persisted `Alert` model or `alerts_data.json`.
- International crypto is always `market_open=True`, `market_state='OPEN'`.
- Forex is `market_open=False` (`CLOSED`) on the weekend and `True` (`REGULAR`)
  during weekday session hours (injected clock).
- US equities are `market_open=False` outside regular NYSE/NASDAQ hours and
  `True` (`REGULAR`) during regular weekday hours (injected clock).
- Iranian Bourse (`tsetmc`) is `market_open=False` on Thursday, Friday, and
  outside 08:30-19:00 Tehran time, and `True` (`OPEN`) inside 08:30-19:00
  Saturday-Wednesday (injected clock).
- Unknown / unresolvable symbols or calendar exceptions leave all three fields
  `None` without breaking the response.
"""

from datetime import datetime, timezone
import zoneinfo
import pytest

from app.models import Alert, AlertPublic
import app.routes.alerts as alerts_mod


NY_TZ = zoneinfo.ZoneInfo("America/New_York")
TEHRAN_TZ = zoneinfo.ZoneInfo("Asia/Tehran")


def _make_alert(exchange: str, symbol: str) -> Alert:
    return Alert(
        id="test-alert-31a",
        user_id="owner@example.com",
        exchange=exchange,
        symbol=symbol,
        target_price=100.0,
        condition="ABOVE",
        condition_type="priceThreshold",
        created_at="2026-11-14T08:00:00Z",
    )


class TestAlertPublicMarketStatus:
    def test_persisted_alert_model_does_not_store_market_status_fields(self):
        """Alert (persisted to alerts_data.json) must not include market_open/state/next_open_fa."""
        alert = _make_alert("binance", "BTCUSDT")
        dumped = alert.model_dump() if hasattr(alert, "model_dump") else alert.dict()
        assert "market_open" not in dumped
        assert "market_state" not in dumped
        assert "market_next_open_fa" not in dumped

    def test_international_crypto_always_open(self):
        """Global crypto returns market_open=True across weekday, weekend, and night hours."""
        alert = _make_alert("binance", "BTCUSDT")
        for dt in [
            datetime(2026, 11, 14, 3, 15, tzinfo=timezone.utc),   # Saturday night
            datetime(2026, 11, 15, 14, 0, tzinfo=timezone.utc),   # Sunday afternoon
            datetime(2026, 11, 18, 10, 30, tzinfo=timezone.utc),  # Wednesday morning
        ]:
            pub = alerts_mod._to_alert_public(alert, now_dt=dt)
            assert isinstance(pub, AlertPublic)
            assert pub.market_open is True
            assert pub.market_state == "OPEN"
            assert isinstance(pub.market_next_open_fa, str) and len(pub.market_next_open_fa) > 0

    def test_forex_weekend_closed_and_weekday_open(self):
        """Forex is closed on Saturday / Sunday morning ET and open on Wednesday ET."""
        alert = _make_alert("forex", "EURUSD")

        sat_ny = datetime(2026, 11, 14, 12, 0, tzinfo=NY_TZ)  # Saturday 12:00 ET
        pub_closed = alerts_mod._to_alert_public(alert, now_dt=sat_ny)
        assert pub_closed.market_open is False
        assert pub_closed.market_state == "CLOSED"
        assert isinstance(pub_closed.market_next_open_fa, str) and len(pub_closed.market_next_open_fa) > 0

        fri_after_close_ny = datetime(2026, 11, 13, 17, 30, tzinfo=NY_TZ)  # Friday 17:30 ET
        pub_fri_closed = alerts_mod._to_alert_public(alert, now_dt=fri_after_close_ny)
        assert pub_fri_closed.market_open is False
        assert pub_fri_closed.market_state == "CLOSED"

        wed_ny = datetime(2026, 11, 11, 11, 0, tzinfo=NY_TZ)  # Wednesday 11:00 ET
        pub_open = alerts_mod._to_alert_public(alert, now_dt=wed_ny)
        assert pub_open.market_open is True
        assert pub_open.market_state == "REGULAR"

    def test_us_stocks_outside_hours_false_and_regular_hours_true(self, monkeypatch):
        """US stocks return market_open=False outside 09:30-16:00 ET and True inside."""
        import app.engine.calendar as cal
        monkeypatch.setattr(cal, "PRICE_CACHE", {})

        alert = _make_alert("global_stocks", "AAPL")

        # Weekday pre-market (08:00 ET Wednesday) -> False ('PRE')
        wed_pre = datetime(2026, 11, 11, 8, 0, tzinfo=NY_TZ)
        pub_pre = alerts_mod._to_alert_public(alert, now_dt=wed_pre)
        assert pub_pre.market_open is False
        assert pub_pre.market_state == "PRE"
        assert isinstance(pub_pre.market_next_open_fa, str) and len(pub_pre.market_next_open_fa) > 0

        # Weekday after-hours (17:00 ET Wednesday) -> False ('POST')
        wed_post = datetime(2026, 11, 11, 17, 0, tzinfo=NY_TZ)
        pub_post = alerts_mod._to_alert_public(alert, now_dt=wed_post)
        assert pub_post.market_open is False
        assert pub_post.market_state == "POST"

        # Weekend (Saturday 11:00 ET) -> False ('CLOSED')
        sat_ny = datetime(2026, 11, 14, 11, 0, tzinfo=NY_TZ)
        pub_wknd = alerts_mod._to_alert_public(alert, now_dt=sat_ny)
        assert pub_wknd.market_open is False
        assert pub_wknd.market_state == "CLOSED"

        # Weekday regular session (Wednesday 10:30 ET) -> True ('REGULAR')
        wed_reg = datetime(2026, 11, 11, 10, 30, tzinfo=NY_TZ)
        pub_open = alerts_mod._to_alert_public(alert, now_dt=wed_reg)
        assert pub_open.market_open is True
        assert pub_open.market_state == "REGULAR"

    def test_iran_bourse_tsetmc_schedule_with_injected_clock(self):
        """Iranian Bourse (tsetmc) is False on Thu/Fri and outside 08:30-19:00 Tehran, True inside."""
        alert = _make_alert("tsetmc", "46348559193224090")

        # Thursday 10:00 Tehran (2026-11-12) -> False
        thu_teh = datetime(2026, 11, 12, 10, 0, tzinfo=TEHRAN_TZ)
        pub_thu = alerts_mod._to_alert_public(alert, now_dt=thu_teh)
        assert pub_thu.market_open is False
        assert pub_thu.market_state == "CLOSED"
        assert isinstance(pub_thu.market_next_open_fa, str) and len(pub_thu.market_next_open_fa) > 0

        # Friday 10:00 Tehran (2026-11-13) -> False
        fri_teh = datetime(2026, 11, 13, 10, 0, tzinfo=TEHRAN_TZ)
        pub_fri = alerts_mod._to_alert_public(alert, now_dt=fri_teh)
        assert pub_fri.market_open is False
        assert pub_fri.market_state == "CLOSED"

        # Saturday before 08:30 Tehran (2026-11-14 08:29) -> False
        sat_before = datetime(2026, 11, 14, 8, 29, tzinfo=TEHRAN_TZ)
        pub_before = alerts_mod._to_alert_public(alert, now_dt=sat_before)
        assert pub_before.market_open is False
        assert pub_before.market_state == "CLOSED"

        # Saturday at/after 19:00 Tehran (2026-11-14 19:00) -> False
        sat_after = datetime(2026, 11, 14, 19, 0, tzinfo=TEHRAN_TZ)
        pub_after = alerts_mod._to_alert_public(alert, now_dt=sat_after)
        assert pub_after.market_open is False
        assert pub_after.market_state == "CLOSED"

        # Saturday inside session (2026-11-14 08:30 and 14:15) -> True
        for open_dt in [
            datetime(2026, 11, 14, 8, 30, tzinfo=TEHRAN_TZ),
            datetime(2026, 11, 14, 14, 15, tzinfo=TEHRAN_TZ),
            datetime(2026, 11, 11, 12, 45, tzinfo=TEHRAN_TZ),  # Wednesday 12:45
        ]:
            pub_open = alerts_mod._to_alert_public(alert, now_dt=open_dt)
            assert pub_open.market_open is True
            assert pub_open.market_state == "OPEN"
            assert isinstance(pub_open.market_next_open_fa, str) and len(pub_open.market_next_open_fa) > 0

    def test_unknown_symbol_or_calendar_exception_returns_none_fields_without_error(self, monkeypatch):
        """Unknown/unparseable symbol or exception in get_symbol_market_detail leaves all 3 fields None."""
        # 1. Invalid / empty / unknown symbol format
        unknown_alert = _make_alert("unknown_exchange??", "???")
        pub_unknown = alerts_mod._to_alert_public(unknown_alert)
        assert pub_unknown.market_open is None
        assert pub_unknown.market_state is None
        assert pub_unknown.market_next_open_fa is None

        # 2. Exception raised inside get_symbol_market_detail
        import app.engine.calendar as cal

        def _boom(*args, **kwargs):
            raise RuntimeError("unknown_symbol_lookup_failed")

        monkeypatch.setattr(cal, "get_symbol_market_detail", _boom)
        alert = _make_alert("binance", "BTCUSDT")
        pub_err = alerts_mod._to_alert_public(alert)
        assert pub_err.market_open is None
        assert pub_err.market_state is None
        assert pub_err.market_next_open_fa is None
        assert pub_err.symbol == "BTCUSDT"
