"""Phase AC2b tests: Session dependencies, /api/auth/logout, GET/DELETE /api/account."""

from __future__ import annotations

from unittest.mock import AsyncMock

import pytest
from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient

import app.accounts as accounts
import app.config as config
import app.notifier.journal as journal_mod
import app.notifier.outbox as outbox_mod
import app.routes.auth as auth_mod
import app.routes.devices as devices_mod
import app.security as security
import app.storage as storage
from app.models import Alert

TEST_API_KEY = "test_ac2b_api_key_0000"


def _build_client() -> TestClient:
    app = FastAPI()
    app.include_router(auth_mod.router)
    return TestClient(app)


def _make_alert(alert_id: str, user_id: str, fcm_token: str = "tok_1") -> Alert:
    return Alert(
        id=alert_id,
        user_id=user_id,
        fcm_token=fcm_token,
        symbol="BTCUSDT",
        exchange="binance",
        target_price=80000.0,
        condition="ABOVE",
        check_interval_seconds=60,
        trigger_mode="oneShot",
        condition_type="priceThreshold",
        direction="above",
        is_active=True,
        created_at="2026-12-01T00:00:00Z",
    )


@pytest.fixture(autouse=True)
def _isolate_ac2b(tmp_path, monkeypatch):
    monkeypatch.setattr(config, "DATA_DIR", str(tmp_path))
    monkeypatch.setattr(config, "API_KEY", TEST_API_KEY)
    monkeypatch.setattr(security, "API_KEY", TEST_API_KEY)
    monkeypatch.setattr(auth_mod, "save_alerts_to_disk_async", AsyncMock())
    monkeypatch.setattr(auth_mod, "save_user_profiles_to_disk_async", AsyncMock())
    monkeypatch.setattr(outbox_mod, "_save_outbox", AsyncMock())
    monkeypatch.setattr(journal_mod, "_save_journal", lambda: None)
    monkeypatch.setattr(devices_mod, "save_device_health_to_disk", lambda: None)

    accounts.reset_cache_for_testing()
    auth_mod.reset_auth_rate_limits_for_testing()
    monkeypatch.setattr(accounts, "_now_fn", lambda: 1_750_000_000.0)

    saved_outbox = dict(outbox_mod.OUTBOX)
    saved_journal = dict(journal_mod.JOURNAL)
    saved_health = dict(devices_mod.DEVICE_HEALTH)
    outbox_mod.OUTBOX.clear()
    journal_mod.JOURNAL.clear()
    devices_mod.DEVICE_HEALTH.clear()

    yield

    outbox_mod.OUTBOX.clear()
    outbox_mod.OUTBOX.update(saved_outbox)
    journal_mod.JOURNAL.clear()
    journal_mod.JOURNAL.update(saved_journal)
    devices_mod.DEVICE_HEALTH.clear()
    devices_mod.DEVICE_HEALTH.update(saved_health)
    accounts.reset_cache_for_testing()


class TestAuthSessionAC2b:
    def test_server_registers_session_routes(self):
        import server as server_mod

        client = TestClient(server_mod.app)
        assert client.get("/api/account").status_code == 401
        assert client.post("/api/auth/logout").status_code == 401
        assert client.delete("/api/account").status_code == 401

    @pytest.mark.asyncio
    async def test_require_and_optional_session_edge_cases(self):
        acct_id, _ = await accounts.get_or_create_account_for_identity("google", "s_dep", email="alice@gmail.com")
        valid_tok = await accounts.create_session(acct_id)

        assert await security.optional_session(None) is None
        assert await security.optional_session("") is None
        assert await security.optional_session(f"Bearer {valid_tok}") == acct_id
        assert await security.require_session(f"Bearer {valid_tok}") == acct_id

        with pytest.raises(HTTPException) as exc1:
            await security.optional_session("Bearer wrong_tok")
        assert exc1.value.status_code == 401

        with pytest.raises(HTTPException) as exc2:
            await security.require_session(None)
        assert exc2.value.status_code == 401

    @pytest.mark.asyncio
    async def test_get_account_masks_email_and_logout_revokes_session(self):
        acct_id, _ = await accounts.get_or_create_account_for_identity("google", "s_get", email="AliceTrader@gmail.com")
        await accounts.link_identity(acct_id, "telegram", "556677", username="alice_tg")
        tok = await accounts.create_session(acct_id)

        client = _build_client()

        # Missing Bearer -> 401
        r_no_auth = client.get("/api/account", headers={"X-API-Key": TEST_API_KEY})
        assert r_no_auth.status_code == 401

        # Wrong Bearer -> 401
        r_bad_auth = client.get(
            "/api/account",
            headers={"X-API-Key": TEST_API_KEY, "Authorization": "Bearer invalid_token"},
        )
        assert r_bad_auth.status_code == 401

        # Valid session -> returns masked email and providers
        r_ok = client.get(
            "/api/account",
            headers={"X-API-Key": TEST_API_KEY, "Authorization": f"Bearer {tok}"},
        )
        assert r_ok.status_code == 200
        assert r_ok.headers.get("cache-control") == "no-store"
        data = r_ok.json()
        assert data["acct_id"] == acct_id
        assert "alicetrader@gmail.com" not in r_ok.text.lower()
        google_entry = next(p for p in data["providers"] if p["provider"] == "google")
        assert google_entry["email_masked"] == "a***@gmail.com"

        # Expired session -> 401
        fake_now = [1_750_000_000.0 + (181 * 86400)]
        accounts._now_fn = lambda: fake_now[0]
        r_exp = client.get(
            "/api/account",
            headers={"X-API-Key": TEST_API_KEY, "Authorization": f"Bearer {tok}"},
        )
        assert r_exp.status_code == 401

        # Fresh session logout revokes only that session
        accounts._now_fn = lambda: 1_750_000_000.0
        tok2 = await accounts.create_session(acct_id)
        r_logout = client.post(
            "/api/auth/logout",
            headers={"X-API-Key": TEST_API_KEY, "Authorization": f"Bearer {tok2}"},
        )
        assert r_logout.status_code == 200
        assert r_logout.json() == {"status": "logged_out"}

        r_after = client.get(
            "/api/account",
            headers={"X-API-Key": TEST_API_KEY, "Authorization": f"Bearer {tok2}"},
        )
        assert r_after.status_code == 401

    @pytest.mark.asyncio
    async def test_delete_account_cleans_only_target_account_and_preserves_others(self, monkeypatch):
        acct_a, _ = await accounts.get_or_create_account_for_identity("google", "sub_a", email="a@example.com")
        acct_b, _ = await accounts.get_or_create_account_for_identity("google", "sub_b", email="b@example.com")
        tok_a = await accounts.create_session(acct_a)
        tok_b = await accounts.create_session(acct_b)

        alerts_list = [
            _make_alert("a1", acct_a, "fcm_a"),
            _make_alert("a2", acct_a, "fcm_a"),
            _make_alert("b1", acct_b, "fcm_b"),
            _make_alert("g1", "user_default", "fcm_guest"),
        ]
        monkeypatch.setattr(storage, "ALERTS_DB", alerts_list)
        orig_list_id = id(storage.ALERTS_DB)

        profiles_map = {
            acct_a: {"user_id": acct_a, "telegram_chat_id": "111", "is_connected": True},
            acct_b: {"user_id": acct_b, "telegram_chat_id": "222", "is_connected": True},
            "user_default": {"user_id": "user_default", "telegram_chat_id": "333", "is_connected": True},
        }
        monkeypatch.setattr(storage, "USER_PROFILES_DB", profiles_map)

        outbox_mod.OUTBOX["d_a"] = {"id": "d_a", "alert_id": "a1", "user_id": acct_a, "token": "fcm_a"}
        outbox_mod.OUTBOX["d_b"] = {"id": "d_b", "alert_id": "b1", "user_id": acct_b, "token": "fcm_b"}
        journal_mod.JOURNAL["d_a"] = {"alert_id": "a1", "state": "queued"}
        journal_mod.JOURNAL["d_b"] = {"alert_id": "b1", "state": "sent"}
        devices_mod.DEVICE_HEALTH[acct_a] = {"user_id": acct_a}
        devices_mod.DEVICE_HEALTH[acct_b] = {"user_id": acct_b}

        client = _build_client()
        r_del = client.delete(
            "/api/account",
            headers={"X-API-Key": TEST_API_KEY, "Authorization": f"Bearer {tok_a}"},
        )
        assert r_del.status_code == 200
        assert r_del.json() == {"status": "deleted"}

        # Account A data removed, ALERTS_DB list identity preserved
        assert id(storage.ALERTS_DB) == orig_list_id
        assert [a.id for a in storage.ALERTS_DB] == ["b1", "g1"]
        assert acct_a not in storage.USER_PROFILES_DB
        assert acct_b in storage.USER_PROFILES_DB
        assert "user_default" in storage.USER_PROFILES_DB
        assert "d_a" not in outbox_mod.OUTBOX and "d_b" in outbox_mod.OUTBOX
        assert "d_a" not in journal_mod.JOURNAL and "d_b" in journal_mod.JOURNAL
        assert acct_a not in devices_mod.DEVICE_HEALTH and acct_b in devices_mod.DEVICE_HEALTH

        # Account A token invalid; Account B token still works
        assert client.get(
            "/api/account",
            headers={"X-API-Key": TEST_API_KEY, "Authorization": f"Bearer {tok_a}"},
        ).status_code == 401
        assert client.get(
            "/api/account",
            headers={"X-API-Key": TEST_API_KEY, "Authorization": f"Bearer {tok_b}"},
        ).status_code == 200
