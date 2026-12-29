"""Phases AC2a, AC2b, AC3a: Google Sign-In, Telegram deep-link login, session & account routes."""

from __future__ import annotations

import asyncio
from datetime import datetime, timezone
import logging
import time
from typing import Any, Callable, Dict, List, Optional

from fastapi import APIRouter, Depends, Header, HTTPException, Request
from fastapi.responses import JSONResponse
from pydantic import BaseModel

import app.accounts as accounts
import app.auth_telegram_state as tg_state
import app.config as config
import app.storage as storage
from app.notifier import journal, outbox
from app.routes import devices as devices_mod
from app.routes.alerts import rebind_account_alerts
from app.security import API_DEP, extract_bearer_token, optional_session, require_session
from app.state import _db_lock, _prof_lock
from app.storage import save_alerts_to_disk_async, save_user_profiles_to_disk_async

try:
    from starlette.concurrency import run_in_threadpool
except ImportError:
    async def run_in_threadpool(func, *args, **kwargs):
        return await asyncio.to_thread(func, *args, **kwargs)

logger = logging.getLogger("anipricealert.auth")

router = APIRouter()

GOOGLE_RATE_LIMIT_PER_MIN = 10
TG_START_RATE_LIMIT_PER_MIN = 20
TG_POLL_RATE_LIMIT_PER_MIN = 60
_RATE_WINDOW_SECONDS = 60.0
_VALID_GOOGLE_ISSUERS = frozenset({"accounts.google.com", "https://accounts.google.com"})

_google_attempts_by_ip: Dict[str, List[float]] = {}
_tg_start_attempts_by_ip: Dict[str, List[float]] = {}
_tg_poll_attempts_by_nonce: Dict[str, List[float]] = {}

# Injectable clock for deterministic tests.
_now_fn: Callable[[], float] = time.time


class GoogleAuthRequest(BaseModel):
    id_token: str
    fcm_token: Optional[str] = None


class TelegramPollRequest(BaseModel):
    nonce: str
    poll_secret: str
    fcm_token: Optional[str] = None
    telegram_alerts_allowed: Optional[bool] = None


def _now() -> float:
    return float(_now_fn())


def _extract_client_ip(request: Optional[Request]) -> str:
    if request is None:
        return "unknown"
    client_host = request.client.host if request.client and request.client.host else "unknown"
    if client_host in ("127.0.0.1", "::1"):
        xff = request.headers.get("x-forwarded-for") if request.headers else None
        if xff:
            first_ip = xff.split(",")[0].strip()
            if first_ip:
                return first_ip
    return client_host


def _check_and_record_rate(
    buckets: Dict[str, List[float]],
    key: str,
    limit: int,
    now: float,
) -> None:
    cutoff = now - _RATE_WINDOW_SECONDS
    recent = [ts for ts in buckets.get(key, []) if ts > cutoff]
    if len(recent) >= limit:
        buckets[key] = recent
        raise HTTPException(status_code=429, detail="rate_limited")
    recent.append(now)
    buckets[key] = recent


def reset_auth_rate_limits_for_testing() -> None:
    _google_attempts_by_ip.clear()
    _tg_start_attempts_by_ip.clear()
    _tg_poll_attempts_by_nonce.clear()


def mask_email(email: Optional[str]) -> Optional[str]:
    """Masks an email address for UI display (e.g. `alice@gmail.com` -> `a***@gmail.com`)."""
    if not email:
        return None
    clean = str(email).strip().lower()
    if "@" not in clean:
        return "***"
    local, domain = clean.split("@", 1)
    if len(local) <= 1:
        return f"***@{domain}"
    return f"{local[0]}***@{domain}"


def _verify_google_token(id_token_str: str) -> Dict[str, Any]:
    """Verifies a Google ID token signature using `google-auth` (blocking; run in threadpool)."""
    from google.auth.transport import requests as google_requests
    from google.oauth2 import id_token as google_id_token

    return google_id_token.verify_oauth2_token(
        id_token_str,
        google_requests.Request(),
        audience=None,
    )


def _validate_google_claims(claims: Any, allowed_client_ids: List[str], now_sec: int) -> tuple[str, Optional[str]]:
    if not isinstance(claims, dict):
        raise ValueError("claims must be dict")
    aud = str(claims.get("aud") or "").strip()
    if not aud or aud not in allowed_client_ids:
        raise ValueError("invalid audience")
    iss = str(claims.get("iss") or "").strip()
    if iss not in _VALID_GOOGLE_ISSUERS:
        raise ValueError("invalid issuer")
    exp_raw = claims.get("exp")
    try:
        exp_val = int(exp_raw)
    except (TypeError, ValueError):
        raise ValueError("invalid exp")
    if exp_val <= now_sec:
        raise ValueError("token expired")
    if claims.get("email_verified") is not True:
        raise ValueError("email not verified")
    subject = str(claims.get("sub") or "").strip()
    if not subject:
        raise ValueError("missing sub")
    email_raw = claims.get("email")
    email = str(email_raw).strip().lower() if email_raw and str(email_raw).strip() else None
    return subject, email


async def _provider_names(acct_id: str) -> List[str]:
    idents = await accounts.list_identities(acct_id)
    seen: List[str] = []
    for item in idents:
        p = item.get("provider")
        if p and p not in seen:
            seen.append(p)
    return seen


def _no_store_json(content: Dict[str, Any], status_code: int = 200) -> JSONResponse:
    return JSONResponse(
        status_code=status_code,
        content=content,
        headers={"Cache-Control": "no-store"},
    )


async def _apply_telegram_alert_binding_on_auth(
    acct_id: str,
    tg_uid: str,
    *,
    alerts_allowed: bool,
) -> tuple[Optional[str], bool]:
    """Binds/clears Telegram bot alert delivery for [acct_id] based on subscription policy."""
    acct_lower = acct_id.strip().lower()
    clean_tg = str(tg_uid or "").strip()
    if not acct_lower or not clean_tg:
        return None, False

    now_iso = datetime.now(timezone.utc).isoformat()
    prof_changed = False
    alerts_enabled = False
    resolved_chat: Optional[str] = None

    async with _prof_lock:
        existing_prof = dict(storage.USER_PROFILES_DB.get(acct_lower) or {})
        if not alerts_allowed:
            if existing_prof and (
                existing_prof.get("is_connected")
                or existing_prof.get("telegram_chat_id")
            ):
                existing_prof["user_id"] = acct_lower
                existing_prof["telegram_chat_id"] = None
                existing_prof["is_connected"] = False
                existing_prof["updated_at"] = now_iso
                storage.USER_PROFILES_DB[acct_lower] = existing_prof
                prof_changed = True
            resolved_chat = None
            alerts_enabled = False
        elif existing_prof.get("telegram_alerts_opted_out") is True:
            resolved_chat = clean_tg
            alerts_enabled = False
        else:
            if (
                existing_prof.get("telegram_chat_id") != clean_tg
                or existing_prof.get("is_connected") is not True
                or existing_prof.get("user_id") != acct_lower
            ):
                existing_prof["user_id"] = acct_lower
                existing_prof["telegram_chat_id"] = clean_tg
                existing_prof["is_connected"] = True
                existing_prof["telegram_alerts_opted_out"] = False
                existing_prof["updated_at"] = now_iso
                storage.USER_PROFILES_DB[acct_lower] = existing_prof
                prof_changed = True
            resolved_chat = clean_tg
            alerts_enabled = True

    if prof_changed:
        await save_user_profiles_to_disk_async(storage.USER_PROFILES_DB)

    alerts_changed = False
    async with _db_lock:
        for alert in storage.ALERTS_DB:
            a_uid = (getattr(alert, "user_id", None) or "").strip().lower()
            if a_uid != acct_lower:
                continue
            cur_chat = (getattr(alert, "telegram_chat_id", None) or "").strip()
            if not alerts_allowed:
                if cur_chat:
                    alert.telegram_chat_id = None
                    alerts_changed = True
            elif alerts_enabled and not cur_chat:
                alert.telegram_chat_id = clean_tg
                alerts_changed = True

    if alerts_changed:
        await save_alerts_to_disk_async(storage.ALERTS_DB)

    return resolved_chat, alerts_enabled


@router.post("/api/auth/google", dependencies=API_DEP)
@router.post("/auth/google", dependencies=API_DEP)
async def auth_google(
    req: GoogleAuthRequest,
    request: Request = None,
    session_acct: Optional[str] = Depends(optional_session),
):
    now = _now()
    client_ip = _extract_client_ip(request)
    _check_and_record_rate(_google_attempts_by_ip, client_ip, GOOGLE_RATE_LIMIT_PER_MIN, now)

    allowed_ids = [str(c).strip() for c in getattr(config, "GOOGLE_CLIENT_IDS", []) if str(c).strip()]
    if not allowed_ids:
        raise HTTPException(status_code=503, detail="Google authentication is not configured.")

    raw_id_token = str(req.id_token or "").strip()
    if not raw_id_token:
        raise HTTPException(status_code=401, detail="invalid_token")

    try:
        claims = await run_in_threadpool(_verify_google_token, raw_id_token)
        subject, email = _validate_google_claims(claims, allowed_ids, int(now))
    except Exception:
        raise HTTPException(status_code=401, detail="invalid_token")

    active_session_acct = session_acct if isinstance(session_acct, str) and session_acct.strip() else None
    if active_session_acct:
        try:
            await accounts.link_identity(active_session_acct, "google", subject, email=email)
        except accounts.IdentityAlreadyLinked:
            return _no_store_json({"status": "already_linked"}, status_code=409)
        providers = await _provider_names(active_session_acct)
        return _no_store_json({
            "status": "linked",
            "acct_id": active_session_acct,
            "providers": providers,
            "created": False,
        })

    acct_id, created = await accounts.get_or_create_account_for_identity(
        "google",
        subject,
        email=email,
    )
    clean_fcm = str(req.fcm_token or "").strip() or None
    await accounts.revoke_all_sessions(acct_id)
    session_token = await accounts.create_session(acct_id, fcm_token=clean_fcm)
    if clean_fcm:
        await rebind_account_alerts(acct_id, clean_fcm)
    providers = await _provider_names(acct_id)
    return _no_store_json({
        "session_token": session_token,
        "acct_id": acct_id,
        "providers": providers,
        "created": created,
    })


@router.post("/api/auth/logout", dependencies=API_DEP)
@router.post("/auth/logout", dependencies=API_DEP)
async def auth_logout(authorization: Optional[str] = Header(None)):
    raw_token = extract_bearer_token(authorization)
    if not raw_token:
        raise HTTPException(status_code=401, detail={"status": "session_invalid"})
    acct_id = await accounts.resolve_session(raw_token)
    if not acct_id:
        raise HTTPException(status_code=401, detail={"status": "session_invalid"})
    await accounts.revoke_session(raw_token)
    return _no_store_json({"status": "logged_out"})


@router.get("/api/account", dependencies=API_DEP)
@router.get("/account", dependencies=API_DEP)
async def get_account_info(acct_id: str = Depends(require_session)):
    acct = await accounts.get_account(acct_id)
    if not acct:
        raise HTTPException(status_code=401, detail={"status": "session_invalid"})
    idents = await accounts.list_identities(acct_id)
    providers_out = []
    for item in idents:
        providers_out.append({
            "provider": item["provider"],
            "email_masked": mask_email(item.get("email")),
            "username": item.get("username"),
            "linked_at": item.get("linked_at", 0),
        })
    return _no_store_json({
        "acct_id": acct_id,
        "providers": providers_out,
        "created_at": acct.get("created_at", 0),
    })


@router.delete("/api/account", dependencies=API_DEP)
@router.delete("/account", dependencies=API_DEP)
async def delete_my_account(acct_id: str = Depends(require_session)):
    acct_lower = acct_id.strip().lower()
    deleted_alert_ids = set()
    alerts_removed = 0

    async with _db_lock:
        kept = []
        for alert in storage.ALERTS_DB:
            a_uid = (getattr(alert, "user_id", None) or "").strip().lower()
            if a_uid == acct_lower:
                alerts_removed += 1
                aid = getattr(alert, "id", None)
                if aid:
                    deleted_alert_ids.add(str(aid))
            else:
                kept.append(alert)
        if alerts_removed > 0:
            storage.ALERTS_DB[:] = kept

    if alerts_removed > 0:
        await save_alerts_to_disk_async(storage.ALERTS_DB)

    async with _prof_lock:
        prof_removed = storage.USER_PROFILES_DB.pop(acct_lower, None) is not None

    if prof_removed:
        await save_user_profiles_to_disk_async(storage.USER_PROFILES_DB)

    outbox_removed = 0
    removed_delivery_ids = set()
    for eid, entry in list(outbox.OUTBOX.items()):
        if not isinstance(entry, dict):
            continue
        entry_uid = (entry.get("user_id") or "").strip().lower()
        entry_aid = str(entry.get("alert_id") or "")
        if entry_uid == acct_lower or (entry_aid and entry_aid in deleted_alert_ids):
            outbox.OUTBOX.pop(eid, None)
            outbox_removed += 1
            removed_delivery_ids.add(str(eid))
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

    if acct_lower in devices_mod.DEVICE_HEALTH:
        devices_mod.DEVICE_HEALTH.pop(acct_lower, None)
        devices_mod.save_device_health_to_disk()

    await accounts.delete_account(acct_id)
    logger.info("[AccountDelete] deleted %s alerts=%d", acct_id, alerts_removed)
    return _no_store_json({"status": "deleted"})


@router.post("/api/auth/telegram/start", dependencies=API_DEP)
@router.post("/auth/telegram/start", dependencies=API_DEP)
async def auth_telegram_start(request: Request = None):
    now = _now()
    client_ip = _extract_client_ip(request)
    _check_and_record_rate(_tg_start_attempts_by_ip, client_ip, TG_START_RATE_LIMIT_PER_MIN, now)

    bot_username = str(getattr(config, "TELEGRAM_BOT_USERNAME", "") or "").strip().lstrip("@")
    if not bot_username:
        raise HTTPException(status_code=503, detail="Telegram login is not configured.")

    nonce, poll_secret = await tg_state.create_nonce(ttl_seconds=tg_state.DEFAULT_NONCE_TTL_SECONDS)
    return _no_store_json({
        "nonce": nonce,
        "poll_secret": poll_secret,
        "deep_link": f"https://t.me/{bot_username}?start=login_{nonce}",
        "expires_in": tg_state.DEFAULT_NONCE_TTL_SECONDS,
    })


@router.post("/api/auth/telegram/poll", dependencies=API_DEP)
@router.post("/auth/telegram/poll", dependencies=API_DEP)
async def auth_telegram_poll(
    req: TelegramPollRequest,
    session_acct: Optional[str] = Depends(optional_session),
):
    clean_nonce = str(req.nonce or "").strip()
    if not clean_nonce:
        raise HTTPException(status_code=401, detail="invalid")

    now = _now()
    _check_and_record_rate(_tg_poll_attempts_by_nonce, clean_nonce, TG_POLL_RATE_LIMIT_PER_MIN, now)

    status_tag, tg_uid, tg_username = await tg_state.consume_nonce_for_poll(clean_nonce, req.poll_secret)
    if status_tag == "pending":
        return _no_store_json({"status": "pending"})
    if status_tag != "confirmed" or not tg_uid:
        raise HTTPException(status_code=401, detail="invalid")

    alerts_allowed = req.telegram_alerts_allowed is not False

    active_session_acct = session_acct if isinstance(session_acct, str) and session_acct.strip() else None
    if active_session_acct:
        try:
            await accounts.link_identity(
                active_session_acct,
                "telegram",
                tg_uid,
                username=tg_username,
            )
        except accounts.IdentityAlreadyLinked:
            return _no_store_json({"status": "already_linked"}, status_code=409)
        bound_chat, tg_alerts_on = await _apply_telegram_alert_binding_on_auth(
            active_session_acct,
            tg_uid,
            alerts_allowed=alerts_allowed,
        )
        providers = await _provider_names(active_session_acct)
        return _no_store_json({
            "status": "linked",
            "acct_id": active_session_acct,
            "providers": providers,
            "created": False,
            "telegram_chat_id": bound_chat,
            "telegram_alerts_enabled": tg_alerts_on,
        })

    acct_id, created = await accounts.get_or_create_account_for_identity(
        "telegram",
        tg_uid,
        username=tg_username,
    )
    clean_fcm = str(req.fcm_token or "").strip() or None
    await accounts.revoke_all_sessions(acct_id)
    session_token = await accounts.create_session(acct_id, fcm_token=clean_fcm)
    if clean_fcm:
        await rebind_account_alerts(acct_id, clean_fcm)
    bound_chat, tg_alerts_on = await _apply_telegram_alert_binding_on_auth(
        acct_id,
        tg_uid,
        alerts_allowed=alerts_allowed,
    )
    providers = await _provider_names(acct_id)
    return _no_store_json({
        "status": "ok",
        "session_token": session_token,
        "acct_id": acct_id,
        "providers": providers,
        "created": created,
        "telegram_chat_id": bound_chat,
        "telegram_alerts_enabled": tg_alerts_on,
    })
