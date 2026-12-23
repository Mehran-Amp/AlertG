"""Phase D2 (42): Token-scoped device data erasure endpoint (`POST /api/device/erase`).

Removes all server data bound to a single device FCM token:
1. All alerts in `storage.ALERTS_DB` whose `fcm_token == payload.fcm_token`
   (mutated in-place under `app.state._db_lock` to preserve list identity,
   saved to disk OUTSIDE the lock via `save_alerts_to_disk_async`).
   Guests share `user_default`, so erasure is strictly by `fcm_token` — never by `user_id`.
2. Pending FCM outbox rows (`app.notifier.outbox.OUTBOX`) for that token or for the
   deleted alert IDs, plus matching delivery journal rows (`app.notifier.journal.JOURNAL`),
   and any `DEAD_TOKENS` entry for that token.
3. Active in-memory transfer codes for that token (`app.routes.transfer._ACTIVE_CODES`)
   and persisted SHA-256 transfer ledger entries (`app.storage_transfer`).
4. Any `fcm_token_tail`-matched device health record only if desired? No — `DEVICE_HEALTH`
   is keyed by `user_id` and stores only a 6-char tail; we never delete shared `user_id` rows.

Idempotent: calling again with the same or unknown token returns `200` with `0` counts.
Security: raw FCM tokens never appear in server logs.
"""

from __future__ import annotations

import logging
from typing import Set

from fastapi import APIRouter, HTTPException
from pydantic import BaseModel

import app.state as state
import app.storage as storage
from app.notifier import journal, outbox
from app.routes import transfer as transfer_routes
from app.security import API_DEP
from app.storage import save_alerts_to_disk_async
from app.storage_transfer import erase_transfer_records_for_token, hash_token

logger = logging.getLogger("anipricealert.device_erase")

router = APIRouter()

_MAX_TOKEN_LEN = 512


class DeviceEraseRequest(BaseModel):
    fcm_token: str


def _validate_fcm_token(raw: str) -> str:
    clean = (raw or "").strip()
    if not clean or len(clean) > _MAX_TOKEN_LEN:
        raise HTTPException(status_code=400, detail="Invalid fcm_token.")
    return clean


@router.post("/api/device/erase", dependencies=API_DEP)
@router.post("/device/erase", dependencies=API_DEP)
async def erase_device_data(req: DeviceEraseRequest):
    """Permanently erases all server-side data bound to `req.fcm_token`.

    Strictly token-scoped (never deletes by `user_id` because guests share `user_default`).
    Idempotent and safe under concurrent calls.
    """
    token = _validate_fcm_token(req.fcm_token)
    token_hash_prefix = hash_token(token)[:12]

    deleted_alert_ids: Set[str] = set()
    alerts_removed = 0

    # 1. Remove alerts bound to this exact fcm_token under _db_lock (in-place mutation).
    async with state._db_lock:
        kept = []
        for alert in storage.ALERTS_DB:
            alert_tok = (getattr(alert, "fcm_token", None) or "").strip()
            if alert_tok == token:
                alerts_removed += 1
                aid = getattr(alert, "id", None)
                if aid:
                    deleted_alert_ids.add(str(aid))
            else:
                kept.append(alert)
        if alerts_removed > 0:
            storage.ALERTS_DB[:] = kept

    # Persist ALERTS_DB outside _db_lock (matching existing alerts/transfer routes).
    if alerts_removed > 0:
        await save_alerts_to_disk_async(storage.ALERTS_DB)

    # 2. Remove pending outbox rows & delivery journal entries for this token / deleted alerts.
    outbox_removed = 0
    removed_delivery_ids: Set[str] = set()
    for eid, entry in list(outbox.OUTBOX.items()):
        if not isinstance(entry, dict):
            continue
        entry_tok = (entry.get("token") or "").strip()
        entry_blocked = (entry.get("blocked_token") or "").strip()
        entry_aid = str(entry.get("alert_id") or "")
        if (
            entry_tok == token
            or entry_blocked == token
            or (entry_aid and entry_aid in deleted_alert_ids)
        ):
            outbox.OUTBOX.pop(eid, None)
            outbox_removed += 1
            removed_delivery_ids.add(str(eid))

    outbox.DEAD_TOKENS.discard(token)
    if outbox_removed > 0:
        await outbox._save_outbox()

    journal_removed = 0
    for did, jentry in list(journal.JOURNAL.items()):
        if not isinstance(jentry, dict):
            continue
        jaid = str(jentry.get("alert_id") or "")
        if did in removed_delivery_ids or (jaid and jaid in deleted_alert_ids):
            journal.JOURNAL.pop(did, None)
            journal_removed += 1

    if journal_removed > 0:
        journal._update_metrics()
        journal._save_journal()

    # 3. Remove active in-memory transfer codes & persisted transfer ledger rows for this token.
    active_codes_removed = 0
    for code_key, code_entry in list(transfer_routes._ACTIVE_CODES.items()):
        entry_old_tok = (
            code_entry.get("old_token")
            if isinstance(code_entry, dict)
            else getattr(code_entry, "old_token", None)
        )
        if (entry_old_tok or "").strip() == token:
            transfer_routes._ACTIVE_CODES.pop(code_key, None)
            active_codes_removed += 1

    ledger_removed = erase_transfer_records_for_token(token)
    transfer_records_removed = active_codes_removed + ledger_removed

    logger.info(
        "[DeviceErase] erased token_hash=%s alerts=%d outbox=%d journal=%d transfer=%d",
        token_hash_prefix,
        alerts_removed,
        outbox_removed,
        journal_removed,
        transfer_records_removed,
    )

    return {
        "status": "erased",
        "alerts_removed": alerts_removed,
        "outbox_removed": outbox_removed,
        "journal_removed": journal_removed,
        "transfer_records_removed": transfer_records_removed,
    }
