"""Phase AC3a tests: Telegram deep-link login start, nonce state store, and poll."""

from __future__ import annotations

import json

from unittest.mock import AsyncMock

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

import app.accounts as accounts
import app.auth_telegram_state as tg_state
import app.config as config
import app.routes.auth as auth_mod
import app.security as security
import app.storage as storage
from app.models import Alert

TEST_API_KEY = "test_ac3a_api_key_0000"


def _build_client() -> TestClient:
    app = FastAPI()
    app.include_router(auth_mod.router)
    return TestClient(app)


@pytest.fixture(autouse=True)
def _isolate_ac3a(tmp_path, monkeypatch):
    monkeypatch.setattr(config, "DATA_DIR", str(tmp_path))
    monkeypatch.setattr(config, "API_KEY", TEST_API_KEY)
    monkeypatch.setattr(security, "API_KEY", TEST_API_KEY)
    monkeypatch.setattr(config, "TELEGRAM_BOT_USERNAME", "ANIPriceAlert_bot")
    monkeypatch.setattr(storage, "ALERTS_DB", [])
    monkeypatch.setattr(storage, "USER_PROFILES_DB", {})
    monkeypatch.setattr(auth_mod, "save_alerts_to_disk_async", AsyncMock())
    monkeypatch.setattr(auth_mod, "save_user_profiles_to_disk_async", AsyncMock())
    accounts.reset_cache_for_testing()
    tg_state.reset_cache_for_testing()
    auth_mod.reset_auth_rate_limits_for_testing()
    monkeypatch.setattr(auth_mod, "_now_fn", lambda: 1_750_000_000.0)
    monkeypatch.setattr(tg_state, "_now_fn", lambda: 1_750_000_000.0)
    monkeypatch.setattr(accounts, "_now_fn", lambda: 1_750_000_000.0)
    yield
    accounts.reset_cache_for_testing()
    tg_state.reset_cache_for_testing()
    auth_mod.reset_auth_rate_limits_for_testing()


class TestTelegramAuthAC3a:
    def test_empty_bot_username_returns_503(self, monkeypatch):
        monkeypatch.setattr(config, "TELEGRAM_BOT_USERNAME", "")
        client = _build_client()
        r = client.post("/api/auth/telegram/start", headers={"X-API-Key": TEST_API_KEY})
        assert r.status_code == 503

    @pytest.mark.asyncio
    async def test_full_start_pending_confirm_poll_and_single_use_replay_blocked(self):
        client = _build_client()

        r_start = client.post("/api/auth/telegram/start", headers={"X-API-Key": TEST_API_KEY})
        assert r_start.status_code == 200
        assert r_start.headers.get("cache-control") == "no-store"
        start_data = r_start.json()
        nonce = start_data["nonce"]
        secret = start_data["poll_secret"]
        assert start_data["deep_link"] == f"https://t.me/ANIPriceAlert_bot?start=login_{nonce}"
        assert start_data["expires_in"] == 600

        # Disk file must NOT contain raw poll_secret
        with open(tg_state.get_telegram_login_file_path(), "r", encoding="utf-8") as f:
            disk_text = f.read()
        assert secret not in disk_text
        assert tg_state.hash_secret(secret) in disk_text

        # Poll while pending (also verifies spoofed telegram_user_id in body is ignored)
        r_pend = client.post(
            "/api/auth/telegram/poll",
            headers={"X-API-Key": TEST_API_KEY},
            json={"nonce": nonce, "poll_secret": secret, "telegram_user_id": "999999999"},
        )
        assert r_pend.status_code == 200
        assert r_pend.json() == {"status": "pending"}

        # Wrong poll_secret -> 401 invalid
        r_bad_secret = client.post(
            "/api/auth/telegram/poll",
            headers={"X-API-Key": TEST_API_KEY},
            json={"nonce": nonce, "poll_secret": "wrong_secret"},
        )
        assert r_bad_secret.status_code == 401

        # Bot confirms nonce with real user id
        ok = await tg_state.confirm_nonce(nonce, 123456789, "real_trader")
        assert ok is True

        # Poll after confirm (even with spoofed telegram_user_id in body) creates session for real user 123456789
        r_ok = client.post(
            "/api/auth/telegram/poll",
            headers={"X-API-Key": TEST_API_KEY},
            json={"nonce": nonce, "poll_secret": secret, "telegram_user_id": "999999999"},
        )
        assert r_ok.status_code == 200
        ok_body = r_ok.json()
        assert ok_body["status"] == "ok"
        assert ok_body["acct_id"].startswith("acct_")
        assert ok_body["providers"] == ["telegram"]
        assert ok_body["created"] is True

        idents = await accounts.list_identities(ok_body["acct_id"])
        assert idents[0]["subject"] == "123456789"
        assert idents[0]["username"] == "real_trader"

        # Replay of used nonce must fail with 401
        r_replay = client.post(
            "/api/auth/telegram/poll",
            headers={"X-API-Key": TEST_API_KEY},
            json={"nonce": nonce, "poll_secret": secret},
        )
        assert r_replay.status_code == 401

    @pytest.mark.asyncio
    async def test_expired_and_nonexistent_nonces_return_401(self, monkeypatch):
        client = _build_client()
        r_missing = client.post(
            "/api/auth/telegram/poll",
            headers={"X-API-Key": TEST_API_KEY},
            json={"nonce": "does_not_exist", "poll_secret": "sec"},
        )
        assert r_missing.status_code == 401

        r_start = client.post("/api/auth/telegram/start", headers={"X-API-Key": TEST_API_KEY})
        nonce = r_start.json()["nonce"]
        secret = r_start.json()["poll_secret"]

        # Advance time past 600s TTL
        monkeypatch.setattr(tg_state, "_now_fn", lambda: 1_750_000_700.0)
        assert await tg_state.confirm_nonce(nonce, 111, "u") is False

        r_expired = client.post(
            "/api/auth/telegram/poll",
            headers={"X-API-Key": TEST_API_KEY},
            json={"nonce": nonce, "poll_secret": secret},
        )
        assert r_expired.status_code == 401

    def test_rate_limits_on_start_and_poll(self):
        client = _build_client()
        last_nonce = ""
        last_secret = ""
        for _ in range(auth_mod.TG_START_RATE_LIMIT_PER_MIN):
            r = client.post("/api/auth/telegram/start", headers={"X-API-Key": TEST_API_KEY})
            assert r.status_code == 200
            last_nonce = r.json()["nonce"]
            last_secret = r.json()["poll_secret"]

        assert client.post("/api/auth/telegram/start", headers={"X-API-Key": TEST_API_KEY}).status_code == 429

        for _ in range(auth_mod.TG_POLL_RATE_LIMIT_PER_MIN):
            rp = client.post(
                "/api/auth/telegram/poll",
                headers={"X-API-Key": TEST_API_KEY},
                json={"nonce": last_nonce, "poll_secret": last_secret},
            )
            assert rp.status_code == 200

        rp_blocked = client.post(
            "/api/auth/telegram/poll",
            headers={"X-API-Key": TEST_API_KEY},
            json={"nonce": last_nonce, "poll_secret": last_secret},
        )
        assert rp_blocked.status_code == 429

    @pytest.mark.asyncio
    async def test_telegram_poll_link_mode_attaches_and_detects_409_conflict(self):
        acct_g, _ = await accounts.get_or_create_account_for_identity("google", "g_sub_1", email="g@example.com")
        sess_g = await accounts.create_session(acct_g)

        client = _build_client()
        r_start = client.post("/api/auth/telegram/start", headers={"X-API-Key": TEST_API_KEY})
        nonce = r_start.json()["nonce"]
        secret = r_start.json()["poll_secret"]

        assert await tg_state.confirm_nonce(nonce, 888777666, "tg_linked") is True
        r_link = client.post(
            "/api/auth/telegram/poll",
            headers={"X-API-Key": TEST_API_KEY, "Authorization": f"Bearer {sess_g}"},
            json={"nonce": nonce, "poll_secret": secret},
        )
        assert r_link.status_code == 200
        assert r_link.json()["status"] == "linked"
        assert set(r_link.json()["providers"]) == {"google", "telegram"}

        # Another account attempting to link same telegram subject gets 409 already_linked
        acct_other, _ = await accounts.get_or_create_account_for_identity("google", "g_sub_2", email="g2@example.com")
        sess_other = await accounts.create_session(acct_other)
        r_start2 = client.post("/api/auth/telegram/start", headers={"X-API-Key": TEST_API_KEY})
        n2, s2 = r_start2.json()["nonce"], r_start2.json()["poll_secret"]
        assert await tg_state.confirm_nonce(n2, 888777666, "tg_linked") is True

        r_conflict = client.post(
            "/api/auth/telegram/poll",
            headers={"X-API-Key": TEST_API_KEY, "Authorization": f"Bearer {sess_other}"},
            json={"nonce": n2, "poll_secret": s2},
        )
        assert r_conflict.status_code == 409
        assert r_conflict.json()["status"] == "already_linked"

    @pytest.mark.asyncio
    async def test_telegram_poll_binds_bot_alerts_and_backfills_account_alerts(self):
        client = _build_client()
        acct_existing, _ = await accounts.get_or_create_account_for_identity(
            "telegram", "44556677", username="trader_backfill"
        )
        alert_no_chat = Alert(
            id="alert_tg_bf_1",
            user_id=acct_existing,
            fcm_token="fcm_bf_1",
            symbol="BTCUSDT",
            exchange="binance",
            target_price=90000.0,
            condition="ABOVE",
            is_active=True,
            telegram_chat_id=None,
        )
        storage.ALERTS_DB.append(alert_no_chat)

        r_start = client.post("/api/auth/telegram/start", headers={"X-API-Key": TEST_API_KEY})
        nonce, secret = r_start.json()["nonce"], r_start.json()["poll_secret"]
        assert await tg_state.confirm_nonce(nonce, 44556677, "trader_backfill") is True

        r_ok = client.post(
            "/api/auth/telegram/poll",
            headers={"X-API-Key": TEST_API_KEY},
            json={"nonce": nonce, "poll_secret": secret, "telegram_alerts_allowed": True},
        )
        assert r_ok.status_code == 200
        body = r_ok.json()
        assert body["telegram_chat_id"] == "44556677"
        assert body["telegram_alerts_enabled"] is True
        prof = storage.USER_PROFILES_DB[acct_existing.lower()]
        assert prof["telegram_chat_id"] == "44556677"
        assert prof["is_connected"] is True
        assert alert_no_chat.telegram_chat_id == "44556677"

    @pytest.mark.asyncio
    async def test_telegram_poll_suppresses_bot_alerts_when_disallowed_by_plan(self):
        client = _build_client()
        r_start = client.post("/api/auth/telegram/start", headers={"X-API-Key": TEST_API_KEY})
        nonce, secret = r_start.json()["nonce"], r_start.json()["poll_secret"]
        assert await tg_state.confirm_nonce(nonce, 77889900, "free_tg_user") is True

        r_ok = client.post(
            "/api/auth/telegram/poll",
            headers={"X-API-Key": TEST_API_KEY},
            json={"nonce": nonce, "poll_secret": secret, "telegram_alerts_allowed": False},
        )
        assert r_ok.status_code == 200
        body = r_ok.json()
        assert body["status"] == "ok"
        assert body["acct_id"].startswith("acct_")
        assert body["telegram_chat_id"] is None
        assert body["telegram_alerts_enabled"] is False
        assert body["acct_id"].lower() not in storage.USER_PROFILES_DB

    @pytest.mark.asyncio
    async def test_telegram_poll_respects_user_opt_out(self):
        client = _build_client()
        acct_opt, _ = await accounts.get_or_create_account_for_identity(
            "telegram", "66778899", username="optout_user"
        )
        storage.USER_PROFILES_DB[acct_opt.lower()] = {
            "user_id": acct_opt.lower(),
            "telegram_chat_id": None,
            "is_connected": False,
            "telegram_alerts_opted_out": True,
        }

        r_start = client.post("/api/auth/telegram/start", headers={"X-API-Key": TEST_API_KEY})
        nonce, secret = r_start.json()["nonce"], r_start.json()["poll_secret"]
        assert await tg_state.confirm_nonce(nonce, 66778899, "optout_user") is True

        r_ok = client.post(
            "/api/auth/telegram/poll",
            headers={"X-API-Key": TEST_API_KEY},
            json={"nonce": nonce, "poll_secret": secret, "telegram_alerts_allowed": True},
        )
        assert r_ok.status_code == 200
        body = r_ok.json()
        assert body["telegram_alerts_enabled"] is False
        assert storage.USER_PROFILES_DB[acct_opt.lower()]["is_connected"] is False

    @pytest.mark.asyncio
    async def test_second_telegram_login_keeps_previous_session_valid(self):
        client = _build_client()

        r_start_1 = client.post("/api/auth/telegram/start", headers={"X-API-Key": TEST_API_KEY})
        n1, s1 = r_start_1.json()["nonce"], r_start_1.json()["poll_secret"]
        assert await tg_state.confirm_nonce(n1, 99887766, "single_dev_tg") is True
        r1 = client.post(
            "/api/auth/telegram/poll",
            headers={"X-API-Key": TEST_API_KEY},
            json={"nonce": n1, "poll_secret": s1},
        )
        assert r1.status_code == 200
        tok1 = r1.json()["session_token"]

        r_start_2 = client.post("/api/auth/telegram/start", headers={"X-API-Key": TEST_API_KEY})
        n2, s2 = r_start_2.json()["nonce"], r_start_2.json()["poll_secret"]
        assert await tg_state.confirm_nonce(n2, 99887766, "single_dev_tg") is True
        r2 = client.post(
            "/api/auth/telegram/poll",
            headers={"X-API-Key": TEST_API_KEY},
            json={"nonce": n2, "poll_secret": s2},
        )
        assert r2.status_code == 200
        tok2 = r2.json()["session_token"]
        assert tok2 != tok1

        # REL14c: new Telegram sign-in must NOT revoke the previous session token.
        r_old = client.get(
            "/api/account",
            headers={"X-API-Key": TEST_API_KEY, "Authorization": f"Bearer {tok1}"},
        )
        assert r_old.status_code == 200
        r_new = client.get(
            "/api/account",
            headers={"X-API-Key": TEST_API_KEY, "Authorization": f"Bearer {tok2}"},
        )
        assert r_new.status_code == 200

