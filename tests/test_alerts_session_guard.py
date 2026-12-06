"""Phase AC4a tests: Mandatory session enforcement for non-guest user_id across alerts routes."""

from __future__ import annotations

from unittest.mock import AsyncMock

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

import app.accounts as accounts
import app.config as config
import app.routes.alerts as alerts_mod
import app.security as security
import app.storage as storage
from app.models import Alert

TEST_API_KEY = "test_ac4a_api_key_0000"
GUEST_FCM = "guest_device_fcm_token_" + ("g" * 30)
FCM_A = "account_a_fcm_token_" + ("a" * 30)
FCM_B = "account_b_fcm_token_" + ("b" * 30)


def _build_client() -> TestClient:
    app = FastAPI()
    app.include_router(alerts_mod.router)
    return TestClient(app)


def _make_alert(
    alert_id: str,
    user_id: str,
    fcm_token: str,
    symbol: str = "BTCUSDT",
    target_price: float = 70000.0,
) -> Alert:
    return Alert(
        id=alert_id,
        user_id=user_id,
        fcm_token=fcm_token,
        symbol=symbol,
        exchange="binance",
        target_price=target_price,
        condition="ABOVE",
        condition_type="priceThreshold",
        direction="above",
        is_active=True,
    )


def _create_payload(alert_id: str, user_id: str, fcm_token: str) -> dict:
    return {
        "id": alert_id,
        "user_id": user_id,
        "exchange": "binance",
        "symbol": "BTCUSDT",
        "target_price": 85000.0,
        "condition": "ABOVE",
        "fcm_token": fcm_token,
    }


def _sync_payload(alert_id: str, user_id: str, fcm_token: str, sync_mode: str = "mirror") -> dict:
    return {
        "user_id": user_id,
        "fcm_token": fcm_token,
        "sync_mode": sync_mode,
        "alerts": [
            {
                "id": alert_id,
                "exchange": "binance",
                "symbol": "BTCUSDT",
                "target_price": 85000.0,
                "condition": "ABOVE",
                "condition_type": "priceThreshold",
                "is_active": True,
                "fcm_token": fcm_token,
            }
        ],
    }


@pytest.fixture(autouse=True)
def _isolate_ac4a(tmp_path, monkeypatch):
    monkeypatch.setattr(config, "DATA_DIR", str(tmp_path))
    monkeypatch.setattr(config, "API_KEY", TEST_API_KEY)
    monkeypatch.setattr(config, "AUTH_ENFORCE", True)
    monkeypatch.setattr(config, "CRYPTO_VALIDATE_ALERTS", "false")
    monkeypatch.setattr(security, "API_KEY", TEST_API_KEY)
    monkeypatch.setattr(storage, "ALERTS_DB", [])
    monkeypatch.setattr(storage, "USER_PROFILES_DB", {})
    monkeypatch.setattr(alerts_mod, "save_alerts_to_disk_async", AsyncMock())
    monkeypatch.setattr(alerts_mod, "save_user_profiles_to_disk_async", AsyncMock())

    accounts.reset_cache_for_testing()
    monkeypatch.setattr(accounts, "_now_fn", lambda: 1_750_000_000.0)
    yield
    accounts.reset_cache_for_testing()


class TestAlertsSessionGuardAC4a:
    @pytest.mark.asyncio
    async def test_guest_user_default_remains_unauthenticated(self):
        client = _build_client()
        headers = {"X-API-Key": TEST_API_KEY}

        r_create = client.post(
            "/api/alerts",
            headers=headers,
            json=_create_payload("g_alert_1", "user_default", GUEST_FCM),
        )
        assert r_create.status_code == 200
        assert r_create.json()["user_id"] == "user_default"

        r_get = client.get(f"/api/alerts/user_default?fcm_token={GUEST_FCM}", headers=headers)
        assert r_get.status_code == 200
        assert [a["id"] for a in r_get.json()] == ["g_alert_1"]

        r_sync = client.post(
            "/api/alerts/sync",
            headers=headers,
            json=_sync_payload("g_alert_2", "user_default", GUEST_FCM, "mirror"),
        )
        assert r_sync.status_code == 200
        assert [a.id for a in storage.ALERTS_DB] == ["g_alert_2"]

        r_del_one = client.delete("/api/alerts/g_alert_2", headers=headers)
        assert r_del_one.status_code == 200
        assert len(storage.ALERTS_DB) == 0

        storage.ALERTS_DB.append(_make_alert("g_alert_3", "user_default", GUEST_FCM))
        r_clear = client.delete(f"/api/alerts?fcm_token={GUEST_FCM}", headers=headers)
        assert r_clear.status_code == 200
        assert len(storage.ALERTS_DB) == 0

    @pytest.mark.asyncio
    async def test_non_guest_without_session_rejected_with_403(self):
        acct_a, _ = await accounts.get_or_create_account_for_identity("google", "sub_a", email="a@gmail.com")
        storage.ALERTS_DB.append(_make_alert("acct_a_alert_1", acct_a, FCM_A))

        client = _build_client()
        headers = {"X-API-Key": TEST_API_KEY}

        r1 = client.post("/api/alerts", headers=headers, json=_create_payload("new_a", acct_a, FCM_A))
        assert r1.status_code == 403
        assert r1.json()["detail"]["status"] == "auth_required"

        r2 = client.post("/api/alerts/sync", headers=headers, json=_sync_payload("new_a", acct_a, FCM_A))
        assert r2.status_code == 403
        assert r2.json()["detail"]["status"] == "auth_required"

        r3 = client.get(f"/api/alerts/{acct_a}", headers=headers)
        assert r3.status_code == 403
        assert r3.json()["detail"]["status"] == "auth_required"

        r4 = client.delete(f"/api/alerts?user_id={acct_a}", headers=headers)
        assert r4.status_code == 403
        assert r4.json()["detail"]["status"] == "auth_required"

        r5 = client.delete("/api/alerts/acct_a_alert_1", headers=headers)
        assert r5.status_code == 403
        assert r5.json()["detail"]["status"] == "auth_required"
        assert len(storage.ALERTS_DB) == 1

    @pytest.mark.asyncio
    async def test_valid_session_allows_own_account_and_rejects_other_account(self):
        acct_a, _ = await accounts.get_or_create_account_for_identity("google", "sub_a", email="a@gmail.com")
        acct_b, _ = await accounts.get_or_create_account_for_identity("google", "sub_b", email="b@gmail.com")
        tok_a = await accounts.create_session(acct_a)

        storage.ALERTS_DB.append(_make_alert("alert_b_1", acct_b, FCM_B))

        client = _build_client()
        headers_a = {"X-API-Key": TEST_API_KEY, "Authorization": f"Bearer {tok_a}"}

        # Own account works
        r_ok_create = client.post(
            "/api/alerts",
            headers=headers_a,
            json=_create_payload("alert_a_1", acct_a, FCM_A),
        )
        assert r_ok_create.status_code == 200
        assert r_ok_create.json()["user_id"] == acct_a

        r_ok_get = client.get(f"/api/alerts/{acct_a}", headers=headers_a)
        assert r_ok_get.status_code == 200
        assert [a["id"] for a in r_ok_get.json()] == ["alert_a_1"]

        r_ok_sync = client.post(
            "/api/alerts/sync",
            headers=headers_a,
            json=_sync_payload("alert_a_2", acct_a, FCM_A, "mirror"),
        )
        assert r_ok_sync.status_code == 200

        # Account A impersonating Account B -> 403 everywhere
        r_bad_create = client.post(
            "/api/alerts",
            headers=headers_a,
            json=_create_payload("impersonate_b", acct_b, FCM_A),
        )
        assert r_bad_create.status_code == 403

        r_bad_sync = client.post(
            "/api/alerts/sync",
            headers=headers_a,
            json=_sync_payload("impersonate_b", acct_b, FCM_A),
        )
        assert r_bad_sync.status_code == 403

        r_bad_get = client.get(f"/api/alerts/{acct_b}", headers=headers_a)
        assert r_bad_get.status_code == 403

        r_bad_clear = client.delete(f"/api/alerts?user_id={acct_b}", headers=headers_a)
        assert r_bad_clear.status_code == 403

        # Account A deleting Account B's alert ID -> 403 (and nonexistent -> 404)
        r_bad_del = client.delete("/api/alerts/alert_b_1", headers=headers_a)
        assert r_bad_del.status_code == 403

        r_missing_del = client.delete("/api/alerts/does_not_exist", headers=headers_a)
        assert r_missing_del.status_code == 404

        # Account A cannot overwrite Account B's alert ID via POST /api/alerts or sync
        r_overwrite = client.post(
            "/api/alerts",
            headers=headers_a,
            json=_create_payload("alert_b_1", acct_a, FCM_A),
        )
        assert r_overwrite.status_code == 403

        # Account B's alert remains completely untouched
        assert any(a.id == "alert_b_1" and a.user_id == acct_b for a in storage.ALERTS_DB)

        # Own delete succeeds
        r_ok_del = client.delete("/api/alerts/alert_a_2", headers=headers_a)
        assert r_ok_del.status_code == 200
        assert not any(a.id == "alert_a_2" for a in storage.ALERTS_DB)

    @pytest.mark.asyncio
    async def test_expired_or_invalid_session_returns_401(self, monkeypatch):
        now_box = [1_750_000_000.0]
        monkeypatch.setattr(accounts, "_now_fn", lambda: now_box[0])
        acct_a, _ = await accounts.get_or_create_account_for_identity("google", "sub_exp", email="e@gmail.com")
        tok_a = await accounts.create_session(acct_a, ttl_days=1)

        now_box[0] += 86400 + 10  # expire session

        client = _build_client()
        for bad_header in (f"Bearer {tok_a}", "Bearer invalid_random_token"):
            headers = {"X-API-Key": TEST_API_KEY, "Authorization": bad_header}
            assert client.get(f"/api/alerts/{acct_a}", headers=headers).status_code == 401
            assert client.post("/api/alerts", headers=headers, json=_create_payload("x", acct_a, FCM_A)).status_code == 401
            assert client.post("/api/alerts/sync", headers=headers, json=_sync_payload("x", acct_a, FCM_A)).status_code == 401
            assert client.delete(f"/api/alerts?user_id={acct_a}", headers=headers).status_code == 401
            assert client.delete("/api/alerts/x", headers=headers).status_code == 401

    @pytest.mark.asyncio
    async def test_sync_mirror_account_a_does_not_delete_account_b_or_guest(self):
        acct_a, _ = await accounts.get_or_create_account_for_identity("google", "sub_ma", email="ma@gmail.com")
        acct_b, _ = await accounts.get_or_create_account_for_identity("google", "sub_mb", email="mb@gmail.com")
        tok_a = await accounts.create_session(acct_a)

        # Even if Account B and Guest previously held the same FCM token on disk,
        # Account A's mirror sync must ONLY replace Account A's alerts.
        storage.ALERTS_DB[:] = [
            _make_alert("old_a", acct_a, FCM_A),
            _make_alert("keep_b", acct_b, FCM_A),
            _make_alert("keep_guest", "user_default", FCM_A),
        ]

        client = _build_client()
        headers_a = {"X-API-Key": TEST_API_KEY, "Authorization": f"Bearer {tok_a}"}
        r_sync = client.post(
            "/api/alerts/sync",
            headers=headers_a,
            json=_sync_payload("new_a", acct_a, FCM_A, "mirror"),
        )
        assert r_sync.status_code == 200

        ids_by_owner = {(a.user_id, a.id) for a in storage.ALERTS_DB}
        assert (acct_a, "new_a") in ids_by_owner
        assert (acct_a, "old_a") not in ids_by_owner
        assert (acct_b, "keep_b") in ids_by_owner
        assert ("user_default", "keep_guest") in ids_by_owner

    def test_auth_enforce_zero_rollback_allows_legacy_without_session(self, monkeypatch):
        monkeypatch.setattr(config, "AUTH_ENFORCE", False)
        client = _build_client()
        headers = {"X-API-Key": TEST_API_KEY}

        r_create = client.post(
            "/api/alerts",
            headers=headers,
            json=_create_payload("legacy_1", "legacy_user_email@example.com", FCM_A),
        )
        assert r_create.status_code == 200

        r_get = client.get("/api/alerts/legacy_user_email@example.com", headers=headers)
        assert r_get.status_code == 200
        assert [a["id"] for a in r_get.json()] == ["legacy_1"]
