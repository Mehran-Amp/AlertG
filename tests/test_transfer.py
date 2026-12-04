"""Phase C1 & C2 (41): Device transfer code endpoints & anti-ping-pong 409 tests.

Covers:
- C1:
  * Hash-only persistence (`transferred_tokens.json` stores ONLY sha256 hashes).
  * Happy path (`POST /api/transfer/create` -> `POST /api/transfer/redeem`).
  * Nothing to transfer -> 404.
  * API key protection -> 401 without valid X-API-Key.
  * Unambiguous 8-char alphabet (no 0/O/1/I/L).
  * At most one active code per source token.
  * Code expiration (10-minute TTL) -> generic 400.
  * Code reuse -> generic 400.
  * Wrong-code lockout: max 5 wrong attempts per active code (invalidates code)
    and max 5 wrong attempts per client IP per 10 minutes (429).
  * Duplicate alert IDs never left in `storage.ALERTS_DB`.
  * New token's existing alerts preserved alongside moved alerts.
  * Telegram `telegram_chat_id` preserved on moved alerts.
  * Raw FCM tokens and codes NEVER appear in logs or on disk.
  * Pin test: `/api/alerts/sync` and `/api/alerts` unchanged for non-transferred tokens.
- C2:
  * Transferred old token calling `POST /api/alerts/sync` (mirror & merge) and
    `POST /api/alerts` receives HTTP 409 `{"status": "transferred"}` and modifies nothing.
  * Old phone mirror-sync attempt after transfer does NOT re-bind or duplicate alerts,
    and outbound notification dispatch fires strictly once (new token only, zero duplicates).
"""

from __future__ import annotations

import asyncio
import json
import logging
import os
from types import SimpleNamespace

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

import app.config as config
import app.routes.alerts as alerts_mod
import app.routes.transfer as transfer_mod
import app.storage as storage
import app.storage_transfer as storage_transfer
from app.models import Alert

API_KEY_PLACEHOLDER = "000000"
HEADERS = {"X-API-Key": API_KEY_PLACEHOLDER}

OLD_TOKEN = "fcm_old_device_secret_token_" + ("a" * 40)
NEW_TOKEN = "fcm_new_device_secret_token_" + ("b" * 40)
OTHER_TOKEN = "fcm_other_device_secret_token_" + ("c" * 40)

AMBIGUOUS_CHARS = set("0O1IL")


def _make_alert(
    alert_id: str,
    fcm_token: str,
    symbol: str = "BTCUSDT",
    target_price: float = 50000.0,
    telegram_chat_id: str | None = None,
    user_id: str = "user_default",
) -> Alert:
    return Alert(
        id=alert_id,
        user_id=user_id,
        exchange="binance",
        symbol=symbol,
        target_price=target_price,
        condition="ABOVE",
        condition_type="priceThreshold",
        fcm_token=fcm_token,
        telegram_chat_id=telegram_chat_id,
        is_active=True,
    )


async def _noop_save(*args, **kwargs):
    return None


def _build_test_client() -> TestClient:
    mini_app = FastAPI()
    mini_app.include_router(transfer_mod.router)
    mini_app.include_router(alerts_mod.router)
    return TestClient(mini_app)


@pytest.fixture(autouse=True)
def _reset_transfer_state(monkeypatch, tmp_path):
    monkeypatch.setattr(config, "API_KEY", API_KEY_PLACEHOLDER)
    monkeypatch.setattr(config, "DATA_DIR", str(tmp_path))
    monkeypatch.setattr(alerts_mod.config, "CRYPTO_VALIDATE_ALERTS", "false")
    monkeypatch.setattr(alerts_mod, "save_alerts_to_disk_async", _noop_save)
    monkeypatch.setattr(transfer_mod, "save_alerts_to_disk_async", _noop_save)
    transfer_mod.reset_transfer_state_for_testing()
    clock = [1_750_000_000.0]
    monkeypatch.setattr(transfer_mod, "_now_fn", lambda: clock[0])
    yield clock
    transfer_mod.reset_transfer_state_for_testing()


class TestStorageTransferLedger:
    def test_stores_only_sha256_hashes_and_reloads_from_disk(self, tmp_path):
        rec = storage_transfer.record_transfer(OLD_TOKEN, NEW_TOKEN, now_ts=1750000123)
        assert rec is not None
        assert rec["new_hash"] == storage_transfer.hash_token(NEW_TOKEN)
        assert rec["ts"] == 1750000123

        assert storage_transfer.is_token_transferred(OLD_TOKEN) is True
        assert storage_transfer.is_token_transferred(NEW_TOKEN) is False
        assert storage_transfer.is_token_transferred(OTHER_TOKEN) is False

        ledger_path = storage_transfer.get_transfer_file_path()
        assert os.path.exists(ledger_path)
        raw_text = open(ledger_path, "r", encoding="utf-8").read()
        # Raw tokens must NEVER appear on disk.
        assert OLD_TOKEN not in raw_text
        assert NEW_TOKEN not in raw_text
        data = json.loads(raw_text)
        old_hash = storage_transfer.hash_token(OLD_TOKEN)
        assert old_hash in data
        assert data[old_hash]["new_hash"] == storage_transfer.hash_token(NEW_TOKEN)

        # Survives cache clear (disk reload).
        storage_transfer.reset_cache_for_testing()
        assert storage_transfer.is_token_transferred(OLD_TOKEN) is True
        assert storage_transfer.is_token_transferred(NEW_TOKEN) is False

    def test_same_token_transfer_does_not_lock_out_self(self):
        res = storage_transfer.record_transfer(OLD_TOKEN, OLD_TOKEN, now_ts=1750000200)
        assert res is None
        assert storage_transfer.is_token_transferred(OLD_TOKEN) is False

    def test_reverse_transfer_unblocks_destination_token(self):
        storage_transfer.record_transfer(OLD_TOKEN, NEW_TOKEN, now_ts=1750000200)
        assert storage_transfer.is_token_transferred(OLD_TOKEN) is True
        storage_transfer.record_transfer(NEW_TOKEN, OLD_TOKEN, now_ts=1750000300)
        assert storage_transfer.is_token_transferred(NEW_TOKEN) is True
        assert storage_transfer.is_token_transferred(OLD_TOKEN) is False


class TestTransferEndpointsC1:
    def test_server_registers_transfer_routes(self):
        import server as server_mod
        client = TestClient(server_mod.app)
        # Registered API-key-protected routes answer 401 without X-API-Key (not 404).
        r_create = client.post("/api/transfer/create", json={"fcm_token": OLD_TOKEN})
        r_redeem = client.post(
            "/api/transfer/redeem",
            json={"code": "ABCD2345", "new_fcm_token": NEW_TOKEN},
        )
        assert r_create.status_code == 401
        assert r_redeem.status_code == 401

    def test_requires_api_key(self, monkeypatch):
        monkeypatch.setattr(storage, "ALERTS_DB", [_make_alert("a1", OLD_TOKEN)])
        client = _build_test_client()

        r1 = client.post("/api/transfer/create", json={"fcm_token": OLD_TOKEN})
        assert r1.status_code == 401
        r2 = client.post(
            "/api/transfer/redeem",
            json={"code": "ABCD2345", "new_fcm_token": NEW_TOKEN},
        )
        assert r2.status_code == 401

    def test_create_nothing_to_transfer_returns_404(self, monkeypatch):
        monkeypatch.setattr(storage, "ALERTS_DB", [_make_alert("a1", OTHER_TOKEN)])
        client = _build_test_client()

        res = client.post(
            "/api/transfer/create",
            json={"fcm_token": OLD_TOKEN},
            headers=HEADERS,
        )
        assert res.status_code == 404

    def test_happy_path_create_and_redeem(self, monkeypatch):
        db_ref = [
            _make_alert("alert-1", OLD_TOKEN, symbol="BTCUSDT", target_price=100.0),
            _make_alert("alert-2", OLD_TOKEN, symbol="ETHUSDT", target_price=200.0),
            _make_alert("alert-other", OTHER_TOKEN, symbol="SOLUSDT", target_price=50.0),
        ]
        monkeypatch.setattr(storage, "ALERTS_DB", db_ref)
        client = _build_test_client()

        create_res = client.post(
            "/api/transfer/create",
            json={"fcm_token": OLD_TOKEN},
            headers=HEADERS,
        )
        assert create_res.status_code == 200
        body = create_res.json()
        code = body["code"]
        assert body["expires_in"] == 600
        assert len(code) == 8
        assert not (set(code) & AMBIGUOUS_CHARS)
        assert set(code).issubset(set(transfer_mod.TRANSFER_ALPHABET))

        # Redeem with lowercase + dashes + spaces to verify normalization.
        formatted_code = f" {code[:4].lower()}-{code[4:].lower()} "
        redeem_res = client.post(
            "/api/transfer/redeem",
            json={"code": formatted_code, "new_fcm_token": NEW_TOKEN},
            headers=HEADERS,
        )
        assert redeem_res.status_code == 200
        assert redeem_res.json()["moved_count"] == 2

        # List identity preserved.
        assert storage.ALERTS_DB is db_ref
        by_id = {a.id: a for a in storage.ALERTS_DB}
        assert by_id["alert-1"].fcm_token == NEW_TOKEN
        assert by_id["alert-2"].fcm_token == NEW_TOKEN
        assert by_id["alert-other"].fcm_token == OTHER_TOKEN
        assert storage_transfer.is_token_transferred(OLD_TOKEN) is True
        assert storage_transfer.is_token_transferred(NEW_TOKEN) is False

    def test_at_most_one_active_code_per_token(self, monkeypatch):
        monkeypatch.setattr(storage, "ALERTS_DB", [_make_alert("a1", OLD_TOKEN)])
        client = _build_test_client()

        c1 = client.post("/api/transfer/create", json={"fcm_token": OLD_TOKEN}, headers=HEADERS).json()["code"]
        c2 = client.post("/api/transfer/create", json={"fcm_token": OLD_TOKEN}, headers=HEADERS).json()["code"]
        assert c1 != c2

        # First code must be invalidated.
        r1 = client.post(
            "/api/transfer/redeem",
            json={"code": c1, "new_fcm_token": NEW_TOKEN},
            headers=HEADERS,
        )
        assert r1.status_code == 400

        # Second code still works.
        r2 = client.post(
            "/api/transfer/redeem",
            json={"code": c2, "new_fcm_token": NEW_TOKEN},
            headers=HEADERS,
        )
        assert r2.status_code == 200
        assert r2.json()["moved_count"] == 1

    def test_expired_code_fails_with_generic_error(self, monkeypatch, _reset_transfer_state):
        clock = _reset_transfer_state
        monkeypatch.setattr(storage, "ALERTS_DB", [_make_alert("a1", OLD_TOKEN)])
        client = _build_test_client()

        code = client.post("/api/transfer/create", json={"fcm_token": OLD_TOKEN}, headers=HEADERS).json()["code"]
        # Advance past 10-minute TTL.
        clock[0] += 601.0

        expired_res = client.post(
            "/api/transfer/redeem",
            json={"code": code, "new_fcm_token": NEW_TOKEN},
            headers=HEADERS,
        )
        nonexistent_res = client.post(
            "/api/transfer/redeem",
            json={"code": "ZZZZZZZZ", "new_fcm_token": NEW_TOKEN},
            headers=HEADERS,
        )
        assert expired_res.status_code == 400
        assert nonexistent_res.status_code == 400
        # Generic error message must not reveal whether the code ever existed.
        assert expired_res.json()["detail"] == nonexistent_res.json()["detail"]

    def test_code_reuse_fails(self, monkeypatch):
        monkeypatch.setattr(storage, "ALERTS_DB", [_make_alert("a1", OLD_TOKEN)])
        client = _build_test_client()

        code = client.post("/api/transfer/create", json={"fcm_token": OLD_TOKEN}, headers=HEADERS).json()["code"]
        first = client.post(
            "/api/transfer/redeem",
            json={"code": code, "new_fcm_token": NEW_TOKEN},
            headers=HEADERS,
        )
        assert first.status_code == 200

        second = client.post(
            "/api/transfer/redeem",
            json={"code": code, "new_fcm_token": OTHER_TOKEN},
            headers=HEADERS,
        )
        assert second.status_code == 400
        assert storage.ALERTS_DB[0].fcm_token == NEW_TOKEN

    def test_wrong_code_lockout_per_ip_and_per_code(self, monkeypatch, _reset_transfer_state):
        clock = _reset_transfer_state
        monkeypatch.setattr(storage, "ALERTS_DB", [_make_alert("a1", OLD_TOKEN)])
        client = _build_test_client()

        # 1) Per-code lockout across 5 different IPs: after 5 wrong guesses, active code is invalidated.
        code1 = client.post("/api/transfer/create", json={"fcm_token": OLD_TOKEN}, headers=HEADERS).json()["code"]
        for idx in range(5):
            req = SimpleNamespace(client=SimpleNamespace(host=f"10.0.0.{idx + 1}"), headers={})
            with pytest.raises(transfer_mod.HTTPException) as exc:
                asyncio.run(
                    transfer_mod.redeem_transfer_code(
                        transfer_mod.TransferRedeemRequest(code="WRONG999", new_fcm_token=NEW_TOKEN),
                        request=req,
                    )
                )
            assert exc.value.status_code == 400

        # 6th attempt from a fresh IP with the real code must fail because the code was invalidated.
        fresh_req = SimpleNamespace(client=SimpleNamespace(host="10.0.0.99"), headers={})
        with pytest.raises(transfer_mod.HTTPException) as exc2:
            asyncio.run(
                transfer_mod.redeem_transfer_code(
                    transfer_mod.TransferRedeemRequest(code=code1, new_fcm_token=NEW_TOKEN),
                    request=fresh_req,
                )
            )
        assert exc2.value.status_code == 400

        # 2) Per-IP lockout: 5 wrong guesses from the same IP -> 6th returns 429 within 10 minutes.
        code2 = client.post("/api/transfer/create", json={"fcm_token": OLD_TOKEN}, headers=HEADERS).json()["code"]
        for _ in range(5):
            r = client.post(
                "/api/transfer/redeem",
                json={"code": "BADCODE2", "new_fcm_token": NEW_TOKEN},
                headers=HEADERS,
            )
            assert r.status_code == 400

        locked = client.post(
            "/api/transfer/redeem",
            json={"code": code2, "new_fcm_token": NEW_TOKEN},
            headers=HEADERS,
        )
        assert locked.status_code == 429

        # After 10-minute window passes, IP lockout clears and a freshly generated code succeeds.
        clock[0] += 601.0
        code3 = client.post("/api/transfer/create", json={"fcm_token": OLD_TOKEN}, headers=HEADERS).json()["code"]
        ok = client.post(
            "/api/transfer/redeem",
            json={"code": code3, "new_fcm_token": NEW_TOKEN},
            headers=HEADERS,
        )
        assert ok.status_code == 200
        assert ok.json()["moved_count"] == 1

    def test_two_alerts_with_same_id_never_leave_duplicates(self, monkeypatch):
        # Case A: shared_id exists on both OLD and NEW; dup_old_id duplicated twice on OLD.
        monkeypatch.setattr(
            storage,
            "ALERTS_DB",
            [
                _make_alert("shared-id", OLD_TOKEN, target_price=100.0, telegram_chat_id="123456789"),
                _make_alert("shared-id", NEW_TOKEN, target_price=110.0, telegram_chat_id=None),
                _make_alert("dup-old-id", OLD_TOKEN, target_price=200.0),
                _make_alert("dup-old-id", OLD_TOKEN, target_price=205.0),
                _make_alert("unique-old-id", OLD_TOKEN, target_price=300.0),
            ],
        )
        client = _build_test_client()
        code = client.post("/api/transfer/create", json={"fcm_token": OLD_TOKEN}, headers=HEADERS).json()["code"]
        res = client.post(
            "/api/transfer/redeem",
            json={"code": code, "new_fcm_token": NEW_TOKEN},
            headers=HEADERS,
        )
        assert res.status_code == 200

        ids = [a.id for a in storage.ALERTS_DB]
        assert len(ids) == len(set(ids)), f"Duplicate IDs found: {ids}"
        by_id = {a.id: a for a in storage.ALERTS_DB}
        assert set(by_id.keys()) == {"shared-id", "dup-old-id", "unique-old-id"}
        assert all(a.fcm_token == NEW_TOKEN for a in storage.ALERTS_DB)
        # Telegram chat id from old copy carried over when new copy lacked one.
        assert by_id["shared-id"].telegram_chat_id == "123456789"

    def test_new_token_existing_alerts_preserved_and_telegram_kept(self, monkeypatch):
        monkeypatch.setattr(
            storage,
            "ALERTS_DB",
            [
                _make_alert("old-a1", OLD_TOKEN, symbol="BTCUSDT", telegram_chat_id="987654321"),
                _make_alert("old-a2", OLD_TOKEN, symbol="ETHUSDT", telegram_chat_id="987654321"),
                _make_alert("new-b1", NEW_TOKEN, symbol="SOLUSDT", telegram_chat_id="111222333"),
            ],
        )
        client = _build_test_client()
        code = client.post("/api/transfer/create", json={"fcm_token": OLD_TOKEN}, headers=HEADERS).json()["code"]
        res = client.post(
            "/api/transfer/redeem",
            json={"code": code, "new_fcm_token": NEW_TOKEN},
            headers=HEADERS,
        )
        assert res.status_code == 200
        assert res.json()["moved_count"] == 2

        by_id = {a.id: a for a in storage.ALERTS_DB}
        assert set(by_id.keys()) == {"old-a1", "old-a2", "new-b1"}
        assert by_id["old-a1"].fcm_token == NEW_TOKEN
        assert by_id["old-a2"].fcm_token == NEW_TOKEN
        assert by_id["new-b1"].fcm_token == NEW_TOKEN
        assert by_id["old-a1"].telegram_chat_id == "987654321"
        assert by_id["old-a2"].telegram_chat_id == "987654321"
        assert by_id["new-b1"].telegram_chat_id == "111222333"

    def test_tokens_and_codes_never_appear_in_logs(self, monkeypatch, caplog):
        monkeypatch.setattr(storage, "ALERTS_DB", [_make_alert("a1", OLD_TOKEN)])
        client = _build_test_client()

        with caplog.at_level(logging.DEBUG):
            code = client.post(
                "/api/transfer/create",
                json={"fcm_token": OLD_TOKEN},
                headers=HEADERS,
            ).json()["code"]
            res = client.post(
                "/api/transfer/redeem",
                json={"code": code, "new_fcm_token": NEW_TOKEN},
                headers=HEADERS,
            )
            assert res.status_code == 200

        full_log = "\n".join(r.getMessage() for r in caplog.records)
        assert OLD_TOKEN not in full_log
        assert NEW_TOKEN not in full_log
        assert code not in full_log

    def test_pin_sync_and_create_unchanged_for_non_transferred_token(self, monkeypatch):
        """Pin test: non-transferred devices keep normal /api/alerts/sync and /api/alerts behavior."""
        monkeypatch.setattr(storage, "ALERTS_DB", [])
        client = _build_test_client()

        sync_res = client.post(
            "/api/alerts/sync",
            json={
                "user_id": "user_default",
                "fcm_token": OTHER_TOKEN,
                "sync_mode": "merge",
                "alerts": [
                    {
                        "id": "pin-alert-1",
                        "exchange": "binance",
                        "symbol": "BTCUSDT",
                        "target_price": 75000.0,
                        "condition": "ABOVE",
                        "fcm_token": OTHER_TOKEN,
                    }
                ],
            },
            headers=HEADERS,
        )
        assert sync_res.status_code == 200
        assert sync_res.json()["status"] == "synced"
        assert sync_res.json()["count"] == 1

        create_res = client.post(
            "/api/alerts",
            json={
                "id": "pin-alert-2",
                "user_id": "user_default",
                "exchange": "binance",
                "symbol": "ETHUSDT",
                "target_price": 3500.0,
                "condition": "ABOVE",
                "fcm_token": OTHER_TOKEN,
            },
            headers=HEADERS,
        )
        assert create_res.status_code == 200
        assert len(storage.ALERTS_DB) == 2


class TestAntiPingPongC2:
    def test_transferred_old_token_sync_and_create_return_409_and_change_nothing(self, monkeypatch):
        monkeypatch.setattr(
            storage,
            "ALERTS_DB",
            [
                _make_alert("t-alert-1", OLD_TOKEN, symbol="BTCUSDT", target_price=60000.0),
                _make_alert("t-alert-2", OLD_TOKEN, symbol="ETHUSDT", target_price=3000.0),
            ],
        )
        client = _build_test_client()

        # Perform transfer OLD -> NEW
        code = client.post("/api/transfer/create", json={"fcm_token": OLD_TOKEN}, headers=HEADERS).json()["code"]
        redeem_res = client.post(
            "/api/transfer/redeem",
            json={"code": code, "new_fcm_token": NEW_TOKEN},
            headers=HEADERS,
        )
        assert redeem_res.status_code == 200
        assert redeem_res.json()["moved_count"] == 2

        snapshot_before = [(a.id, a.fcm_token, a.target_price) for a in storage.ALERTS_DB]

        # Old phone tries mirror sync with its stale local alerts -> must get 409 {"status":"transferred"}
        for mode in ("mirror", "merge"):
            sync_res = client.post(
                "/api/alerts/sync",
                json={
                    "user_id": "user_default",
                    "fcm_token": OLD_TOKEN,
                    "sync_mode": mode,
                    "alerts": [
                        {
                            "id": "t-alert-1",
                            "exchange": "binance",
                            "symbol": "BTCUSDT",
                            "target_price": 99999.0,
                            "condition": "ABOVE",
                            "fcm_token": OLD_TOKEN,
                        }
                    ],
                },
                headers=HEADERS,
            )
            assert sync_res.status_code == 409
            assert sync_res.json() == {"status": "transferred"}

        # Old phone tries POST /api/alerts -> must get 409 {"status":"transferred"}
        create_res = client.post(
            "/api/alerts",
            json={
                "id": "t-alert-3",
                "user_id": "user_default",
                "exchange": "binance",
                "symbol": "SOLUSDT",
                "target_price": 150.0,
                "condition": "ABOVE",
                "fcm_token": OLD_TOKEN,
            },
            headers=HEADERS,
        )
        assert create_res.status_code == 409
        assert create_res.json() == {"status": "transferred"}

        # Nothing in ALERTS_DB changed (no re-binding, no duplicates, no deletions).
        snapshot_after = [(a.id, a.fcm_token, a.target_price) for a in storage.ALERTS_DB]
        assert snapshot_after == snapshot_before
        assert all(a.fcm_token == NEW_TOKEN for a in storage.ALERTS_DB)

        # New phone can still sync normally.
        new_sync = client.post(
            "/api/alerts/sync",
            json={
                "user_id": "user_default",
                "fcm_token": NEW_TOKEN,
                "sync_mode": "merge",
                "alerts": [
                    {
                        "id": "t-alert-new",
                        "exchange": "binance",
                        "symbol": "SOLUSDT",
                        "target_price": 150.0,
                        "condition": "ABOVE",
                        "fcm_token": NEW_TOKEN,
                    }
                ],
            },
            headers=HEADERS,
        )
        assert new_sync.status_code == 200
        assert len(storage.ALERTS_DB) == 3

    def test_no_double_notifications_after_old_phone_mirror_sync_attempt(self, monkeypatch):
        """After transfer + rejected old-phone mirror sync, dispatching matching alerts sends strictly once (to NEW only)."""
        monkeypatch.setattr(
            storage,
            "ALERTS_DB",
            [_make_alert("notify-alert-1", OLD_TOKEN, symbol="BTCUSDT", target_price=50000.0)],
        )
        client = _build_test_client()

        code = client.post("/api/transfer/create", json={"fcm_token": OLD_TOKEN}, headers=HEADERS).json()["code"]
        assert client.post(
            "/api/transfer/redeem",
            json={"code": code, "new_fcm_token": NEW_TOKEN},
            headers=HEADERS,
        ).status_code == 200

        # Old phone wakes up and tries to mirror-sync its local copy of notify-alert-1.
        old_sync = client.post(
            "/api/alerts/sync",
            json={
                "user_id": "user_default",
                "fcm_token": OLD_TOKEN,
                "sync_mode": "mirror",
                "alerts": [
                    {
                        "id": "notify-alert-1",
                        "exchange": "binance",
                        "symbol": "BTCUSDT",
                        "target_price": 50000.0,
                        "condition": "ABOVE",
                        "fcm_token": OLD_TOKEN,
                    }
                ],
            },
            headers=HEADERS,
        )
        assert old_sync.status_code == 409
        assert old_sync.json() == {"status": "transferred"}

        # Simulate outbound notification fan-out for all active matching BTCUSDT alerts >= 50000.
        sent_tokens = []

        def fake_send_push(alert: Alert) -> None:
            sent_tokens.append(alert.fcm_token)

        current_price = 51000.0
        for alert in storage.ALERTS_DB:
            if alert.is_active and alert.symbol == "BTCUSDT" and current_price >= alert.target_price:
                fake_send_push(alert)

        # Strictly 1 notification, delivered ONLY to NEW_TOKEN (zero to OLD_TOKEN).
        assert len(sent_tokens) == 1
        assert sent_tokens == [NEW_TOKEN]
