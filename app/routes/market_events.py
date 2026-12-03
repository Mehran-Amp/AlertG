from datetime import datetime, timezone, timedelta
from typing import List, Optional
from fastapi import APIRouter, Query
from app.security import API_DEP
from app.engine import market_events as me
from app.engine.market_events_translator import translate_events_for_language
import app.state as state

router = APIRouter()

# Minimum cooldown between manual client-triggered refreshes to protect upstream feeds
_MANUAL_REFRESH_COOLDOWN_SEC = 180


@router.get("/api/market-events", dependencies=API_DEP)
@router.get("/market-events", dependencies=API_DEP)
async def fetch_market_events(
    category: Optional[List[str]] = Query(None, description="Optional category filters (crypto, macro, energy, stocks, iran)"),
    lang: str = Query("en", description="Target language code for exact event translation (fa, en, ar, ckb, tr, de, fr, es, ru, zh)"),
    include_iran: bool = Query(False, description="Include Iran Bourse & Economic events (auto-enabled for lang=fa or when Iran Markets is enabled)"),
    refresh: bool = Query(False, description="Force refresh from live upstream calendars (rate-limited)"),
):
    """
    Returns live upcoming high-impact market events (Crypto, Forex/Macro, Energy, Mega-Cap Stocks,
    and gated Iran Bourse/Economy catalysts) ordered chronologically, optionally translated accurately
    via server-side DeepSeek cache.
    """
    now = datetime.now(timezone.utc)
    needs_initial_sync = not me.MARKET_EVENTS_CACHE or me.LAST_EVENTS_UPDATE is None
    can_manual_refresh = (
        refresh
        and (
            me.LAST_EVENTS_UPDATE is None
            or (now - me.LAST_EVENTS_UPDATE) >= timedelta(seconds=_MANUAL_REFRESH_COOLDOWN_SEC)
        )
    )
    if needs_initial_sync or can_manual_refresh:
        await me.refresh_market_events(getattr(state, "http_client", None))

    events = me.get_market_events(categories=category, now_dt=now)
    norm_lang = (lang or "en").strip().lower()
    allow_iran = bool(include_iran or norm_lang == "fa")
    if not allow_iran:
        events = [e for e in events if str(e.get("category") or "").strip().lower() != "iran"]

    translatable_events = [
        e for e in events
        if str(e.get("category") or "").strip().lower() != "iran"
    ]
    needs_translation = bool(translatable_events) and (
        norm_lang != "en"
        or any(str(e.get("source_lang") or "en").strip().lower() != norm_lang for e in translatable_events)
    )
    if needs_translation:
        events = await translate_events_for_language(
            events,
            norm_lang,
            client=getattr(state, "http_client", None),
        )

    return {
        "status": "ok",
        "lang": norm_lang,
        "source_mode": me.EVENTS_SOURCE_MODE,
        "last_updated": me.LAST_EVENTS_UPDATE.isoformat() if me.LAST_EVENTS_UPDATE else None,
        "total": len(events),
        "events": events,
    }


@router.post("/api/market-events/remind", dependencies=API_DEP)
@router.post("/market-events/remind", dependencies=API_DEP)
async def set_event_reminder(payload: dict):
    """
    Registers a 30-minute advance notification reminder for a specific market event.
    Dispatches a real Telegram confirmation if user has connected their Telegram account.
    """
    from app.engine.market_events import register_user_event_reminder
    import httpx

    user_id = str(payload.get('user_id') or 'user_default').strip()
    event_id = str(payload.get('event_id') or '').strip()
    cancel = bool(payload.get('cancel', False))
    chat_id = payload.get('chat_id')
    fcm_token = payload.get('fcm_token')

    if not event_id:
        return {"status": "error", "message": "event_id is required"}

    client = state.http_client
    owns_client = client is None
    if client is None:
        client = httpx.AsyncClient(timeout=10.0)

    try:
        res = await register_user_event_reminder(
            client=client,
            user_id=user_id,
            event_id=event_id,
            cancel=cancel,
            chat_id=chat_id,
            fcm_token=fcm_token,
        )
        return res
    finally:
        if owns_client:
            await client.aclose()
