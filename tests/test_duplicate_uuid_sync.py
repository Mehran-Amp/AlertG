"""Phase 30a/30b: Duplicate UUID sync & startup deduplication regression tests.

Verifies that:
- Syncing the same alert ``id`` across FCM token rotations, within a single
  payload, across ``user_id`` casing changes, or during guest-to-account
  handover NEVER leaves duplicate records in ``storage.ALERTS_DB``.
- Multi-device ``user_default`` isolation is preserved when ``id``s are distinct.
- ``needs_attention`` / ``needs_attention_reason`` / ``attention_notified_at``
  are preserved when trigger signatures match and reset when signatures change.
- ``load_alerts_from_disk()`` self-heals existing duplicate ``id``s on disk and
  atomically persists the deduplicated list.
- ``storage.ALERTS_DB`` list identity is strictly preserved (in-place mutation).
"""

import json
import pytest


TOKEN_A = "token_a_" + ("a" * 60)
TOKEN_B = "token_b_" + ("b" * 60)


def _sample_alert_item(alert_id: str, fcm_token: str, target_price: float = 100.0) -> dict:
    return {
        "id": alert_id,
        "exchange": "binance",
        "symbol": "BTCUSDT",
        "target_price": target_price,
        "condition": "ABOVE",
        "condition_type": "priceThreshold",
        "is_active": True,
        "fcm_token": fcm_token,
    }


async def _noop_save(*args, **kwargs):
    return None


class TestDuplicateUuidSync:
    @pytest.mark.asyncio
    async def test_sync_user_default_two_tokens_same_id_keeps_single_record(self, monkeypatch):
        """Syncing the same id for user_default with two FCM tokens must keep only 1 record."""
        import app.routes.alerts as alerts_mod
        import app.storage as storage

        db_ref = []
        monkeypatch.setattr(storage, "ALERTS_DB", db_ref)
        monkeypatch.setattr(alerts_mod, "save_alerts_to_disk_async", _noop_save)

        shared_id = "audit-dup-uuid-0001"

        await alerts_mod.sync_user_alerts({
            "user_id": "user_default",
            "fcm_token": TOKEN_A,
            "sync_mode": "mirror",
            "alerts": [_sample_alert_item(shared_id, TOKEN_A, target_price=100.0)],
        })
        await alerts_mod.sync_user_alerts({
            "user_id": "user_default",
            "fcm_token": TOKEN_B,
            "sync_mode": "mirror",
            "alerts": [_sample_alert_item(shared_id, TOKEN_B, target_price=120.0)],
        })

        assert storage.ALERTS_DB is db_ref
        matching = [a for a in storage.ALERTS_DB if a.id == shared_id]
        assert len(matching) == 1, f"Expected 1 record for id={shared_id}, found {len(matching)}"
        assert matching[0].fcm_token == TOKEN_B
        assert matching[0].target_price == 120.0

    @pytest.mark.asyncio
    async def test_sync_duplicate_id_within_same_payload_keeps_single_record(self, monkeypatch):
        """A single sync payload containing the same id twice must store only 1 record."""
        import app.routes.alerts as alerts_mod
        import app.storage as storage

        monkeypatch.setattr(storage, "ALERTS_DB", [])
        monkeypatch.setattr(alerts_mod, "save_alerts_to_disk_async", _noop_save)

        shared_id = "audit-dup-uuid-batch-0002"

        res = await alerts_mod.sync_user_alerts({
            "user_id": "user_default",
            "fcm_token": TOKEN_A,
            "sync_mode": "mirror",
            "alerts": [
                _sample_alert_item(shared_id, TOKEN_A, target_price=100.0),
                _sample_alert_item(shared_id, TOKEN_A, target_price=110.0),
            ],
        })

        matching = [a for a in storage.ALERTS_DB if a.id == shared_id]
        assert len(matching) == 1, f"Expected 1 record for id={shared_id}, found {len(matching)}"
        assert matching[0].target_price == 110.0
        assert res["count"] == 1

    @pytest.mark.asyncio
    async def test_sync_user_default_merge_mode_two_tokens_same_id_keeps_single_record(self, monkeypatch):
        """Control: in merge mode, user_default deduplicates across two tokens."""
        import app.routes.alerts as alerts_mod
        import app.storage as storage

        monkeypatch.setattr(storage, "ALERTS_DB", [])
        monkeypatch.setattr(alerts_mod, "save_alerts_to_disk_async", _noop_save)

        shared_id = "audit-merge-uuid-0003"

        await alerts_mod.sync_user_alerts({
            "user_id": "user_default",
            "fcm_token": TOKEN_A,
            "sync_mode": "merge",
            "alerts": [_sample_alert_item(shared_id, TOKEN_A, target_price=100.0)],
        })
        await alerts_mod.sync_user_alerts({
            "user_id": "user_default",
            "fcm_token": TOKEN_B,
            "sync_mode": "merge",
            "alerts": [_sample_alert_item(shared_id, TOKEN_B, target_price=130.0)],
        })

        matching = [a for a in storage.ALERTS_DB if a.id == shared_id]
        assert len(matching) == 1
        assert matching[0].fcm_token == TOKEN_B
        assert matching[0].target_price == 130.0

    @pytest.mark.asyncio
    async def test_sync_named_user_two_tokens_same_id_keeps_single_record(self, monkeypatch):
        """Control: named user in mirror mode replaces prior record across tokens and casing."""
        import app.routes.alerts as alerts_mod
        import app.storage as storage

        monkeypatch.setattr(storage, "ALERTS_DB", [])
        monkeypatch.setattr(alerts_mod, "save_alerts_to_disk_async", _noop_save)

        shared_id = "audit-named-uuid-0004"

        await alerts_mod.sync_user_alerts({
            "user_id": "Named_User@Example.com",
            "fcm_token": TOKEN_A,
            "sync_mode": "mirror",
            "alerts": [_sample_alert_item(shared_id, TOKEN_A, target_price=100.0)],
        })
        await alerts_mod.sync_user_alerts({
            "user_id": "named_user@example.com",
            "fcm_token": TOKEN_B,
            "sync_mode": "mirror",
            "alerts": [_sample_alert_item(shared_id, TOKEN_B, target_price=140.0)],
        })

        matching = [a for a in storage.ALERTS_DB if a.id == shared_id]
        assert len(matching) == 1
        assert matching[0].fcm_token == TOKEN_B
        assert matching[0].target_price == 140.0

    @pytest.mark.asyncio
    async def test_create_alert_two_tokens_same_id_keeps_single_record(self, monkeypatch):
        """Control: POST /api/alerts updates in place by global id and keeps 1 record."""
        import app.routes.alerts as alerts_mod
        import app.storage as storage
        from app.models import AlertCreate

        monkeypatch.setattr(storage, "ALERTS_DB", [])
        monkeypatch.setattr(alerts_mod, "save_alerts_to_disk_async", _noop_save)
        monkeypatch.setattr(alerts_mod.config, "CRYPTO_VALIDATE_ALERTS", "false")

        shared_id = "audit-create-uuid-0005"

        await alerts_mod.create_alert(AlertCreate(
            id=shared_id,
            user_id="user_default",
            exchange="binance",
            symbol="BTCUSDT",
            target_price=100.0,
            condition="ABOVE",
            fcm_token=TOKEN_A,
        ))
        await alerts_mod.create_alert(AlertCreate(
            id=shared_id,
            user_id="user_default",
            exchange="binance",
            symbol="BTCUSDT",
            target_price=150.0,
            condition="ABOVE",
            fcm_token=TOKEN_B,
        ))

        matching = [a for a in storage.ALERTS_DB if a.id == shared_id]
        assert len(matching) == 1
        assert matching[0].fcm_token == TOKEN_B
        assert matching[0].target_price == 150.0

    @pytest.mark.asyncio
    async def test_sync_user_default_two_devices_distinct_ids_keeps_both(self, monkeypatch):
        """Multi-device guest isolation: distinct ids on different FCM tokens stay untouched."""
        import app.routes.alerts as alerts_mod
        import app.storage as storage

        monkeypatch.setattr(storage, "ALERTS_DB", [])
        monkeypatch.setattr(alerts_mod, "save_alerts_to_disk_async", _noop_save)

        await alerts_mod.sync_user_alerts({
            "user_id": "user_default",
            "fcm_token": TOKEN_A,
            "sync_mode": "mirror",
            "alerts": [_sample_alert_item("guest-device-a-id", TOKEN_A, target_price=100.0)],
        })
        await alerts_mod.sync_user_alerts({
            "user_id": "user_default",
            "fcm_token": TOKEN_B,
            "sync_mode": "mirror",
            "alerts": [_sample_alert_item("guest-device-b-id", TOKEN_B, target_price=200.0)],
        })

        ids = {a.id for a in storage.ALERTS_DB}
        assert ids == {"guest-device-a-id", "guest-device-b-id"}

    @pytest.mark.asyncio
    async def test_sync_guest_to_named_user_handover_same_id_keeps_single_record(self, monkeypatch):
        """Handover from user_default (TOKEN_A) to named user (TOKEN_B) with same id keeps 1 record."""
        import app.routes.alerts as alerts_mod
        import app.storage as storage

        monkeypatch.setattr(storage, "ALERTS_DB", [])
        monkeypatch.setattr(alerts_mod, "save_alerts_to_disk_async", _noop_save)

        shared_id = "audit-handover-uuid-0006"

        await alerts_mod.sync_user_alerts({
            "user_id": "user_default",
            "fcm_token": TOKEN_A,
            "sync_mode": "mirror",
            "alerts": [_sample_alert_item(shared_id, TOKEN_A, target_price=100.0)],
        })
        await alerts_mod.sync_user_alerts({
            "user_id": "owner@example.com",
            "fcm_token": TOKEN_B,
            "sync_mode": "merge",
            "alerts": [_sample_alert_item(shared_id, TOKEN_B, target_price=100.0)],
        })

        matching = [a for a in storage.ALERTS_DB if a.id == shared_id]
        assert len(matching) == 1
        assert matching[0].user_id == "owner@example.com"
        assert matching[0].fcm_token == TOKEN_B

    @pytest.mark.asyncio
    async def test_sync_preserves_needs_attention_on_matching_sig_and_resets_on_change(self, monkeypatch):
        """sync_user_alerts preserves needs_attention fields on matching trigger signature and clears on change."""
        import app.routes.alerts as alerts_mod
        import app.storage as storage
        from app.models import Alert

        shared_id = "audit-attention-uuid-0007"
        existing = Alert(
            id=shared_id,
            user_id="owner@example.com",
            exchange="binance",
            symbol="BTCUSDT",
            target_price=100.0,
            condition="ABOVE",
            condition_type="priceThreshold",
            fcm_token=TOKEN_A,
            is_active=True,
            last_checked_at=1776000000.0,
            needs_attention=True,
            needs_attention_reason="fetch_failed_3x",
            attention_notified_at=1776000005.0,
        )
        monkeypatch.setattr(storage, "ALERTS_DB", [existing])
        monkeypatch.setattr(alerts_mod, "save_alerts_to_disk_async", _noop_save)

        # 1. Same trigger signature -> attention state MUST survive sync
        await alerts_mod.sync_user_alerts({
            "user_id": "owner@example.com",
            "fcm_token": TOKEN_B,
            "sync_mode": "mirror",
            "alerts": [_sample_alert_item(shared_id, TOKEN_B, target_price=100.0)],
        })
        assert len(storage.ALERTS_DB) == 1
        synced = storage.ALERTS_DB[0]
        assert synced.needs_attention is True
        assert synced.needs_attention_reason == "fetch_failed_3x"
        assert synced.attention_notified_at == 1776000005.0
        assert synced.last_checked_at == 1776000000.0

        # 2. Trigger signature changed (target_price 100 -> 250) -> attention state MUST reset
        await alerts_mod.sync_user_alerts({
            "user_id": "owner@example.com",
            "fcm_token": TOKEN_B,
            "sync_mode": "mirror",
            "alerts": [_sample_alert_item(shared_id, TOKEN_B, target_price=250.0)],
        })
        assert len(storage.ALERTS_DB) == 1
        updated = storage.ALERTS_DB[0]
        assert updated.needs_attention is None
        assert updated.needs_attention_reason is None
        assert updated.attention_notified_at is None

    def test_load_alerts_from_disk_deduplicates_and_persists_freshest(self, monkeypatch, tmp_path):
        """load_alerts_from_disk self-heals duplicate ids on disk and keeps the freshest copy."""
        import app.config as config
        import app.storage as storage

        db_file = tmp_path / "alerts_data.json"
        dup_id = "058837b2-b145-4e34-9fda-dc874cbe6796"
        other_id = "unique-alert-uuid-0008"

        raw_records = [
            {
                "id": dup_id,
                "user_id": "user_default",
                "exchange": "binance",
                "symbol": "BTCUSDT",
                "target_price": 100.0,
                "condition": "ABOVE",
                "fcm_token": TOKEN_A,
                "last_checked_at": 1775000000.0,
                "created_at": "2026-04-01T00:00:00Z",
            },
            {
                "id": other_id,
                "user_id": "owner@example.com",
                "exchange": "tsetmc",
                "symbol": "فولاد",
                "target_price": 5000.0,
                "condition": "ABOVE",
                "fcm_token": TOKEN_B,
                "last_checked_at": 1776000100.0,
                "created_at": "2026-04-02T00:00:00Z",
            },
            {
                "id": dup_id,
                "user_id": "user_default",
                "exchange": "binance",
                "symbol": "BTCUSDT",
                "target_price": 120.0,
                "condition": "ABOVE",
                "fcm_token": TOKEN_B,
                "last_checked_at": 1776000500.0,
                "created_at": "2026-04-03T00:00:00Z",
            },
        ]
        db_file.write_text(json.dumps(raw_records, ensure_ascii=False), encoding="utf-8")

        monkeypatch.setattr(config, "ALERTS_DATA_FILE", str(db_file))
        monkeypatch.setattr(config, "DATA_DIR", str(tmp_path))

        loaded = storage.load_alerts_from_disk()
        assert len(loaded) == 2
        by_id = {a.id: a for a in loaded}
        assert set(by_id.keys()) == {dup_id, other_id}
        assert by_id[dup_id].fcm_token == TOKEN_B
        assert by_id[dup_id].target_price == 120.0
        assert by_id[dup_id].last_checked_at == 1776000500.0

        # Verify disk file was atomically cleaned too
        persisted = json.loads(db_file.read_text(encoding="utf-8"))
        assert len(persisted) == 2
        persisted_dups = [r for r in persisted if r["id"] == dup_id]
        assert len(persisted_dups) == 1
        assert persisted_dups[0]["fcm_token"] == TOKEN_B

    def test_load_alerts_from_disk_keeps_higher_last_checked_at_even_if_earlier(self, monkeypatch, tmp_path):
        """If the earlier duplicate has a newer last_checked_at than an unchecked later copy, keep the fresher one."""
        import app.config as config
        import app.storage as storage

        db_file = tmp_path / "alerts_data.json"
        dup_id = "058837b2-b145-4e34-9fda-dc874cbe6796"

        raw_records = [
            {
                "id": dup_id,
                "user_id": "user_default",
                "exchange": "binance",
                "symbol": "BTCUSDT",
                "target_price": 100.0,
                "condition": "ABOVE",
                "fcm_token": TOKEN_A,
                "last_checked_at": 1776000900.0,
                "created_at": "2026-04-01T00:00:00Z",
            },
            {
                "id": dup_id,
                "user_id": "user_default",
                "exchange": "binance",
                "symbol": "BTCUSDT",
                "target_price": 100.0,
                "condition": "ABOVE",
                "fcm_token": TOKEN_B,
                "last_checked_at": 0.0,
                "created_at": "2026-04-03T00:00:00Z",
            },
        ]
        db_file.write_text(json.dumps(raw_records, ensure_ascii=False), encoding="utf-8")

        monkeypatch.setattr(config, "ALERTS_DATA_FILE", str(db_file))
        monkeypatch.setattr(config, "DATA_DIR", str(tmp_path))

        loaded = storage.load_alerts_from_disk()
        assert len(loaded) == 1
        assert loaded[0].fcm_token == TOKEN_A
        assert loaded[0].last_checked_at == 1776000900.0
