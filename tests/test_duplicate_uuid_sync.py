"""Phase 30a: Duplicate UUID sync audit & regression tests.

Proves whether syncing the same alert ``id`` with two different FCM tokens
keeps only a single record in ``storage.ALERTS_DB``.

No production code is modified in Phase 30a; tests that reproduce currently
broken paths are marked ``xfail(strict=True)`` so the test suite stays green
now and forces removal of ``xfail`` once Phase 30b ships the fix.
"""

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
    @pytest.mark.xfail(
        strict=True,
        reason=(
            "Phase 30a audit: reproduces duplicate-id bug in sync_user_alerts "
            "mirror mode for user_default when fcm_token changes "
            "(app/routes/alerts.py:448-465). Remove xfail when fixed in 30b."
        ),
    )
    async def test_sync_user_default_two_tokens_same_id_keeps_single_record(self, monkeypatch):
        """Syncing the same id for user_default with two FCM tokens must keep only 1 record."""
        import app.routes.alerts as alerts_mod
        import app.storage as storage

        monkeypatch.setattr(storage, "ALERTS_DB", [])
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

        matching = [a for a in storage.ALERTS_DB if a.id == shared_id]
        assert len(matching) == 1, f"Expected 1 record for id={shared_id}, found {len(matching)}"
        assert matching[0].fcm_token == TOKEN_B
        assert matching[0].target_price == 120.0

    @pytest.mark.asyncio
    @pytest.mark.xfail(
        strict=True,
        reason=(
            "Phase 30a audit: sync_user_alerts does not deduplicate repeated ids "
            "within a single sync batch. Remove xfail when fixed in 30b."
        ),
    )
    async def test_sync_duplicate_id_within_same_payload_keeps_single_record(self, monkeypatch):
        """A single sync payload containing the same id twice must store only 1 record."""
        import app.routes.alerts as alerts_mod
        import app.storage as storage

        monkeypatch.setattr(storage, "ALERTS_DB", [])
        monkeypatch.setattr(alerts_mod, "save_alerts_to_disk_async", _noop_save)

        shared_id = "audit-dup-uuid-batch-0002"

        await alerts_mod.sync_user_alerts({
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

    @pytest.mark.asyncio
    async def test_sync_user_default_merge_mode_two_tokens_same_id_keeps_single_record(self, monkeypatch):
        """Control: in merge mode, user_default deduplicates by (user_id, id) across two tokens."""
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
        """Control: named user in mirror mode replaces prior record when user_id casing matches."""
        import app.routes.alerts as alerts_mod
        import app.storage as storage

        monkeypatch.setattr(storage, "ALERTS_DB", [])
        monkeypatch.setattr(alerts_mod, "save_alerts_to_disk_async", _noop_save)

        shared_id = "audit-named-uuid-0004"

        await alerts_mod.sync_user_alerts({
            "user_id": "named_user@example.com",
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
