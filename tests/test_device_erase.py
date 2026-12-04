"""Phase D2 (42): Server tests for `POST /api/device/erase`.

Covers:
1. Route registration on `server.app` and `X-API-Key` enforcement (401 without key).
2. Token-scoped alert deletion under `_db_lock` (in-place `ALERTS_DB` mutation preserving list identity).
3. Pin test: other devices' alerts (even sharing `user_default`) are completely untouched.
4. Pending outbox (`OUTBOX`), delivery journal (`JOURNAL`), and `DEAD_TOKENS` rows for that token are removed, while other devices' outbox/journal rows remain intact.
5. Active in-memory transfer codes (`_ACTIVE_CODES`) and persisted hash-only transfer ledger entries (`transferred_tokens.json`) for that token are removed.
6. Idempotency: calling `/api/device/erase` a second time (or for an unknown token) returns `200` with `0` counts.
7. Security: raw FCM tokens never appear in server logs (`caplog`).
"""

from __future__ import annotations

import logging
import time
from unittest.mock import AsyncMock

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

import app.config as config
import app.notifier.journal as journal_mod
import app.notifier.outbox as outbox_mod
import app.routes.device_erase as erase_mod
import app.routes.transfer as transfer_mod
import app.security as security
import app.storage as storage
import app.storage_transfer as storage_transfer
from app.models import Alert

TEST_API_KEY = "test_d2_erase_key_0000"
TOKEN_A = "fcm_token_device_A_1111111111111111111111111111111111111111"
TOKEN_B = "fcm_token_device_B_2222222222222222222222222222222222222222"
TOKEN_C = "fcm_token_device_C_3333333333333333333333333333333333333333"


def _make_alert(
    alert_id: str,
    fcm_token: str,
    user_id: str = "user_default",
    symbol: str = "BTCUSDT",
) -> Alert:
    return Alert(
        id=alert_id,
        user_id=user_id,
        fcm_token=fcm_token,
        symbol=symbol,
        exchange="binance",
        target_price=95000.0,
        condition="ABOVE",
        check_interval_seconds=60,
        trigger_mode="oneShot",
        condition_type="priceThreshold",
        direction="above",
        is_active=True,
        created_at="2026-12-01T00:00:00Z",
    )


def _build_test_client() -> TestClient:
    app = FastAPI()
    app.include_router(erase_mod.router)
    app.include_router(transfer_mod.router)
    return TestClient(app)


@pytest.fixture(autouse=True)
def _isolate_d2_state(tmp_path, monkeypatch):
    monkeypatch.setattr(config, "DATA_DIR", str(tmp_path))
    monkeypatch.setattr(config, "API_KEY", TEST_API_KEY)
    monkeypatch.setattr(security, "API_KEY", TEST_API_KEY)
    monkeypatch.setattr(erase_mod, "save_alerts_to_disk_async", AsyncMock())
    monkeypatch.setattr(outbox_mod, "_save_outbox", AsyncMock())
    monkeypatch.setattr(journal_mod, "_save_journal", lambda: None)

    storage_transfer.reset_cache_for_testing()
    transfer_mod.reset_transfer_state_for_testing()

    saved_outbox = dict(outbox_mod.OUTBOX)
    saved_dead = set(outbox_mod.DEAD_TOKENS)
    saved_journal = dict(journal_mod.JOURNAL)
    outbox_mod.OUTBOX.clear()
    outbox_mod.DEAD_TOKENS.clear()
    journal_mod.JOURNAL.clear()

    yield

    outbox_mod.OUTBOX.clear()
    outbox_mod.OUTBOX.update(saved_outbox)
    outbox_mod.DEAD_TOKENS.clear()
    outbox_mod.DEAD_TOKENS.update(saved_dead)
    journal_mod.JOURNAL.clear()
    journal_mod.JOURNAL.update(saved_journal)
    storage_transfer.reset_cache_for_testing()
    transfer_mod.reset_transfer_state_for_testing()


class TestDeviceEraseD2:
    def test_server_registers_device_erase_route(self):
        import server as server_mod
        client = TestClient(server_mod.app)
        resp = client.post("/api/device/erase", json={"fcm_token": TOKEN_A})
        # Protected route exists on server.app and requires X-API-Key (401, not 404).
        assert resp.status_code == 401

    def test_requires_api_key_and_validates_token(self):
        client = _build_test_client()
        r_no_key = client.post("/api/device/erase", json={"fcm_token": TOKEN_A})
        assert r_no_key.status_code == 401

        r_empty = client.post(
            "/api/device/erase",
            headers={"X-API-Key": TEST_API_KEY},
            json={"fcm_token": "   "},
        )
        assert r_empty.status_code == 400

    def test_erase_removes_token_alerts_outbox_journal_transfer_and_preserves_other_devices(
        self, monkeypatch, caplog
    ):
        # Both TOKEN_A and TOKEN_B share guest `user_default`.
        alerts_list = [
            _make_alert("a1", TOKEN_A, user_id="user_default", symbol="BTCUSDT"),
            _make_alert("a2", TOKEN_A, user_id="user_default", symbol="ETHUSDT"),
            _make_alert("b1", TOKEN_B, user_id="user_default", symbol="SOLUSDT"),
        ]
        monkeypatch.setattr(storage, "ALERTS_DB", alerts_list)
        original_list_id = id(storage.ALERTS_DB)

        now = time.time()
        outbox_mod.OUTBOX["deliv_a1"] = {
            "id": "deliv_a1",
            "alert_id": "a1",
            "user_id": "user_default",
            "token": TOKEN_A,
            "expires_at": now + 3600,
        }
        outbox_mod.OUTBOX["deliv_b1"] = {
            "id": "deliv_b1",
            "alert_id": "b1",
            "user_id": "user_default",
            "token": TOKEN_B,
            "expires_at": now + 3600,
        }
        outbox_mod.DEAD_TOKENS.add(TOKEN_A)
        outbox_mod.DEAD_TOKENS.add(TOKEN_B)

        journal_mod.JOURNAL["deliv_a1"] = {
            "alert_id": "a1",
            "state": "queued",
            "queued_at": now,
        }
        journal_mod.JOURNAL["deliv_b1"] = {
            "alert_id": "b1",
            "state": "sent",
            "queued_at": now,
        }

        # Active transfer code for TOKEN_A + persisted transfer record involving TOKEN_A and an unrelated one for TOKEN_B -> TOKEN_C.
        client = _build_test_client()
        r_code = client.post(
            "/api/transfer/create",
            headers={"X-API-Key": TEST_API_KEY},
            json={"fcm_token": TOKEN_A},
        )
        assert r_code.status_code == 200

        storage_transfer.record_transfer(TOKEN_C, TOKEN_A, now_ts=1750000100)
        storage_transfer.record_transfer(
            TOKEN_B,
            "fcm_token_device_D_4444444444444444444444444444444444444444",
            now_ts=1750000200,
        )

        with caplog.at_level(logging.INFO):
            resp = client.post(
                "/api/device/erase",
                headers={"X-API-Key": TEST_API_KEY},
                json={"fcm_token": TOKEN_A},
            )

        assert resp.status_code == 200
        body = resp.json()
        assert body == {
            "status": "erased",
            "alerts_removed": 2,
            "outbox_removed": 1,
            "journal_removed": 1,
            "transfer_records_removed": 2,  # 1 active code + 1 ledger entry
        }

        # List identity preserved; Pin test: TOKEN_B's alert in `user_default` is untouched!
        assert id(storage.ALERTS_DB) == original_list_id
        assert [a.id for a in storage.ALERTS_DB] == ["b1"]
        assert storage.ALERTS_DB[0].fcm_token == TOKEN_B

        # Outbox, DEAD_TOKENS, and Journal cleaned for TOKEN_A only; TOKEN_B intact.
        assert "deliv_a1" not in outbox_mod.OUTBOX
        assert "deliv_b1" in outbox_mod.OUTBOX
        assert TOKEN_A not in outbox_mod.DEAD_TOKENS
        assert TOKEN_B in outbox_mod.DEAD_TOKENS
        assert "deliv_a1" not in journal_mod.JOURNAL
        assert "deliv_b1" in journal_mod.JOURNAL

        # Transfer ledger entry involving TOKEN_A removed; TOKEN_B -> TOKEN_C untouched.
        assert storage_transfer.is_token_transferred(TOKEN_C) is False
        assert storage_transfer.is_token_transferred(TOKEN_B) is True

        # Raw token never appears in logs.
        assert TOKEN_A not in caplog.text

        # Idempotent second call returns 200 with 0 counts and still leaves TOKEN_B intact.
        resp2 = client.post(
            "/api/device/erase",
            headers={"X-API-Key": TEST_API_KEY},
            json={"fcm_token": TOKEN_A},
        )
        assert resp2.status_code == 200
        assert resp2.json() == {
            "status": "erased",
            "alerts_removed": 0,
            "outbox_removed": 0,
            "journal_removed": 0,
            "transfer_records_removed": 0,
        }
        assert [a.id for a in storage.ALERTS_DB] == ["b1"]
