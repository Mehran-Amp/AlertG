"""Phase AC4b tests: Secure session-bound /api/alerts/claim and login device rebind."""

from __future__ import annotations

from unittest.mock import AsyncMock

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

import app.accounts as accounts
import app.auth_telegram_state as tg_state
import app.config as config
import app.notifier.outbox as outbox_mod
import app.routes.alerts as alerts_mod
import app.routes.auth as auth_mod
import app.security as security
import app.storage as storage
import app.storage_transfer as storage_transfer
from app.models import Alert

TEST_API_KEY = "test_ac4b_api_key_0000"
GOOGLE_CLIENT_ID = "1234567890-ac4b.apps.googleusercontent.com"
FCM_A = "device_a_fcm_token_" + ("a" * 35)
FCM_B = "device_b_fcm_token_" + ("b" * 35)
FCM_C = "device_c_fcm_token_" + ("c" * 35)
FCM_OTHER = "other_guest_fcm_token_" + ("x" * 35)


def _build_client() -> TestClient:
    app = FastAPI()
    app.include_router(auth_mod.router)
    app.include_router(alerts_mod.router)
    return TestClient(app)


def _make_alert(
    alert_id: str,
    user_id: str,
    fcm_token: str,
    symbol: str = "BTCUSDT",
    target_price: float = 80000.0,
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


@pytest.fixture(autouse=True)
def _isolate_ac4b(tmp_path, monkeypatch):
    monkeypatch.setattr(config, "DATA_DIR", str(tmp_path))
    monkeypatch.setattr(config, "API_KEY", TEST_API_KEY)
    monkeypatch.setattr(config, "AUTH_ENFORCE", True)
    monkeypatch.setattr(config, "GOOGLE_CLIENT_IDS", [GOOGLE_CLIENT_ID])
    monkeypatch.setattr(config, "TELEGRAM_BOT_USERNAME", "anipricealert_test_bot")
    monkeypatch.setattr(config, "CRYPTO_VALIDATE_ALERTS", "false")
    monkeypatch.setattr(security, "API_KEY", TEST_API_KEY)
    monkeypatch.setattr(storage, "ALERTS_DB", [])
    monkeypatch.setattr(storage, "USER_PROFILES_DB", {})
    monkeypatch.setattr(alerts_mod, "save_alerts_to_disk_async", AsyncMock())
    monkeypatch.setattr(alerts_mod, "save_user_profiles_to_disk_async", AsyncMock())
    monkeypatch.setattr(auth_mod, "save_alerts_to_disk_async", AsyncMock())
    monkeypatch.setattr(auth_mod, "save_user_profiles_to_disk_async", AsyncMock())

    accounts.reset_cache_for_testing()
    tg_state.reset_cache_for_testing()
    storage_transfer.reset_cache_for_testing()
    auth_mod.reset_auth_rate_limits_for_testing()

    now_val = 1_750_000_000.0
    monkeypatch.setattr(accounts, "_now_fn", lambda: now_val)
    monkeypatch.setattr(tg_state, "_now_fn", lambda: now_val)
    monkeypatch.setattr(auth_mod, "_now_fn", lambda: now_val)
    yield
    accounts.reset_cache_for_testing()
    tg_state.reset_cache_for_testing()
    storage_transfer.reset_cache_for_testing()


class TestClaimAndRebindAC4b:
    @pytest.mark.asyncio
    async def test_claim_requires_session_and_matches_exact_fcm_only(self):
        acct_a, _ = await accounts.get_or_create_account_for_identity("google", "sub_claim_a", email="a@gmail.com")
        acct_b, _ = await accounts.get_or_create_account_for_identity("google", "sub_claim_b", email="b@gmail.com")
        tok_a = await accounts.create_session(acct_a)

        # Guest alerts for Device A, Guest alert for Device Other, and pre-existing duplicate on acct_a
        storage.ALERTS_DB[:] = [
            _make_alert("existing_on_a", acct_a, FCM_A, symbol="ETHUSDT"),
            _make_alert("existing_on_a", "user_default", FCM_A, symbol="ETHUSDT"),
            _make_alert("guest_a_1", "user_default", FCM_A),
            _make_alert("guest_other", "user_default", FCM_OTHER),
        ]

        client = _build_client()
        # No session -> 403
        r_no_sess = client.post(
            "/api/alerts/claim",
            headers={"X-API-Key": TEST_API_KEY},
            json={"fcm_token": FCM_A},
        )
        assert r_no_sess.status_code == 403

        # Bad session -> 401
        r_bad_sess = client.post(
            "/api/alerts/claim",
            headers={"X-API-Key": TEST_API_KEY, "Authorization": "Bearer bogus"},
            json={"fcm_token": FCM_A},
        )
        assert r_bad_sess.status_code == 401

        # Valid session A, even if spoofed user_id=acct_b is passed, claims ONLY into acct_a
        r_ok = client.post(
            "/api/alerts/claim",
            headers={"X-API-Key": TEST_API_KEY, "Authorization": f"Bearer {tok_a}"},
            json={"user_id": acct_b, "fcm_token": FCM_A},
        )
        assert r_ok.status_code == 200
        assert r_ok.json()["claimed_count"] == 1

        by_id = [(a.id, a.user_id) for a in storage.ALERTS_DB]
        assert by_id.count(("existing_on_a", acct_a)) == 1
        assert ("existing_on_a", "user_default") not in by_id
        assert ("guest_a_1", acct_a) in by_id
        # Mismatched FCM guest remains guest
        assert ("guest_other", "user_default") in by_id
        # Nothing assigned to spoofed acct_b
        assert not any(a.user_id == acct_b for a in storage.ALERTS_DB)

    @pytest.mark.asyncio
    async def test_claim_with_mismatched_fcm_claims_zero(self):
        acct_a, _ = await accounts.get_or_create_account_for_identity("google", "sub_mismatch", email="m@gmail.com")
        tok_a = await accounts.create_session(acct_a)
        storage.ALERTS_DB[:] = [_make_alert("guest_only", "user_default", FCM_OTHER)]

        client = _build_client()
        r = client.post(
            "/api/alerts/claim",
            headers={"X-API-Key": TEST_API_KEY, "Authorization": f"Bearer {tok_a}"},
            json={"fcm_token": FCM_A},
        )
        assert r.status_code == 200
        assert r.json()["claimed_count"] == 0
        assert storage.ALERTS_DB[0].user_id == "user_default"

    def test_google_login_new_device_rebinds_and_transfers_old_token_without_ping_pong(self, monkeypatch):
        now_sec = 1_750_000_000
        monkeypatch.setattr(
            auth_mod,
            "_verify_google_token",
            lambda _tok: {
                "aud": GOOGLE_CLIENT_ID,
                "iss": "https://accounts.google.com",
                "exp": now_sec + 3600,
                "email_verified": True,
                "sub": "google_multi_device_sub",
                "email": "multi@gmail.com",
            },
        )
        token_updates = []
        monkeypatch.setattr(
            outbox_mod,
            "on_alert_token_updated",
            lambda aid, tok: token_updates.append((aid, tok)) or 0,
        )

        client = _build_client()
        headers_api = {"X-API-Key": TEST_API_KEY}

        # 1. Login on Phone A -> creates alert with FCM_A
        r1 = client.post(
            "/api/auth/google",
            headers=headers_api,
            json={"id_token": "tok_a", "fcm_token": FCM_A},
        )
        assert r1.status_code == 200
        acct_id = r1.json()["acct_id"]
        tok_sess_a = r1.json()["session_token"]

        storage.ALERTS_DB[:] = [
            _make_alert("a_rule_1", acct_id, FCM_A, symbol="BTCUSDT"),
            _make_alert("a_rule_2", acct_id, FCM_A, symbol="ETHUSDT"),
        ]

        # Idempotent check: logging in again on Phone A does nothing
        assert token_updates == []
        r1_again = client.post(
            "/api/auth/google",
            headers=headers_api,
            json={"id_token": "tok_a", "fcm_token": FCM_A},
        )
        assert r1_again.status_code == 200
        assert storage_transfer.is_token_transferred(FCM_A) is False
        assert token_updates == []

        # 2. Login on Phone B with FCM_B -> alerts rebound to FCM_B, FCM_A marked transferred
        r2 = client.post(
            "/api/auth/google",
            headers=headers_api,
            json={"id_token": "tok_b", "fcm_token": FCM_B},
        )
        assert r2.status_code == 200
        assert r2.json()["acct_id"] == acct_id

        assert len(storage.ALERTS_DB) == 2
        assert all(a.fcm_token == FCM_B for a in storage.ALERTS_DB)
        assert len(set(a.id for a in storage.ALERTS_DB)) == 2
        assert set(token_updates) == {("a_rule_1", FCM_B), ("a_rule_2", FCM_B)}
        assert storage_transfer.is_token_transferred(FCM_A) is True
        assert storage_transfer.is_token_transferred(FCM_B) is False

        # Old Phone A's session is revoked by single-device login enforcement -> 401
        r_old_sync = client.post(
            "/api/alerts/sync",
            headers={"X-API-Key": TEST_API_KEY, "Authorization": f"Bearer {tok_sess_a}"},
            json={
                "user_id": acct_id,
                "fcm_token": FCM_A,
                "sync_mode": "mirror",
                "alerts": [],
            },
        )
        assert r_old_sync.status_code == 401
        assert r_old_sync.json()["detail"]["status"] == "session_invalid"

        # Unauthenticated sync referencing transferred FCM_A still hits 409 {"status": "transferred"}
        r_guest_old_fcm = client.post(
            "/api/alerts/sync",
            headers={"X-API-Key": TEST_API_KEY},
            json={
                "user_id": "user_default",
                "fcm_token": FCM_A,
                "sync_mode": "mirror",
                "alerts": [],
            },
        )
        assert r_guest_old_fcm.status_code == 409
        assert r_guest_old_fcm.json()["status"] == "transferred"

        # 3. User logs BACK in on Phone A -> alerts rebound back to FCM_A and FCM_A unblocked!
        token_updates.clear()
        r3 = client.post(
            "/api/auth/google",
            headers=headers_api,
            json={"id_token": "tok_back_a", "fcm_token": FCM_A},
        )
        assert r3.status_code == 200
        assert all(a.fcm_token == FCM_A for a in storage.ALERTS_DB)
        assert storage_transfer.is_token_transferred(FCM_A) is False
        assert storage_transfer.is_token_transferred(FCM_B) is True
        assert set(token_updates) == {("a_rule_1", FCM_A), ("a_rule_2", FCM_A)}

        # Phone A can sync normally again (no ping-pong)
        r_sync_a_again = client.post(
            "/api/alerts/sync",
            headers={"X-API-Key": TEST_API_KEY, "Authorization": f"Bearer {r3.json()['session_token']}"},
            json={
                "user_id": acct_id,
                "fcm_token": FCM_A,
                "sync_mode": "merge",
                "alerts": [],
            },
        )
        assert r_sync_a_again.status_code == 200

    @pytest.mark.asyncio
    async def test_telegram_login_new_device_rebinds_alerts(self):
        client = _build_client()
        headers_api = {"X-API-Key": TEST_API_KEY}

        # Device B creates Telegram login & confirms
        r_start1 = client.post("/api/auth/telegram/start", headers=headers_api).json()
        await tg_state.confirm_nonce(r_start1["nonce"], 99887766, "tg_rebind")
        r_poll1 = client.post(
            "/api/auth/telegram/poll",
            headers=headers_api,
            json={
                "nonce": r_start1["nonce"],
                "poll_secret": r_start1["poll_secret"],
                "fcm_token": FCM_B,
            },
        )
        assert r_poll1.status_code == 200
        acct_id = r_poll1.json()["acct_id"]

        storage.ALERTS_DB[:] = [_make_alert("tg_alert_1", acct_id, FCM_B)]

        # Device C logs in via Telegram with FCM_C
        r_start2 = client.post("/api/auth/telegram/start", headers=headers_api).json()
        await tg_state.confirm_nonce(r_start2["nonce"], 99887766, "tg_rebind")
        r_poll2 = client.post(
            "/api/auth/telegram/poll",
            headers=headers_api,
            json={
                "nonce": r_start2["nonce"],
                "poll_secret": r_start2["poll_secret"],
                "fcm_token": FCM_C,
            },
        )
        assert r_poll2.status_code == 200
        assert r_poll2.json()["acct_id"] == acct_id
        assert storage.ALERTS_DB[0].fcm_token == FCM_C
        assert storage_transfer.is_token_transferred(FCM_B) is True
        assert storage_transfer.is_token_transferred(FCM_C) is False
