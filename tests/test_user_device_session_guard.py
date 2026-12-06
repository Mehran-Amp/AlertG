"""Phase AC4c tests: Mandatory session guard on user telegram profile and device health routes."""

from __future__ import annotations

from unittest.mock import AsyncMock

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

import app.accounts as accounts
import app.config as config
import app.routes.devices as devices_mod
import app.routes.user as user_mod
import app.security as security
import app.storage as storage

TEST_API_KEY = "test_ac4c_api_key_0000"


def _build_client() -> TestClient:
    app = FastAPI()
    app.include_router(user_mod.router)
    app.include_router(devices_mod.router)
    return TestClient(app)


@pytest.fixture(autouse=True)
def _isolate_ac4c(tmp_path, monkeypatch):
    monkeypatch.setattr(config, "DATA_DIR", str(tmp_path))
    monkeypatch.setattr(config, "API_KEY", TEST_API_KEY)
    monkeypatch.setattr(config, "AUTH_ENFORCE", True)
    monkeypatch.setattr(security, "API_KEY", TEST_API_KEY)
    monkeypatch.setattr(storage, "ALERTS_DB", [])
    monkeypatch.setattr(storage, "USER_PROFILES_DB", {})
    monkeypatch.setattr(user_mod, "save_alerts_to_disk_async", AsyncMock())
    monkeypatch.setattr(user_mod, "save_user_profiles_to_disk_async", AsyncMock())
    monkeypatch.setattr(devices_mod, "DEVICE_HEALTH_FILE", str(tmp_path / "device_health.json"))
    monkeypatch.setattr(devices_mod, "save_device_health_to_disk", lambda: None)

    saved_health = dict(devices_mod.DEVICE_HEALTH)
    devices_mod.DEVICE_HEALTH.clear()
    accounts.reset_cache_for_testing()
    monkeypatch.setattr(accounts, "_now_fn", lambda: 1_750_000_000.0)
    yield
    devices_mod.DEVICE_HEALTH.clear()
    devices_mod.DEVICE_HEALTH.update(saved_health)
    accounts.reset_cache_for_testing()


class TestUserDeviceSessionGuardAC4c:
    def test_guest_user_default_allowed_without_session(self):
        client = _build_client()
        headers = {"X-API-Key": TEST_API_KEY}

        r_tg_post = client.post(
            "/api/user/user_default/telegram",
            headers=headers,
            json={"chat_id": "123456789", "is_connected": True},
        )
        assert r_tg_post.status_code == 200
        assert r_tg_post.json()["is_connected"] is True

        r_tg_get = client.get("/api/user/user_default/telegram", headers=headers)
        assert r_tg_get.status_code == 200
        assert r_tg_get.json()["telegram_chat_id"] == "123456789"

        r_hb = client.post(
            "/api/device/heartbeat",
            headers=headers,
            json={"user_id": "user_default", "fcm_token_tail": "123456", "notifications_enabled": True},
        )
        assert r_hb.status_code == 200
        assert r_hb.json()["user_id"] == "user_default"

        r_health = client.get("/api/device/health/user_default", headers=headers)
        assert r_health.status_code == 200
        assert r_health.json()["data"]["fcm_token_tail"] == "123456"

    @pytest.mark.asyncio
    async def test_non_guest_without_session_rejected_403(self):
        acct_a, _ = await accounts.get_or_create_account_for_identity("google", "sub_u1", email="u1@gmail.com")
        client = _build_client()
        headers = {"X-API-Key": TEST_API_KEY}

        r1 = client.get(f"/api/user/{acct_a}/telegram", headers=headers)
        assert r1.status_code == 403
        assert r1.json()["detail"]["status"] == "auth_required"

        r2 = client.post(
            f"/api/user/{acct_a}/telegram",
            headers=headers,
            json={"chat_id": "123456", "is_connected": True},
        )
        assert r2.status_code == 403
        assert r2.json()["detail"]["status"] == "auth_required"

        r3 = client.post(
            "/api/device/heartbeat",
            headers=headers,
            json={"user_id": acct_a, "fcm_token_tail": "abcdef"},
        )
        assert r3.status_code == 403
        assert r3.json()["detail"]["status"] == "auth_required"

        r4 = client.get(f"/api/device/health/{acct_a}", headers=headers)
        assert r4.status_code == 403
        assert r4.json()["detail"]["status"] == "auth_required"

    @pytest.mark.asyncio
    async def test_valid_session_allows_self_and_blocks_other_account_and_invalid_returns_401(self):
        acct_a, _ = await accounts.get_or_create_account_for_identity("google", "sub_ua", email="ua@gmail.com")
        acct_b, _ = await accounts.get_or_create_account_for_identity("google", "sub_ub", email="ub@gmail.com")
        tok_a = await accounts.create_session(acct_a)

        client = _build_client()
        headers_a = {"X-API-Key": TEST_API_KEY, "Authorization": f"Bearer {tok_a}"}

        # Own routes succeed
        r_tg_set = client.post(
            f"/api/user/{acct_a}/telegram",
            headers=headers_a,
            json={"chat_id": "987654321", "is_connected": True},
        )
        assert r_tg_set.status_code == 200
        assert r_tg_set.json()["user_id"] == acct_a

        r_tg_get = client.get(f"/api/user/{acct_a}/telegram", headers=headers_a)
        assert r_tg_get.status_code == 200
        assert r_tg_get.json()["telegram_chat_id"] == "987654321"

        r_hb = client.post(
            "/api/device/heartbeat",
            headers=headers_a,
            json={"user_id": acct_a, "fcm_token_tail": "654321"},
        )
        assert r_hb.status_code == 200

        r_health = client.get(f"/api/device/health/{acct_a}", headers=headers_a)
        assert r_health.status_code == 200
        assert r_health.json()["data"]["fcm_token_tail"] == "654321"

        # Account A requesting Account B's resources -> 403
        assert client.get(f"/api/user/{acct_b}/telegram", headers=headers_a).status_code == 403
        assert client.post(
            f"/api/user/{acct_b}/telegram",
            headers=headers_a,
            json={"chat_id": "111222", "is_connected": True},
        ).status_code == 403
        assert client.post(
            "/api/device/heartbeat",
            headers=headers_a,
            json={"user_id": acct_b, "fcm_token_tail": "000000"},
        ).status_code == 403
        assert client.get(f"/api/device/health/{acct_b}", headers=headers_a).status_code == 403

        # Invalid Bearer token -> 401
        headers_bad = {"X-API-Key": TEST_API_KEY, "Authorization": "Bearer expired_or_invalid"}
        assert client.get(f"/api/user/{acct_a}/telegram", headers=headers_bad).status_code == 401
        assert client.post(
            f"/api/user/{acct_a}/telegram",
            headers=headers_bad,
            json={"chat_id": "111222", "is_connected": True},
        ).status_code == 401
        assert client.post(
            "/api/device/heartbeat",
            headers=headers_bad,
            json={"user_id": acct_a, "fcm_token_tail": "000000"},
        ).status_code == 401
        assert client.get(f"/api/device/health/{acct_a}", headers=headers_bad).status_code == 401
