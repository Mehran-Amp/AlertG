"""Phase AC2a tests: Google Sign-In endpoint and token validation."""

from __future__ import annotations

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

import app.accounts as accounts
import app.config as config
import app.routes.auth as auth_mod
import app.security as security

TEST_API_KEY = "test_ac2a_api_key_0000"
ALLOWED_CLIENT_ID = "1234567890-webclient.apps.googleusercontent.com"


def _build_client() -> TestClient:
    app = FastAPI()
    app.include_router(auth_mod.router)
    return TestClient(app)


@pytest.fixture(autouse=True)
def _isolate_ac2a(tmp_path, monkeypatch):
    monkeypatch.setattr(config, "DATA_DIR", str(tmp_path))
    monkeypatch.setattr(config, "API_KEY", TEST_API_KEY)
    monkeypatch.setattr(security, "API_KEY", TEST_API_KEY)
    monkeypatch.setattr(config, "GOOGLE_CLIENT_IDS", [ALLOWED_CLIENT_ID])
    accounts.reset_cache_for_testing()
    auth_mod.reset_auth_rate_limits_for_testing()
    monkeypatch.setattr(auth_mod, "_now_fn", lambda: 1_750_000_000.0)
    monkeypatch.setattr(accounts, "_now_fn", lambda: 1_750_000_000.0)
    yield
    accounts.reset_cache_for_testing()
    auth_mod.reset_auth_rate_limits_for_testing()


class TestGoogleAuthAC2a:
    def test_server_registers_google_auth_route_with_api_key(self):
        import server as server_mod

        client = TestClient(server_mod.app)
        resp = client.post("/api/auth/google", json={"id_token": "tok"})
        assert resp.status_code == 401

    def test_empty_google_client_ids_returns_503(self, monkeypatch):
        monkeypatch.setattr(config, "GOOGLE_CLIENT_IDS", [])
        client = _build_client()
        resp = client.post(
            "/api/auth/google",
            headers={"X-API-Key": TEST_API_KEY},
            json={"id_token": "any_token"},
        )
        assert resp.status_code == 503

    @pytest.mark.parametrize("issuer", ["https://accounts.google.com", "accounts.google.com"])
    def test_valid_google_token_creates_account_and_is_idempotent(self, monkeypatch, issuer):
        def _fake_verify(tok: str):
            assert tok == "valid_google_jwt"
            return {
                "sub": "google_sub_001",
                "aud": ALLOWED_CLIENT_ID,
                "iss": issuer,
                "exp": 1_750_003_600,
                "email_verified": True,
                "email": "Trader.One@Gmail.com",
            }

        monkeypatch.setattr(auth_mod, "_verify_google_token", _fake_verify)
        client = _build_client()

        r1 = client.post(
            "/api/auth/google",
            headers={"X-API-Key": TEST_API_KEY},
            json={"id_token": "valid_google_jwt", "fcm_token": "fcm_device_1"},
        )
        assert r1.status_code == 200
        assert r1.headers.get("cache-control") == "no-store"
        body1 = r1.json()
        assert body1["acct_id"].startswith("acct_")
        assert body1["providers"] == ["google"]
        assert body1["created"] is True
        assert len(body1["session_token"]) >= 32

        r2 = client.post(
            "/api/auth/google",
            headers={"X-API-Key": TEST_API_KEY},
            json={"id_token": "valid_google_jwt"},
        )
        assert r2.status_code == 200
        body2 = r2.json()
        assert body2["acct_id"] == body1["acct_id"]
        assert body2["created"] is False
        assert body2["session_token"] != body1["session_token"]

        # REL14c: new sign-in must NOT revoke the previous session token.
        r_old = client.get(
            "/api/account",
            headers={
                "X-API-Key": TEST_API_KEY,
                "Authorization": f"Bearer {body1['session_token']}",
            },
        )
        assert r_old.status_code == 200
        r_new = client.get(
            "/api/account",
            headers={
                "X-API-Key": TEST_API_KEY,
                "Authorization": f"Bearer {body2['session_token']}",
            },
        )
        assert r_new.status_code == 200

    @pytest.mark.parametrize(
        "bad_claims",
        [
            {"sub": "s1", "aud": "wrong-client.apps.googleusercontent.com", "iss": "https://accounts.google.com", "exp": 1_750_003_600, "email_verified": True},
            {"sub": "s1", "aud": ALLOWED_CLIENT_ID, "iss": "https://evil.example.com", "exp": 1_750_003_600, "email_verified": True},
            {"sub": "s1", "aud": ALLOWED_CLIENT_ID, "iss": "https://accounts.google.com", "exp": 1_749_999_999, "email_verified": True},
            {"sub": "s1", "aud": ALLOWED_CLIENT_ID, "iss": "https://accounts.google.com", "exp": 1_750_003_600, "email_verified": False},
            {"sub": "", "aud": ALLOWED_CLIENT_ID, "iss": "https://accounts.google.com", "exp": 1_750_003_600, "email_verified": True},
        ],
    )
    def test_invalid_claims_return_uniform_401(self, monkeypatch, bad_claims):
        monkeypatch.setattr(auth_mod, "_verify_google_token", lambda _tok: dict(bad_claims))
        client = _build_client()
        resp = client.post(
            "/api/auth/google",
            headers={"X-API-Key": TEST_API_KEY},
            json={"id_token": "bad_tok"},
        )
        assert resp.status_code == 401
        assert resp.json()["detail"] == "invalid_token"

    def test_verifier_exception_returns_uniform_401(self, monkeypatch):
        def _boom(_tok: str):
            raise RuntimeError("bad signature")

        monkeypatch.setattr(auth_mod, "_verify_google_token", _boom)
        client = _build_client()
        resp = client.post(
            "/api/auth/google",
            headers={"X-API-Key": TEST_API_KEY},
            json={"id_token": "tampered"},
        )
        assert resp.status_code == 401
        assert resp.json()["detail"] == "invalid_token"

    def test_rate_limit_blocks_11th_request_per_minute(self, monkeypatch):
        monkeypatch.setattr(
            auth_mod,
            "_verify_google_token",
            lambda _tok: {
                "sub": "s_rl",
                "aud": ALLOWED_CLIENT_ID,
                "iss": "https://accounts.google.com",
                "exp": 1_750_003_600,
                "email_verified": True,
            },
        )
        client = _build_client()
        for _ in range(auth_mod.GOOGLE_RATE_LIMIT_PER_MIN):
            r = client.post(
                "/api/auth/google",
                headers={"X-API-Key": TEST_API_KEY},
                json={"id_token": "tok"},
            )
            assert r.status_code == 200

        r_blocked = client.post(
            "/api/auth/google",
            headers={"X-API-Key": TEST_API_KEY},
            json={"id_token": "tok"},
        )
        assert r_blocked.status_code == 429

    @pytest.mark.asyncio
    async def test_link_mode_attaches_to_current_account_and_conflicts_409(self, monkeypatch):
        acct_tg, _ = await accounts.get_or_create_account_for_identity("telegram", "112233", username="tguser")
        sess_tg = await accounts.create_session(acct_tg)

        acct_other, _ = await accounts.get_or_create_account_for_identity("google", "other_google_sub", email="o@example.com")
        assert acct_other != acct_tg

        client = _build_client()

        # Link fresh Google identity to acct_tg
        monkeypatch.setattr(
            auth_mod,
            "_verify_google_token",
            lambda _tok: {
                "sub": "fresh_google_sub",
                "aud": ALLOWED_CLIENT_ID,
                "iss": "https://accounts.google.com",
                "exp": 1_750_003_600,
                "email_verified": True,
                "email": "linked@example.com",
            },
        )
        r_link = client.post(
            "/api/auth/google",
            headers={"X-API-Key": TEST_API_KEY, "Authorization": f"Bearer {sess_tg}"},
            json={"id_token": "fresh"},
        )
        assert r_link.status_code == 200
        assert r_link.json()["status"] == "linked"
        assert r_link.json()["acct_id"] == acct_tg
        assert set(r_link.json()["providers"]) == {"telegram", "google"}

        # Linking Google identity owned by acct_other returns 409 already_linked
        monkeypatch.setattr(
            auth_mod,
            "_verify_google_token",
            lambda _tok: {
                "sub": "other_google_sub",
                "aud": ALLOWED_CLIENT_ID,
                "iss": "https://accounts.google.com",
                "exp": 1_750_003_600,
                "email_verified": True,
                "email": "o@example.com",
            },
        )
        r_conflict = client.post(
            "/api/auth/google",
            headers={"X-API-Key": TEST_API_KEY, "Authorization": f"Bearer {sess_tg}"},
            json={"id_token": "other"},
        )
        assert r_conflict.status_code == 409
        assert r_conflict.json()["status"] == "already_linked"
