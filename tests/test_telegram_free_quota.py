"""TG-FREE1b: Verification tests for TG-FREE1_alerts.diff & TG-FREE1_checker.diff.

Covers:
1. Free tier POST /api/alerts: first 2 Telegram alerts succeed (200), 3rd returns
   403 {"status": "telegram_alert_limit", "limit": 2}; editing an existing alert
   and creating a 3rd alert without telegram_chat_id still succeed.
2. Free tier checker delivery quota: only the 2 oldest active Telegram alerts
   (ordered by created_at, then id) keep their Telegram chat_id.
3. Currently firing One-Shot alert stays counted in the quota even when
   alert.is_active was just flipped to False.
4. Alerts not present in ALERTS_DB (e.g. direct evaluate_ready_alerts calls)
   are still included in quota calculation.
5. Plus & Premium (max_telegram_alerts=None): unlimited Telegram alerts on both
   create and delivery.
6. Guest user ("user_default") behaves like Free tier on both create & delivery.
7. allow_telegram_alerts=False blocks all Telegram delivery and creation.
8. Fail-open when get_entitlement raises an exception (separate test).
"""

from __future__ import annotations

import os
import tempfile
import unittest
from unittest.mock import AsyncMock, patch

import app.billing_cafebazaar as billing_cb
import app.config as config
import app.plans_config as plans_cfg
from app.models import Alert

try:
    from fastapi import FastAPI
    from fastapi.testclient import TestClient

    import app.accounts as accounts
    import app.engine.checker as checker
    import app.routes.alerts as alerts_mod
    import app.security as security
    import app.state as state
    import app.storage as storage

    _HAS_FASTAPI = True
except ImportError:
    _HAS_FASTAPI = False

TEST_API_KEY = "test_tg_free1b_api_key"
CHAT_ID = "555123456"


def _make_alert(
    alert_id: str,
    user_id: str = "acct_free_1",
    created_at: str = "2026-01-01T00:00:00Z",
    is_active: bool = True,
    telegram_chat_id: str | None = CHAT_ID,
) -> Alert:
    return Alert(
        id=alert_id,
        user_id=user_id,
        exchange="binance",
        symbol="BTCUSDT",
        target_price=90000.0,
        condition="ABOVE",
        trigger_mode="oneShot",
        check_interval_seconds=180,
        is_active=is_active,
        created_at=created_at,
        telegram_chat_id=telegram_chat_id,
    )


def _alert_payload(
    alert_id: str,
    user_id: str,
    telegram_chat_id: str | None = CHAT_ID,
) -> dict:
    payload = {
        "id": alert_id,
        "user_id": user_id,
        "exchange": "binance",
        "symbol": "BTCUSDT",
        "target_price": 90000.0,
        "condition": "ABOVE",
        "trigger_mode": "oneShot",
        "check_interval_seconds": 300,
    }
    if telegram_chat_id is not None:
        payload["telegram_chat_id"] = telegram_chat_id
    return payload


@unittest.skipUnless(_HAS_FASTAPI, "fastapi/httpx not installed in this environment")
class TestTelegramFreeQuotaRoutes(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp_dir = tempfile.TemporaryDirectory()
        self._orig_data_dir = config.DATA_DIR
        self._orig_api_key = config.API_KEY
        self._orig_sec_key = security.API_KEY
        self._orig_auth_enforce = config.AUTH_ENFORCE
        self._orig_crypto_val = getattr(config, "CRYPTO_VALIDATE_ALERTS", "false")
        self._orig_plans_file = plans_cfg.PLANS_CONFIG_FILE
        self._orig_http_client = state.http_client
        self._orig_alerts = list(storage.ALERTS_DB)
        self._orig_profiles = dict(storage.USER_PROFILES_DB)

        config.DATA_DIR = self._tmp_dir.name
        config.API_KEY = TEST_API_KEY
        security.API_KEY = TEST_API_KEY
        config.AUTH_ENFORCE = True
        config.CRYPTO_VALIDATE_ALERTS = "false"
        plans_cfg.PLANS_CONFIG_FILE = os.path.join(self._tmp_dir.name, "plans_config.json")
        plans_cfg.reset_plans_config_cache_for_testing()
        accounts.reset_cache_for_testing()
        state.http_client = None
        storage.ALERTS_DB[:] = []
        storage.USER_PROFILES_DB.clear()

        self._patches = [
            patch.object(alerts_mod, "save_alerts_to_disk_async", AsyncMock()),
            patch.object(alerts_mod, "save_user_profiles_to_disk_async", AsyncMock()),
            patch.object(alerts_mod, "send_telegram_alert", AsyncMock()),
        ]
        for p in self._patches:
            p.start()

        self.app = FastAPI()
        self.app.include_router(alerts_mod.router)
        self.client = TestClient(self.app)

    def tearDown(self) -> None:
        for p in reversed(self._patches):
            p.stop()
        storage.ALERTS_DB[:] = self._orig_alerts
        storage.USER_PROFILES_DB.clear()
        storage.USER_PROFILES_DB.update(self._orig_profiles)
        state.http_client = self._orig_http_client
        config.DATA_DIR = self._orig_data_dir
        config.API_KEY = self._orig_api_key
        security.API_KEY = self._orig_sec_key
        config.AUTH_ENFORCE = self._orig_auth_enforce
        config.CRYPTO_VALIDATE_ALERTS = self._orig_crypto_val
        plans_cfg.PLANS_CONFIG_FILE = self._orig_plans_file
        plans_cfg.reset_plans_config_cache_for_testing()
        accounts.reset_cache_for_testing()
        self._tmp_dir.cleanup()

    def _create_account_and_session(self, google_sub: str) -> tuple[str, dict]:
        import asyncio

        async def _setup() -> tuple[str, str]:
            acct_id, _ = await accounts.get_or_create_account_for_identity(
                "google",
                google_sub,
                email=f"{google_sub}@example.com",
            )
            tok = await accounts.create_session(acct_id)
            return acct_id, tok

        acct_id, tok = asyncio.run(_setup())
        headers = {
            "X-API-Key": TEST_API_KEY,
            "Authorization": f"Bearer {tok}",
        }
        return acct_id, headers

    def test_free_first_two_telegram_alerts_succeed_third_returns_403(self) -> None:
        acct_id, headers = self._create_account_and_session("tg_free_sub_1")
        with patch.object(billing_cb, "get_entitlement", return_value={"tier": "free"}):
            r1 = self.client.post("/api/alerts", headers=headers, json=_alert_payload("a1", acct_id))
            r2 = self.client.post("/api/alerts", headers=headers, json=_alert_payload("a2", acct_id))
            r3 = self.client.post("/api/alerts", headers=headers, json=_alert_payload("a3", acct_id))
            r_edit = self.client.post("/api/alerts", headers=headers, json=_alert_payload("a1", acct_id))
            r_no_tg = self.client.post(
                "/api/alerts",
                headers=headers,
                json=_alert_payload("a4_notg", acct_id, telegram_chat_id=None),
            )

        self.assertEqual(r1.status_code, 200)
        self.assertEqual(r2.status_code, 200)
        self.assertEqual(r3.status_code, 403)
        self.assertEqual(r3.json()["detail"], {"status": "telegram_alert_limit", "limit": 2})
        self.assertEqual(r_edit.status_code, 200)
        self.assertEqual(r_no_tg.status_code, 200)

    def test_user_default_guest_behaves_like_free(self) -> None:
        headers = {"X-API-Key": TEST_API_KEY}
        with patch.object(billing_cb, "get_entitlement", side_effect=AssertionError("should not be called for guest")):
            r1 = self.client.post("/api/alerts", headers=headers, json=_alert_payload("g1", "user_default"))
            r2 = self.client.post("/api/alerts", headers=headers, json=_alert_payload("g2", "user_default"))
            r3 = self.client.post("/api/alerts", headers=headers, json=_alert_payload("g3", "user_default"))

        self.assertEqual(r1.status_code, 200)
        self.assertEqual(r2.status_code, 200)
        self.assertEqual(r3.status_code, 403)
        self.assertEqual(r3.json()["detail"], {"status": "telegram_alert_limit", "limit": 2})

    def test_plus_and_premium_have_no_telegram_alert_cap(self) -> None:
        for tier in ("plus", "premium"):
            with self.subTest(tier=tier):
                storage.ALERTS_DB[:] = []
                acct_id, headers = self._create_account_and_session(f"tg_{tier}_sub")
                with patch.object(billing_cb, "get_entitlement", return_value={"tier": tier}):
                    for idx in range(1, 5):
                        res = self.client.post(
                            "/api/alerts",
                            headers=headers,
                            json=_alert_payload(f"{tier}_a{idx}", acct_id),
                        )
                        self.assertEqual(res.status_code, 200)

    def test_allow_telegram_alerts_false_rejects_first_alert(self) -> None:
        acct_id, headers = self._create_account_and_session("tg_disabled_sub")
        plans_cfg.update_plans_config({"free": {"allow_telegram_alerts": False}})
        with patch.object(billing_cb, "get_entitlement", return_value={"tier": "free"}):
            res = self.client.post("/api/alerts", headers=headers, json=_alert_payload("d1", acct_id))

        self.assertEqual(res.status_code, 403)
        self.assertEqual(res.json()["detail"], {"status": "telegram_alert_limit", "limit": 0})

    def test_get_entitlement_exception_fails_open_on_create(self) -> None:
        acct_id, headers = self._create_account_and_session("tg_failopen_sub")
        with patch.object(billing_cb, "get_entitlement", side_effect=RuntimeError("entitlement store error")):
            for idx in range(1, 4):
                res = self.client.post(
                    "/api/alerts",
                    headers=headers,
                    json=_alert_payload(f"fo_a{idx}", acct_id),
                )
                self.assertEqual(res.status_code, 200)


@unittest.skipUnless(_HAS_FASTAPI, "fastapi/httpx not installed in this environment")
class TestTelegramFreeQuotaChecker(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp_dir = tempfile.TemporaryDirectory()
        self._orig_plans_file = plans_cfg.PLANS_CONFIG_FILE
        self._orig_alerts = list(storage.ALERTS_DB)

        plans_cfg.PLANS_CONFIG_FILE = os.path.join(self._tmp_dir.name, "plans_config.json")
        plans_cfg.reset_plans_config_cache_for_testing()
        checker.ALERTS_DB[:] = []

    def tearDown(self) -> None:
        checker.ALERTS_DB[:] = self._orig_alerts
        plans_cfg.PLANS_CONFIG_FILE = self._orig_plans_file
        plans_cfg.reset_plans_config_cache_for_testing()
        self._tmp_dir.cleanup()

    def _resolve(self, alert: Alert, user_prof: dict | None = None) -> str:
        self.assertTrue(
            hasattr(checker, "_resolve_telegram_chat_id_for_alert"),
            "TG-FREE1_checker.diff is not applied: _resolve_telegram_chat_id_for_alert missing",
        )
        return checker._resolve_telegram_chat_id_for_alert(alert, user_prof or {})

    def test_free_sends_only_two_oldest_by_created_at_then_id(self) -> None:
        a_newest = _make_alert("id_c", created_at="2026-01-03T00:00:00Z")
        a_oldest = _make_alert("id_b", created_at="2026-01-01T00:00:00Z")
        a_second = _make_alert("id_a", created_at="2026-01-02T00:00:00Z")
        checker.ALERTS_DB[:] = [a_newest, a_oldest, a_second]

        with patch.object(billing_cb, "get_entitlement", return_value={"tier": "free"}):
            self.assertEqual(self._resolve(a_oldest), CHAT_ID)
            self.assertEqual(self._resolve(a_second), CHAT_ID)
            self.assertEqual(self._resolve(a_newest), "")

        # Tie-breaker on identical created_at uses id ascending.
        t1 = _make_alert("id_b", created_at="2026-01-01T00:00:00Z")
        t2 = _make_alert("id_a", created_at="2026-01-01T00:00:00Z")
        t3 = _make_alert("id_c", created_at="2026-01-01T00:00:00Z")
        checker.ALERTS_DB[:] = [t3, t1, t2]

        with patch.object(billing_cb, "get_entitlement", return_value={"tier": "free"}):
            self.assertEqual(self._resolve(t2), CHAT_ID)
            self.assertEqual(self._resolve(t1), CHAT_ID)
            self.assertEqual(self._resolve(t3), "")

    def test_firing_one_shot_alert_counted_even_when_is_active_false(self) -> None:
        # 1st alert just flipped is_active=False by One-Shot logic -> still allowed.
        a1 = _make_alert("a1", created_at="2026-01-01T00:00:00Z", is_active=False)
        a2 = _make_alert("a2", created_at="2026-01-02T00:00:00Z", is_active=True)
        checker.ALERTS_DB[:] = [a1, a2]
        with patch.object(billing_cb, "get_entitlement", return_value={"tier": "free"}):
            self.assertEqual(self._resolve(a1), CHAT_ID)
            self.assertEqual(self._resolve(a2), CHAT_ID)

        # 3rd alert firing after downgrade (is_active=False) -> still counted and capped.
        a1_act = _make_alert("a1", created_at="2026-01-01T00:00:00Z", is_active=True)
        a3_fire = _make_alert("a3", created_at="2026-01-03T00:00:00Z", is_active=False)
        checker.ALERTS_DB[:] = [a1_act, a2, a3_fire]
        with patch.object(billing_cb, "get_entitlement", return_value={"tier": "free"}):
            self.assertEqual(self._resolve(a3_fire), "")

    def test_alert_outside_alerts_db_is_counted(self) -> None:
        # Empty ALERTS_DB (like test_iran_bourse_messages.py calling evaluate_ready_alerts directly).
        orphan = _make_alert("orphan_1", user_id="u1", created_at="", is_active=False)
        checker.ALERTS_DB[:] = []
        with patch.object(billing_cb, "get_entitlement", return_value={"tier": "free"}):
            self.assertEqual(self._resolve(orphan), CHAT_ID)

        # Newer orphan beyond 2 active alerts in ALERTS_DB is still capped.
        a1 = _make_alert("a1", created_at="2026-01-01T00:00:00Z", is_active=True)
        a2 = _make_alert("a2", created_at="2026-01-02T00:00:00Z", is_active=True)
        orphan_new = _make_alert("a3", created_at="2026-01-03T00:00:00Z", is_active=False)
        checker.ALERTS_DB[:] = [a1, a2]
        with patch.object(billing_cb, "get_entitlement", return_value={"tier": "free"}):
            self.assertEqual(self._resolve(orphan_new), "")

        # Older orphan wins a slot among the oldest 2.
        orphan_old = _make_alert("a0", created_at="2025-12-31T00:00:00Z", is_active=False)
        checker.ALERTS_DB[:] = [a1, a2]
        with patch.object(billing_cb, "get_entitlement", return_value={"tier": "free"}):
            self.assertEqual(self._resolve(orphan_old), CHAT_ID)

    def test_plus_and_premium_unlimited_delivery(self) -> None:
        alerts = [_make_alert(f"a{i}", created_at=f"2026-01-0{i}T00:00:00Z") for i in range(1, 6)]
        checker.ALERTS_DB[:] = alerts
        for tier in ("plus", "premium"):
            with self.subTest(tier=tier):
                with patch.object(billing_cb, "get_entitlement", return_value={"tier": tier}):
                    for a in alerts:
                        self.assertEqual(self._resolve(a), CHAT_ID)

    def test_user_default_guest_capped_like_free(self) -> None:
        alerts = [
            _make_alert(f"g{i}", user_id="user_default", created_at=f"2026-01-0{i}T00:00:00Z")
            for i in range(1, 4)
        ]
        checker.ALERTS_DB[:] = alerts
        with patch.object(billing_cb, "get_entitlement", side_effect=AssertionError("should not be called for guest")):
            self.assertEqual(self._resolve(alerts[0]), CHAT_ID)
            self.assertEqual(self._resolve(alerts[1]), CHAT_ID)
            self.assertEqual(self._resolve(alerts[2]), "")

    def test_allow_telegram_alerts_false_blocks_all_delivery(self) -> None:
        a1 = _make_alert("a1", created_at="2026-01-01T00:00:00Z")
        checker.ALERTS_DB[:] = [a1]
        plans_cfg.update_plans_config({"free": {"allow_telegram_alerts": False}})
        with patch.object(billing_cb, "get_entitlement", return_value={"tier": "free"}):
            self.assertEqual(self._resolve(a1), "")

    def test_get_entitlement_exception_fails_open(self) -> None:
        alerts = [_make_alert(f"fo{i}", created_at=f"2026-01-0{i}T00:00:00Z") for i in range(1, 4)]
        checker.ALERTS_DB[:] = alerts
        with patch.object(billing_cb, "get_entitlement", side_effect=RuntimeError("entitlement read failed")):
            self.assertEqual(self._resolve(alerts[2]), CHAT_ID)


if __name__ == "__main__":
    unittest.main()
