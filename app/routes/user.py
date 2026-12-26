from datetime import datetime, timezone
from typing import Optional
from fastapi import APIRouter, Depends, HTTPException

from app.config import CHAT_ID_RE
from app.security import API_DEP, mask_identifier, optional_session, resolve_owner
from app.models import UserTelegramUpdateRequest
from app.state import _db_lock
from app.storage import ALERTS_DB, USER_PROFILES_DB, save_alerts_to_disk_async, save_user_profiles_to_disk_async
import app.storage as storage

router = APIRouter()

@router.get("/api/user/{user_id}/telegram", dependencies=API_DEP)
@router.get("/user/{user_id}/telegram", dependencies=API_DEP)
async def get_user_telegram_status(
    user_id: str,
    session_acct: Optional[str] = Depends(optional_session),
):
    effective_owner = resolve_owner(user_id, session_acct)
    clean_uid = effective_owner.strip().lower()
    async with _db_lock:
        profile = storage.USER_PROFILES_DB.get(clean_uid)

        # 1. If profile has an active connection with a chat_id, return it immediately
        if profile and profile.get("is_connected") and profile.get("telegram_chat_id"):
            return profile

        # 2. Check if any alert for this user has telegram_chat_id
        saved_chat = None
        user_alert = next((a for a in storage.ALERTS_DB if a.user_id.lower() == clean_uid and a.telegram_chat_id), None)
        if user_alert and user_alert.telegram_chat_id:
            saved_chat = user_alert.telegram_chat_id

        # 3. No fallbacks to other users, user_default, or bots
        if saved_chat:
            existing_prof = profile if isinstance(profile, dict) else {}
            if not existing_prof.get("telegram_alerts_opted_out", False):
                profile = {
                    **existing_prof,
                    "user_id": clean_uid,
                    "telegram_chat_id": saved_chat,
                    "is_connected": True,
                    "updated_at": datetime.now(timezone.utc).isoformat()
                }
                storage.USER_PROFILES_DB[clean_uid] = profile
                await save_user_profiles_to_disk_async(storage.USER_PROFILES_DB)
                return profile

        if profile:
            return {
                "user_id": clean_uid,
                "telegram_chat_id": profile.get("telegram_chat_id") if profile.get("is_connected") else None,
                "is_connected": bool(profile.get("is_connected") and profile.get("telegram_chat_id")),
                "updated_at": profile.get("updated_at") or datetime.now(timezone.utc).isoformat()
            }

    return {
        "user_id": clean_uid,
        "telegram_chat_id": None,
        "is_connected": False,
        "updated_at": datetime.now(timezone.utc).isoformat()
    }

@router.post("/api/user/{user_id}/telegram", dependencies=API_DEP)
@router.post("/user/{user_id}/telegram", dependencies=API_DEP)
async def update_user_telegram_status(
    user_id: str,
    req: UserTelegramUpdateRequest,
    session_acct: Optional[str] = Depends(optional_session),
):
    raw_uid = (user_id or "").strip()
    if not raw_uid:
        raise HTTPException(status_code=400, detail="Invalid user_id.")
    effective_owner = resolve_owner(raw_uid, session_acct)
    clean_uid = effective_owner.strip().lower()

    clean_chat = req.chat_id.strip() if req.chat_id is not None and req.chat_id != "" else None
    if clean_chat and not CHAT_ID_RE.match(clean_chat):
        raise HTTPException(status_code=400, detail="Invalid telegram_chat_id.")

    async with _db_lock:
        existing_prof = storage.USER_PROFILES_DB.get(clean_uid, {})
        # If chat_id wasn't provided in payload, preserve existing saved chat ID
        if clean_chat is None and req.chat_id is None:
            clean_chat = existing_prof.get("telegram_chat_id")

        # Determine connection state
        # Only explicitly disconnect if req.is_connected is False AND req.chat_id == "" (explicit user unlink)
        is_explicit_unlink = (req.is_connected is False and (req.chat_id == "" or req.chat_id is None))
        effective_connected = False if is_explicit_unlink else (bool(clean_chat) and req.is_connected)

        profile = {
            **existing_prof,
            "user_id": clean_uid,
            "telegram_chat_id": clean_chat if effective_connected else (None if is_explicit_unlink else existing_prof.get("telegram_chat_id")),
            "is_connected": effective_connected,
            "telegram_alerts_opted_out": (not effective_connected) if (req.is_connected is False) else (False if effective_connected else bool(existing_prof.get("telegram_alerts_opted_out", False))),
            "updated_at": datetime.now(timezone.utc).isoformat()
        }
        if req.language is not None and str(req.language).strip():
            from app.i18n import normalize_lang
            profile["language"] = normalize_lang(req.language)
        if req.events_notification_enabled is not None:
            profile["events_notification_enabled"] = req.events_notification_enabled
        if req.events_telegram_enabled is not None:
            profile["events_telegram_enabled"] = req.events_telegram_enabled
        if req.events_crypto_enabled is not None:
            profile["events_crypto_enabled"] = req.events_crypto_enabled
        if req.events_macro_enabled is not None:
            profile["events_macro_enabled"] = req.events_macro_enabled
        if req.events_energy_enabled is not None:
            profile["events_energy_enabled"] = req.events_energy_enabled
        if req.events_stocks_enabled is not None:
            profile["events_stocks_enabled"] = req.events_stocks_enabled
        if req.events_iran_enabled is not None:
            profile["events_iran_enabled"] = req.events_iran_enabled
        if req.iran_markets_enabled is not None:
            profile["iran_markets_enabled"] = req.iran_markets_enabled

        storage.USER_PROFILES_DB[clean_uid] = profile

        # Synchronize active user alerts with their latest Telegram state and language
        resolved_lang = profile.get("language")
        for a in storage.ALERTS_DB:
            if a.user_id.lower() == clean_uid:
                if clean_chat and effective_connected:
                    a.telegram_chat_id = clean_chat
                elif is_explicit_unlink:
                    a.telegram_chat_id = None
                if resolved_lang:
                    a.language = resolved_lang

    await save_user_profiles_to_disk_async(storage.USER_PROFILES_DB)
    await save_alerts_to_disk_async(storage.ALERTS_DB)
    print(f"📱 [User Profile] Telegram updated for {mask_identifier(clean_uid)}: chat_id={mask_identifier(profile.get('telegram_chat_id'))}, connected={profile['is_connected']}, lang={profile.get('language')}")
    return profile

