"""Phase C1 (41): Device-to-device guest alert transfer endpoints.

Endpoints (API key protected):
- POST /api/transfer/create {fcm_token} -> {code, expires_in}
- POST /api/transfer/redeem {code, new_fcm_token} -> {status, moved_count}

Design & Security Guarantees:
- 8-character single-use code from an unambiguous alphabet (no 0/O/1/I/L).
- Held in memory only (TTL 10 minutes; server restart invalidates active codes).
- At most one active code per source token.
- Constant-time comparison across active codes; generic error messages.
- Max 5 wrong attempts per client IP and per active code per 10 minutes
  (invalidating active codes once 5 bad guesses occur).
- Re-binds alerts under app.state._db_lock and persists outside the lock.
- Never leaves duplicate alert IDs; preserves new device's existing alerts and
  preserves Telegram chat IDs on moved alerts.
- Raw FCM tokens and transfer codes are NEVER logged or persisted to disk.
"""

from __future__ import annotations

import hmac
import logging
import re
import secrets
import time
from dataclasses import dataclass
from typing import Callable, Dict, List, Optional

from fastapi import APIRouter, HTTPException, Request
from pydantic import BaseModel

import app.storage as storage
from app.security import API_DEP
from app.state import _db_lock
from app.storage import save_alerts_to_disk_async
from app.storage_transfer import hash_token, record_transfer, reset_cache_for_testing

logger = logging.getLogger("anipricealert.transfer")

router = APIRouter()

# 31 unambiguous characters: A-Z excluding I, L, O; digits 2-9 excluding 0, 1.
TRANSFER_ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
TRANSFER_CODE_LENGTH = 8
TRANSFER_CODE_TTL_SECONDS = 600
TRANSFER_LOCKOUT_WINDOW_SECONDS = 600
TRANSFER_MAX_WRONG_ATTEMPTS = 5
_MAX_TOKEN_LEN = 512

_CODE_CLEAN_RE = re.compile(r"[\s\-]+")
_GENERIC_INVALID_CODE_DETAIL = "Invalid or expired transfer code."
_RATE_LIMITED_DETAIL = "Too many invalid attempts. Try again later."


@dataclass
class _TransferCodeEntry:
    code: str
    old_token: str
    old_token_hash: str
    created_at: float
    expires_at: float
    failed_attempts: int = 0


# In-memory active codes keyed by code string; server restart intentionally clears them.
_ACTIVE_CODES: Dict[str, _TransferCodeEntry] = {}
# Client IP -> list of wrong-attempt timestamps (within TRANSFER_LOCKOUT_WINDOW_SECONDS).
_IP_WRONG_ATTEMPTS: Dict[str, List[float]] = {}

# Injectable clock for deterministic unit tests.
_now_fn: Callable[[], float] = time.time


class TransferCreateRequest(BaseModel):
    fcm_token: str


class TransferRedeemRequest(BaseModel):
    code: str
    new_fcm_token: str


def _now() -> float:
    return float(_now_fn())


def _normalize_code(raw_code: Optional[str]) -> str:
    if not raw_code:
        return ""
    return _CODE_CLEAN_RE.sub("", str(raw_code).strip()).upper()


def _generate_unique_code() -> str:
    for _ in range(32):
        candidate = "".join(
            secrets.choice(TRANSFER_ALPHABET) for _ in range(TRANSFER_CODE_LENGTH)
        )
        if candidate not in _ACTIVE_CODES:
            return candidate
    raise RuntimeError("Failed to generate unique transfer code")


def _prune_expired_codes(now: float) -> None:
    expired = [k for k, entry in _ACTIVE_CODES.items() if entry.expires_at <= now]
    for k in expired:
        _ACTIVE_CODES.pop(k, None)


def _prune_ip_attempts(ip: str, now: float) -> List[float]:
    cutoff = now - TRANSFER_LOCKOUT_WINDOW_SECONDS
    recent = [ts for ts in _IP_WRONG_ATTEMPTS.get(ip, []) if ts > cutoff]
    if recent:
        _IP_WRONG_ATTEMPTS[ip] = recent
    else:
        _IP_WRONG_ATTEMPTS.pop(ip, None)
    return recent


def _extract_client_ip(request: Optional[Request]) -> str:
    if request is None:
        return "unknown"
    client_host = request.client.host if request.client and request.client.host else "unknown"
    # Trust X-Forwarded-For only when arriving from a local reverse proxy.
    if client_host in ("127.0.0.1", "::1"):
        xff = request.headers.get("x-forwarded-for") if request.headers else None
        if xff:
            first_ip = xff.split(",")[0].strip()
            if first_ip:
                return first_ip
    return client_host


def _record_wrong_attempt(client_ip: str, now: float) -> None:
    recent = _prune_ip_attempts(client_ip, now)
    recent.append(now)
    _IP_WRONG_ATTEMPTS[client_ip] = recent

    # Increment per-code wrong attempt counter on active codes and invalidate
    # any code that has reached the maximum allowed failed attempts.
    to_invalidate: List[str] = []
    for code_key, entry in _ACTIVE_CODES.items():
        entry.failed_attempts += 1
        if entry.failed_attempts >= TRANSFER_MAX_WRONG_ATTEMPTS:
            to_invalidate.append(code_key)
    for code_key in to_invalidate:
        removed = _ACTIVE_CODES.pop(code_key, None)
        if removed is not None:
            logger.info(
                "Transfer code invalidated after %d failed attempts (token_hash=%s)",
                removed.failed_attempts,
                removed.old_token_hash[:8],
            )


def reset_transfer_state_for_testing() -> None:
    """Resets in-memory codes, rate-limit counters, and hash-ledger cache for tests."""
    _ACTIVE_CODES.clear()
    _IP_WRONG_ATTEMPTS.clear()
    reset_cache_for_testing()


@router.post("/api/transfer/create", dependencies=API_DEP)
@router.post("/transfer/create", dependencies=API_DEP)
async def create_transfer_code(payload: TransferCreateRequest):
    token = (payload.fcm_token or "").strip()
    if not token or len(token) > _MAX_TOKEN_LEN:
        raise HTTPException(status_code=400, detail="Invalid fcm_token.")

    now = _now()
    token_hash = hash_token(token)

    async with _db_lock:
        owned_count = sum(
            1 for a in storage.ALERTS_DB if (a.fcm_token or "").strip() == token
        )
        if owned_count < 1:
            raise HTTPException(status_code=404, detail="Nothing to transfer.")

        _prune_expired_codes(now)
        # Enforce at most one active code per source token.
        stale_keys = [
            k for k, entry in _ACTIVE_CODES.items() if entry.old_token_hash == token_hash
        ]
        for k in stale_keys:
            _ACTIVE_CODES.pop(k, None)

        code = _generate_unique_code()
        _ACTIVE_CODES[code] = _TransferCodeEntry(
            code=code,
            old_token=token,
            old_token_hash=token_hash,
            created_at=now,
            expires_at=now + TRANSFER_CODE_TTL_SECONDS,
        )

    logger.info(
        "Transfer code created (token_hash=%s, owned_alerts=%d, ttl=%ds)",
        token_hash[:8],
        owned_count,
        TRANSFER_CODE_TTL_SECONDS,
    )
    return {"code": code, "expires_in": TRANSFER_CODE_TTL_SECONDS}


@router.post("/api/transfer/redeem", dependencies=API_DEP)
@router.post("/transfer/redeem", dependencies=API_DEP)
async def redeem_transfer_code(payload: TransferRedeemRequest, request: Request = None):
    new_token = (payload.new_fcm_token or "").strip()
    if not new_token or len(new_token) > _MAX_TOKEN_LEN:
        raise HTTPException(status_code=400, detail="Invalid new_fcm_token.")

    now = _now()
    client_ip = _extract_client_ip(request)
    code_norm = _normalize_code(payload.code)

    moved_alert_ids: List[str] = []
    old_token = ""
    old_hash = ""
    new_hash = hash_token(new_token)

    async with _db_lock:
        _prune_expired_codes(now)
        recent_attempts = _prune_ip_attempts(client_ip, now)
        if len(recent_attempts) >= TRANSFER_MAX_WRONG_ATTEMPTS:
            raise HTTPException(status_code=429, detail=_RATE_LIMITED_DETAIL)

        # Constant-time scan over all active codes without early exit.
        matched_entry: Optional[_TransferCodeEntry] = None
        code_bytes = code_norm.encode("utf-8")
        for entry in list(_ACTIVE_CODES.values()):
            is_match = hmac.compare_digest(code_bytes, entry.code.encode("utf-8"))
            if is_match and matched_entry is None:
                matched_entry = entry

        if matched_entry is None:
            _record_wrong_attempt(client_ip, now)
            raise HTTPException(status_code=400, detail=_GENERIC_INVALID_CODE_DETAIL)

        # Consume single-use code immediately.
        _ACTIVE_CODES.pop(matched_entry.code, None)
        old_token = matched_entry.old_token
        old_hash = matched_entry.old_token_hash

        # Re-bind all alerts belonging to old_token -> new_token while ensuring:
        # 1. Existing alerts already on new_token are preserved.
        # 2. Never leave two records with the same alert id in storage.ALERTS_DB.
        # 3. Telegram chat IDs remain intact on alerts.
        # 4. Mutate storage.ALERTS_DB in-place to preserve list identity.
        existing_non_old_by_id = {
            a.id: a
            for a in storage.ALERTS_DB
            if (a.fcm_token or "").strip() != old_token
        }

        updated_db = []
        seen_moved_ids = set()

        for alert in storage.ALERTS_DB:
            alert_token = (alert.fcm_token or "").strip()
            if alert_token != old_token:
                updated_db.append(alert)
                continue

            if alert.id in existing_non_old_by_id:
                # Alert ID already exists on destination/other device; avoid duplicate ID.
                existing = existing_non_old_by_id[alert.id]
                if (existing.fcm_token or "").strip() == new_token:
                    if not existing.telegram_chat_id and alert.telegram_chat_id:
                        existing.telegram_chat_id = alert.telegram_chat_id
                else:
                    # Re-bind the existing non-old copy to new_token if needed? No — only
                    # touch alerts owned by old_token or already on new_token; drop duplicate old copy.
                    pass
                continue

            if alert.id in seen_moved_ids:
                # Duplicate ID within old_token's own alerts: keep only one copy.
                continue

            alert.fcm_token = new_token
            seen_moved_ids.add(alert.id)
            moved_alert_ids.append(alert.id)
            updated_db.append(alert)

        storage.ALERTS_DB[:] = updated_db

    # Persist outside _db_lock (same deadlock-free pattern as app/routes/alerts.py).
    await save_alerts_to_disk_async(storage.ALERTS_DB)
    record_transfer(old_token, new_token, now_ts=int(now))

    for alert_id in moved_alert_ids:
        try:
            from app.notifier.outbox import on_alert_token_updated
            on_alert_token_updated(alert_id, new_token)
        except Exception:
            pass

    logger.info(
        "Transfer redeemed (old_hash=%s, new_hash=%s, moved=%d)",
        old_hash[:8],
        new_hash[:8],
        len(moved_alert_ids),
    )
    return {"status": "transferred", "moved_count": len(moved_alert_ids)}
