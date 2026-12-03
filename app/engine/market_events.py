import os
import json
import time
import html
import asyncio
from datetime import datetime, timezone, timedelta
from typing import List, Dict, Any, Optional, Tuple
import httpx
from app.config import TELEGRAM_BOT_TOKEN, DATA_DIR
from app.security import _scrub, mask_identifier
import app.state as state
import app.storage as storage
from app.notifier.telegram import send_telegram_alert
from app.notifier.outbox import enqueue_alert_push
from app.engine.calendar import parse_event_start_utc

# In-Memory Cache for Market Events (Updated every 6 hours from live feeds)
MARKET_EVENTS_CACHE: List[Dict[str, Any]] = []
LAST_EVENTS_UPDATE: Optional[datetime] = None
EVENTS_SOURCE_MODE: str = "fallback"  # 'live' | 'cache' | 'fallback'
DISPATCHED_EVENT_IDS = set()

EVENTS_CACHE_FILE = os.path.join(DATA_DIR, "market_events_cache.json") if DATA_DIR != "." else "market_events_cache.json"

# High-Impact Filter Rules & Curated Seeds across 4 sectors:
# 1. Macro & Forex: FOMC, CPI, NFP, GDP (USD/EUR/GBP/JPY)
# 2. Energy: EIA Crude Oil Inventories, Natural Gas, OPEC+
# 3. Crypto: Halving, Major Hardforks, >$30M Token Unlocks, SEC/ETF rulings
# 4. Stocks: Mega-Cap Earnings (Magnificent 7)
CURATED_HIGH_IMPACT_CATALOG: List[Dict[str, Any]] = [
    {
        "id": "macro_fomc_rate",
        "category": "macro",
        "market": "Forex & Global",
        "title": "US Fed Interest Rate Decision (FOMC)",
        "summary": "Federal Reserve monetary policy announcement & benchmark rate decision. High volatility expected.",
        "impact": "high",
        "time_utc": "Wednesday 18:00 UTC",
        "badge_color": "#0284C7", # Sky Blue
        "symbol": "USD"
    },
    {
        "id": "macro_cpi_inflation",
        "category": "macro",
        "market": "Forex & Stocks",
        "title": "US CPI Inflation Index Release",
        "summary": "Bureau of Labor Statistics publishes monthly Consumer Price Index measuring consumer inflation.",
        "impact": "high",
        "time_utc": "Thursday 12:30 UTC",
        "badge_color": "#0284C7",
        "symbol": "USD"
    },
    {
        "id": "crypto_eth_upgrade",
        "category": "crypto",
        "market": "Ethereum Ecosystem",
        "title": "Ethereum Network Upgrade & Hard Fork",
        "summary": "Major Ethereum consensus and execution client upgrade activated across global validators.",
        "impact": "high",
        "time_utc": "Friday 14:00 UTC",
        "badge_color": "#10B981", # Emerald Green
        "symbol": "ETH"
    },
    {
        "id": "crypto_sol_unlock",
        "category": "crypto",
        "market": "Solana Ecosystem",
        "title": "Solana (SOL) >$50M Ecosystem Unlock",
        "summary": "Major foundation and liquidity token cliff unlocking into circulating supply.",
        "impact": "high",
        "time_utc": "Saturday 00:00 UTC",
        "badge_color": "#10B981",
        "symbol": "SOL"
    },
    {
        "id": "energy_eia_crude",
        "category": "energy",
        "market": "Crude Oil & Commodities",
        "title": "EIA US Crude Oil Inventories Report",
        "summary": "Weekly change in commercial crude oil barrels held by US firms. Key driver for WTI & Brent.",
        "impact": "high",
        "time_utc": "Wednesday 14:30 UTC",
        "badge_color": "#F59E0B", # Amber / Orange
        "symbol": "WTI"
    },
    {
        "id": "energy_opec_meeting",
        "category": "energy",
        "market": "Global Energy",
        "title": "OPEC+ Ministerial Production Quota Review",
        "summary": "Joint Ministerial Monitoring Committee meeting to determine voluntary oil supply cuts.",
        "impact": "high",
        "time_utc": "Upcoming Weekend",
        "badge_color": "#F59E0B",
        "symbol": "BRENT"
    },
    {
        "id": "stocks_nvda_earnings",
        "category": "stocks",
        "market": "NASDAQ / S&P 500",
        "title": "NVIDIA (NVDA) Q3 Fiscal Earnings Release",
        "summary": "Nvidia reports quarterly revenue, data center GPU sales, and AI infrastructure guidance.",
        "impact": "high",
        "time_utc": "Thursday 20:00 UTC (AMC)",
        "badge_color": "#8B5CF6", # Purple
        "symbol": "NVDA"
    },
    {
        "id": "stocks_aapl_earnings",
        "category": "stocks",
        "market": "NASDAQ / S&P 500",
        "title": "Apple (AAPL) Global Revenue & Hardware Results",
        "summary": "Apple announces quarterly iPhone, Mac, and Services segment financial performance.",
        "impact": "high",
        "time_utc": "Friday 20:30 UTC (AMC)",
        "badge_color": "#8B5CF6",
        "symbol": "AAPL"
    }
]

def format_telegram_market_event_card(event: Dict[str, Any], lang: str = "en") -> str:
    """Formats an upcoming market event into a rich Telegram card across all 10 supported languages."""
    from app.i18n import normalize_lang, t
    eff_lang = normalize_lang(lang, default="en")
    now_str = datetime.now(timezone.utc).strftime('%Y-%m-%d %H:%M UTC')
    category_title = event.get('category', 'macro').upper()
    title = html.escape(str(event.get('title', 'Market Event')))
    market = html.escape(str(event.get('market', 'Global Market')))
    summary = html.escape(str(event.get('summary', 'High-impact market catalyst.')))
    time_str = html.escape(str(event.get('time_utc', 'Today')))

    category_emojis = {
        'crypto': '🪙',
        'macro': '🌐',
        'energy': '🛢️',
        'stocks': '📈',
        'iran': '🇮🇷',
    }
    cat_emoji = category_emojis.get(event.get('category', '').lower(), '⚡')

    body = "\n".join([
        f"🏷️ <b>{t(eff_lang, 'category')}:</b> {cat_emoji} <code>{category_title}</code>",
        f"🎯 <b>{t(eff_lang, 'event')}:</b> <b>{title}</b>",
        f"🏛️ <b>{t(eff_lang, 'market_impact')}:</b> <code>{market}</code>",
        f"🕒 <b>{t(eff_lang, 'event_time')}:</b> <b><code>{time_str}</code></b>",
        f"⚠️ <b>{t(eff_lang, 'importance')}:</b> 🔴 <b>{t(eff_lang, 'high_impact_catalyst')}</b>",
        "",
        f"📢 <b>{t(eff_lang, 'key_details')}:</b>",
        f"<i>{summary}</i>"
    ])

    footer = "\n".join([
        f"🕒 <b>{t(eff_lang, 'dispatched')}:</b> <code>{now_str}</code>",
        f"⚡ <b>{t(eff_lang, 'engine')}:</b> <i>{t(eff_lang, 'engine_events')}</i>"
    ])

    return (
        f"🔔 <b>{t(eff_lang, 'upcoming_event_header')}</b>\n\n"
        f"<blockquote>{body}</blockquote>\n\n"
        f"<blockquote>{footer}</blockquote>"
    )

def format_telegram_event_reminder_card(
    event: Dict[str, Any],
    is_cancelled: bool = False,
    is_advance_notice: bool = False,
    lang: str = "en",
) -> str:
    """Formats an event reminder confirmation or 30-minute advance notice for Telegram in the user's language."""
    from app.i18n import normalize_lang, t
    eff_lang = normalize_lang(lang, default="en")
    category_title = event.get('category', 'macro').upper()
    title = html.escape(str(event.get('title', 'Market Event')))
    market = html.escape(str(event.get('market', 'Global Market')))
    summary = html.escape(str(event.get('summary', 'High-impact market catalyst.')))
    time_str = html.escape(str(event.get('time_utc', 'Upcoming')))

    category_emojis = {
        'crypto': '🪙',
        'macro': '🌐',
        'energy': '🛢️',
        'stocks': '📈',
        'iran': '🇮🇷',
    }
    cat_emoji = category_emojis.get(event.get('category', '').lower(), '⚡')

    if is_cancelled:
        return (
            f"🔕 <b>{t(eff_lang, 'reminder_cancelled_header')}</b>\n\n"
            f"<blockquote>"
            f"🏷️ <b>{t(eff_lang, 'category')}:</b> {cat_emoji} <code>{category_title}</code>\n"
            f"🎯 <b>{t(eff_lang, 'event')}:</b> <b>{title}</b>\n"
            f"🕒 <b>{t(eff_lang, 'scheduled_time')}:</b> <code>{time_str}</code>\n"
            f"ℹ️ <i>{t(eff_lang, 'reminder_cancelled_note')}</i>"
            f"</blockquote>"
        )

    if is_advance_notice:
        return (
            f"⏰ <b>{t(eff_lang, 'reminder_30m_header')}</b>\n\n"
            f"<blockquote>"
            f"🏷️ <b>{t(eff_lang, 'category')}:</b> {cat_emoji} <code>{category_title}</code>\n"
            f"🎯 <b>{t(eff_lang, 'event')}:</b> <b>{title}</b>\n"
            f"🏛️ <b>{t(eff_lang, 'market_impact')}:</b> <code>{market}</code>\n"
            f"🕒 <b>{t(eff_lang, 'event_time')}:</b> <b><code>{time_str}</code></b>\n"
            f"⚠️ <b>{t(eff_lang, 'status')}:</b> 🔴 <b>{t(eff_lang, 'starts_in_30m')}</b>\n\n"
            f"📢 <b>{t(eff_lang, 'key_catalyst_details')}:</b>\n"
            f"<i>{summary}</i>"
            f"</blockquote>"
        )

    return (
        f"🔔 <b>{t(eff_lang, 'reminder_confirmed_header')}</b>\n\n"
        f"<blockquote>"
        f"🏷️ <b>{t(eff_lang, 'category')}:</b> {cat_emoji} <code>{category_title}</code>\n"
        f"🎯 <b>{t(eff_lang, 'event')}:</b> <b>{title}</b>\n"
        f"🕒 <b>{t(eff_lang, 'event_time')}:</b> <b><code>{time_str}</code></b>\n"
        f"🏛️ <b>{t(eff_lang, 'market')}:</b> <code>{market}</code>\n\n"
        f"⚡ <b>{t(eff_lang, 'notice')}:</b> <i>{t(eff_lang, 'reminder_confirmed_note')}</i>"
        f"</blockquote>"
    )

# -------------------------------------------------------------------
# Persistent State: Sent Reminders & User Registrations (Phase 2B-2)
# -------------------------------------------------------------------

EVENTS_STATE_FILE = os.path.join(DATA_DIR, "market_events_state.json") if DATA_DIR != "." else "market_events_state.json"
EVENTS_STATE_TTL_SECONDS = 7 * 24 * 3600  # 7 days


def _load_events_state() -> Tuple[Dict[str, float], Dict[str, Dict[str, str]], Dict[str, float]]:
    """
    Loads sent reminders, user registrations, and per-user dispatched events from disk (Phase 2B-2 / FIX-5b).
    - Drops entries older than 7 days.
    - If corrupted, renames to .bad and returns empty state without crashing.
    """
    sent_reminders: Dict[str, float] = {}
    user_reminders: Dict[str, Dict[str, str]] = {}
    dispatched_events: Dict[str, float] = {}

    if os.path.exists(EVENTS_STATE_FILE):
        try:
            with open(EVENTS_STATE_FILE, "r", encoding="utf-8") as f:
                data = json.load(f)
            if isinstance(data, dict):
                now = time.time()
                raw_sent = data.get("sent_reminders", {})
                if isinstance(raw_sent, dict):
                    for k, ts in raw_sent.items():
                        try:
                            ts_float = float(ts)
                            if (now - ts_float) <= EVENTS_STATE_TTL_SECONDS:
                                sent_reminders[str(k)] = ts_float
                        except (ValueError, TypeError):
                            pass

                raw_user = data.get("user_reminders", {})
                if isinstance(raw_user, dict):
                    for ev_id, u_map in raw_user.items():
                        if isinstance(u_map, dict):
                            user_reminders[str(ev_id)] = {
                                str(uid): str(cid) for uid, cid in u_map.items() if cid
                            }

                raw_disp = data.get("dispatched_events", {})
                if isinstance(raw_disp, dict):
                    for k, ts in raw_disp.items():
                        try:
                            ts_float = float(ts)
                            if (now - ts_float) <= EVENTS_STATE_TTL_SECONDS:
                                dispatched_events[str(k)] = ts_float
                        except (ValueError, TypeError):
                            pass
        except Exception as e:
            print(f"⚠️ [MarketEvents] Could not read {EVENTS_STATE_FILE}: {e} (keeping a .bad copy)")
            try:
                os.replace(EVENTS_STATE_FILE, EVENTS_STATE_FILE + ".bad")
            except Exception:
                pass

    return sent_reminders, user_reminders, dispatched_events


def save_events_state(now: Optional[float] = None) -> None:
    """Atomically persists sent reminders, user registrations, and dispatched events to disk (Phase 2B-2 / FIX-5b)."""
    try:
        now_val = time.time() if now is None else float(now)
        pruned_sent = {
            k: ts for k, ts in SENT_REMINDERS.items()
            if (now_val - float(ts)) <= EVENTS_STATE_TTL_SECONDS
        }
        pruned_dispatched = {
            k: ts for k, ts in DISPATCHED_EVENTS.items()
            if (now_val - float(ts)) <= EVENTS_STATE_TTL_SECONDS
        }
        payload = json.dumps({
            "version": 1,
            "sent_reminders": pruned_sent,
            "user_reminders": EVENT_USER_REMINDERS,
            "dispatched_events": pruned_dispatched,
        }, ensure_ascii=False)
        tmp = f"{EVENTS_STATE_FILE}.tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            f.write(payload)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, EVENTS_STATE_FILE)
    except Exception as e:
        print(f"⚠️ [MarketEvents] Save state failed: {e}")


_init_sent, _init_user, _init_disp = _load_events_state()
# Sent reminders: 'event_id:chat_id:kind' -> timestamp (epoch seconds)
SENT_REMINDERS: Dict[str, float] = _init_sent
# Active reminders: event_id -> Dict[user_id, chat_id]
EVENT_USER_REMINDERS: Dict[str, Dict[str, str]] = _init_user
# Dispatched events: 'user_id:event_id:start_utc' -> timestamp (epoch seconds) (FIX-5b)
DISPATCHED_EVENTS: Dict[str, float] = _init_disp
# Per-chat/user dispatched event tracking set in memory
USER_DISPATCHED_EVENTS: Dict[str, set] = {}
for _k in DISPATCHED_EVENTS:
    _parts = _k.split(":")
    if len(_parts) >= 2:
        USER_DISPATCHED_EVENTS.setdefault(_parts[0], set()).add(_parts[1])


def mark_reminder_sent(event_id: str, chat_id: str, kind: str = "advance_30m", start_utc: Optional[int] = None, sent_at: Optional[float] = None) -> None:
    """Marks a reminder as sent (key includes start_utc if available) and persists state."""
    key = f"{event_id}:{chat_id}:{kind}:{start_utc}" if start_utc is not None else f"{event_id}:{chat_id}:{kind}"
    SENT_REMINDERS[key] = float(sent_at or time.time())
    save_events_state()


def is_reminder_sent(event_id: str, chat_id: str, kind: str = "advance_30m", start_utc: Optional[int] = None) -> bool:
    """Returns True if this reminder was already sent."""
    key = f"{event_id}:{chat_id}:{kind}:{start_utc}" if start_utc is not None else f"{event_id}:{chat_id}:{kind}"
    return key in SENT_REMINDERS


def user_supports_ack(user_id: str) -> bool:
    """Checks if any alert registered for user in ALERTS_DB or profile in USER_PROFILES_DB has ack_supported=True (Phase 2B-4 / FIX-5a)."""
    clean_uid = (user_id or "").strip().lower()
    if not clean_uid:
        return False
    prof = storage.USER_PROFILES_DB.get(clean_uid)
    if isinstance(prof, dict) and prof.get("ack_supported") is True:
        return True
    for a in storage.ALERTS_DB:
        if getattr(a, "user_id", "").lower() == clean_uid:
            if getattr(a, "ack_supported", False) is True:
                return True
    return False


class EventAlertStub:
    """Lightweight stub to allow market events to route through the outbox delivery pipeline (Phase 2B-4 / FIX-5a)."""
    def __init__(self, alert_id: str, user_id: str, fcm_token: str, telegram_chat_id: Optional[str] = None, ack_supported: Optional[bool] = None):
        self.id = alert_id
        self.user_id = user_id
        self.fcm_token = fcm_token
        self.telegram_chat_id = telegram_chat_id
        if ack_supported is not None:
            self.ack_supported = bool(ack_supported)
        else:
            self.ack_supported = user_supports_ack(user_id)


def resolve_user_fcm_token(user_id: str) -> Optional[str]:
    """Resolves FCM token for user: first from USER_PROFILES_DB, fallback to ALERTS_DB (Phase 2B-4)."""
    clean_uid = (user_id or "").strip().lower()
    if not clean_uid:
        return None

    # 1. Check USER_PROFILES_DB
    prof = storage.USER_PROFILES_DB.get(clean_uid, {})
    prof_token = (prof.get("fcm_token") or "").strip()
    if prof_token and not prof_token.startswith("dev_") and len(prof_token) >= 20:
        return prof_token

    # 2. Check ALERTS_DB for user's alerts
    for a in storage.ALERTS_DB:
        if getattr(a, "user_id", "").lower() == clean_uid:
            tok = (getattr(a, "fcm_token", None) or "").strip()
            if tok and not tok.startswith("dev_") and len(tok) >= 20:
                return tok

    return None


async def check_and_dispatch_30m_advance_reminders(
    client: Optional[httpx.AsyncClient] = None,
    now_ts: Optional[float] = None
) -> int:
    """
    Scans active user event reminders and sends a 30-minute advance notice (Phase 2B-3 & 2B-4).
    - Window: T - 30 minutes with 1-minute tolerance (1740s <= start_utc - now_ts <= 1860s).
    - Prevents duplicates via SENT_REMINDERS (key includes start_utc).
    - Persists sent state to disk so duplicates are prevented across server restarts.
    - Routes through enqueue_alert_push when user has an active FCM token (Phase 2B-4).
    Returns the number of reminders successfully dispatched.
    """
    if now_ts is None:
        now_ts = time.time()
    now_dt = datetime.fromtimestamp(now_ts, tz=timezone.utc)

    if not EVENT_USER_REMINDERS:
        return 0

    c = client or getattr(state, "http_client", None)
    dispatched_count = 0

    events = MARKET_EVENTS_CACHE if MARKET_EVENTS_CACHE else list(CURATED_HIGH_IMPACT_CATALOG)
    events_by_id = {e.get("id"): dict(e) for e in events if e.get("id")}

    for event_id, users_map in list(EVENT_USER_REMINDERS.items()):
        event = events_by_id.get(event_id)
        if not event:
            continue

        # Dynamically compute start_utc at check time (FIX-4a)
        time_val = event.get("time_utc") if event.get("time_utc") is not None else event.get("start_utc")
        start_utc = parse_event_start_utc(time_val, now_dt=now_dt)
        if start_utc is None:
            # Excluded from reminders per rule 2: unparseable or invalid
            continue
        event["start_utc"] = start_utc

        remaining = start_utc - now_ts
        # Window: T - 30 minutes with 1-minute tolerance (1800s +- 60s -> [1740, 1860])
        if not (1740 <= remaining <= 1860):
            continue

        for user_id, chat_id in list(users_map.items()):
            # Dedup key includes start_utc so changing event time doesn't suppress new reminder
            dedup_key = f"{event_id}:{user_id}:advance_30m:{start_utc}"
            if dedup_key in SENT_REMINDERS or (chat_id and f"{event_id}:{chat_id}:advance_30m:{start_utc}" in SENT_REMINDERS):
                continue

            try:
                from app.i18n import resolve_user_lang, t as i18n_t
                u_prof = storage.USER_PROFILES_DB.get(str(user_id).strip().lower(), {})
                u_lang = resolve_user_lang(user_profile=u_prof, default="en")
                localized_ev = event
                ev_cat = str(event.get("category") or "").strip().lower()
                ev_src_lang = str(event.get("source_lang") or "en").strip().lower()
                if ev_cat != "iran" and u_lang != ev_src_lang:
                    try:
                        from app.engine.market_events_translator import translate_events_for_language
                        translated_list = await translate_events_for_language([event], u_lang, client=c)
                        if translated_list:
                            localized_ev = translated_list[0]
                    except Exception:
                        localized_ev = event

                # 1. Telegram reminder card
                if chat_id and c is not None and TELEGRAM_BOT_TOKEN:
                    card_text = format_telegram_event_reminder_card(
                        localized_ev, is_cancelled=False, is_advance_notice=True, lang=u_lang
                    )
                    await send_telegram_alert(c, str(chat_id), card_text)

                # 2. FCM Outbox push (Phase 2B-4)
                fcm_token = resolve_user_fcm_token(user_id)
                if fcm_token:
                    remind_title = i18n_t(u_lang, "push_event_30m_title", title=localized_ev.get('title', 'Market Event'))
                    remind_body = i18n_t(u_lang, "push_event_30m_body", market=localized_ev.get('market', ''))
                    remind_payload = {
                        "type": "event_advance_reminder",
                        "event_id": str(event_id),
                        "start_utc": str(start_utc),
                        "category": str(localized_ev.get("category", "")),
                        "user_id": str(user_id),
                        "is_advance_notice": "true",
                        "lang": u_lang,
                    }
                    stub = EventAlertStub(
                        alert_id=f"remind_{event_id}_{user_id}",
                        user_id=user_id,
                        fcm_token=fcm_token,
                        telegram_chat_id=chat_id or None
                    )
                    await enqueue_alert_push(
                        alert=stub,
                        title=remind_title,
                        body=remind_body,
                        data_payload=remind_payload,
                        fallback_chat_id=str(chat_id) if chat_id else None
                    )

                SENT_REMINDERS[dedup_key] = now_ts
                if chat_id:
                    SENT_REMINDERS[f"{event_id}:{chat_id}:advance_30m:{start_utc}"] = now_ts
                save_events_state(now=now_ts)
                dispatched_count += 1
            except Exception as e:
                print(f"⚠️ [Advance Reminder Error] event={event_id} user={user_id}: {_scrub(e)}")

    return dispatched_count


async def register_user_event_reminder(
    client: httpx.AsyncClient,
    user_id: str,
    event_id: str,
    cancel: bool = False,
    chat_id: Optional[str] = None,
    fcm_token: Optional[str] = None
) -> Dict[str, Any]:
    """Registers or cancels a user's reminder for an upcoming market event and syncs with Telegram."""
    clean_uid = user_id.strip().lower()
    event = next((e for e in (MARKET_EVENTS_CACHE or CURATED_HIGH_IMPACT_CATALOG) if e.get('id') == event_id), None)
    if not event:
        return {"status": "error", "message": f"Event {event_id} not found."}

    # Store FCM token in profile if provided (Phase 2B-4)
    if fcm_token and clean_uid != 'user_default':
        prof = storage.USER_PROFILES_DB.setdefault(clean_uid, {"user_id": clean_uid})
        prof["fcm_token"] = str(fcm_token).strip()
        await storage.save_user_profiles_to_disk_async(storage.USER_PROFILES_DB)

    # Resolve target chat_id & language
    prof = storage.USER_PROFILES_DB.get(clean_uid, {})
    target_chat = chat_id or prof.get('telegram_chat_id')
    from app.i18n import resolve_user_lang
    u_lang = resolve_user_lang(user_profile=prof, default="en")
    localized_ev = event
    ev_cat = str(event.get("category") or "").strip().lower()
    ev_src_lang = str(event.get("source_lang") or "en").strip().lower()
    if ev_cat != "iran" and u_lang != ev_src_lang:
        try:
            from app.engine.market_events_translator import translate_events_for_language
            t_list = await translate_events_for_language([event], u_lang, client=client)
            if t_list:
                localized_ev = t_list[0]
        except Exception:
            localized_ev = event

    if cancel:
        if event_id in EVENT_USER_REMINDERS and clean_uid in EVENT_USER_REMINDERS[event_id]:
            del EVENT_USER_REMINDERS[event_id][clean_uid]
            if not EVENT_USER_REMINDERS[event_id]:
                del EVENT_USER_REMINDERS[event_id]
            save_events_state()
        if target_chat and TELEGRAM_BOT_TOKEN:
            msg = format_telegram_event_reminder_card(localized_ev, is_cancelled=True, lang=u_lang)
            await send_telegram_alert(client, target_chat, msg)
        return {"status": "ok", "message": "Reminder cancelled", "event_id": event_id}

    # Register reminder
    if event_id not in EVENT_USER_REMINDERS:
        EVENT_USER_REMINDERS[event_id] = {}
    if target_chat or fcm_token:
        EVENT_USER_REMINDERS[event_id][clean_uid] = target_chat or ""
        save_events_state()
        if target_chat and TELEGRAM_BOT_TOKEN:
            msg = format_telegram_event_reminder_card(localized_ev, is_cancelled=False, lang=u_lang)
            await send_telegram_alert(client, target_chat, msg)

    return {
        "status": "ok",
        "message": "Reminder set (30 minutes prior)",
        "event_id": event_id,
        "event_title": localized_ev.get('title'),
        "time_utc": localized_ev.get('time_utc')
    }


async def check_and_dispatch_event_notifications(client: httpx.AsyncClient):
    """
    Checks upcoming events and sends Telegram and FCM alerts to users who have opted into
    events notifications in their user profile (Phase 2B-4). Anti-spam tracks dispatches per user.
    Note: 30-minute advance reminders are managed by a dedicated 30s scheduler job (FIX-4b).
    """
    events = MARKET_EVENTS_CACHE if MARKET_EVENTS_CACHE else list(CURATED_HIGH_IMPACT_CATALOG)
    if not events:
        return

    high_impact_events = [ev for ev in events if ev.get('impact') == 'high']
    if not high_impact_events:
        return

    profiles = dict(storage.USER_PROFILES_DB)
    for user_id, prof in profiles.items():
        if not isinstance(prof, dict):
            continue
        chat_id = (prof.get('telegram_chat_id') or "").strip()
        events_tg_enabled = prof.get('events_telegram_enabled', False)
        events_notif_enabled = prof.get('events_notification_enabled', False)
        if not events_tg_enabled and not events_notif_enabled:
            continue

        clean_uid = str(user_id).strip().lower()
        if clean_uid not in USER_DISPATCHED_EVENTS:
            USER_DISPATCHED_EVENTS[clean_uid] = set()

        for ev in high_impact_events:
            ev_id = ev.get('id')
            if not ev_id:
                continue

            time_val = ev.get("time_utc") if ev.get("time_utc") is not None else ev.get("start_utc")
            start_utc = parse_event_start_utc(time_val)
            ev["start_utc"] = start_utc

            disp_key = f"{clean_uid}:{ev_id}:{start_utc}"
            chat_disp_key = f"{chat_id}:{ev_id}:{start_utc}" if chat_id else None

            if disp_key in DISPATCHED_EVENTS or (chat_disp_key and chat_disp_key in DISPATCHED_EVENTS):
                continue
            if ev_id in USER_DISPATCHED_EVENTS.get(clean_uid, set()):
                continue
            if chat_id and ev_id in USER_DISPATCHED_EVENTS.get(chat_id, set()):
                continue

            from app.i18n import resolve_user_lang, t as i18n_t
            u_lang = resolve_user_lang(user_profile=prof, default="en")

            category = ev.get('category', '').lower()
            if category == 'iran':
                if u_lang != 'fa' and prof.get('iran_markets_enabled') is not True:
                    continue
            cat_pref_key = f"events_{category}_enabled"
            if prof.get(cat_pref_key, True) is False:
                continue

            localized_ev = ev
            ev_src_lang = str(ev.get("source_lang") or "en").strip().lower()
            if category != "iran" and u_lang != ev_src_lang:
                try:
                    from app.engine.market_events_translator import translate_events_for_language
                    t_list = await translate_events_for_language([ev], u_lang, client=client)
                    if t_list:
                        localized_ev = t_list[0]
                except Exception:
                    localized_ev = ev

            # 1. Telegram dispatch (if chat_id present and telegram enabled)
            if chat_id and (events_tg_enabled or events_notif_enabled) and TELEGRAM_BOT_TOKEN:
                try:
                    msg = format_telegram_market_event_card(localized_ev, lang=u_lang)
                    await send_telegram_alert(client, chat_id, msg)
                    await asyncio.sleep(0.05) # Rate limit protection
                except Exception as e:
                    print(f"⚠️ [Event Telegram Send Error] user={mask_identifier(user_id)}: {_scrub(e)}")

            # 2. FCM Outbox dispatch (Phase 2B-4 / FIX-5a: FCM requires explicit opt-in via events_notification_enabled)
            if events_notif_enabled and prof.get('events_fcm_enabled', True):
                fcm_token = resolve_user_fcm_token(clean_uid)
                if fcm_token:
                    try:
                        title = i18n_t(u_lang, "push_market_event_title", title=localized_ev.get('title', 'Market Event'))
                        body = i18n_t(
                            u_lang,
                            "push_market_event_body",
                            market=localized_ev.get('market', ''),
                            time_utc=localized_ev.get('time_utc', ''),
                        )
                        data_payload = {
                            "type": "market_event",
                            "event_id": str(ev_id),
                            "category": str(localized_ev.get("category", "")),
                            "market": str(localized_ev.get("market", "")),
                            "time_utc": str(localized_ev.get("time_utc", "")),
                            "start_utc": str(localized_ev.get("start_utc", "")),
                            "user_id": str(clean_uid),
                            "lang": u_lang,
                        }
                        stub = EventAlertStub(
                            alert_id=f"ev_{ev_id}_{clean_uid}",
                            user_id=clean_uid,
                            fcm_token=fcm_token,
                            telegram_chat_id=chat_id or None
                        )
                        await enqueue_alert_push(
                            alert=stub,
                            title=title,
                            body=body,
                            data_payload=data_payload,
                            fallback_chat_id=chat_id or None
                        )
                    except Exception as e:
                        print(f"⚠️ [Event FCM Outbox Error] user={mask_identifier(user_id)}: {_scrub(e)}")

            now_ts = time.time()
            DISPATCHED_EVENTS[disp_key] = now_ts
            if chat_disp_key:
                DISPATCHED_EVENTS[chat_disp_key] = now_ts
            USER_DISPATCHED_EVENTS.setdefault(clean_uid, set()).add(ev_id)
            if chat_id:
                USER_DISPATCHED_EVENTS.setdefault(chat_id, set()).add(ev_id)
            save_events_state(now=now_ts)

def _save_events_cache_to_disk(events: List[Dict[str, Any]], updated_at: datetime) -> None:
    """Atomically saves verified live events to disk so transient outages still show real upcoming events."""
    try:
        payload = json.dumps({
            "version": 1,
            "updated_at": updated_at.isoformat(),
            "events": events,
        }, ensure_ascii=False)
        tmp = f"{EVENTS_CACHE_FILE}.tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            f.write(payload)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, EVENTS_CACHE_FILE)
    except Exception as e:
        print(f"⚠️ [MarketEvents] Save cache failed: {_scrub(e)}")


def _load_events_cache_from_disk(now_dt: Optional[datetime] = None) -> Tuple[List[Dict[str, Any]], Optional[datetime]]:
    """Loads non-expired cached live events from disk."""
    if not os.path.exists(EVENTS_CACHE_FILE):
        return [], None
    try:
        with open(EVENTS_CACHE_FILE, "r", encoding="utf-8") as f:
            data = json.load(f)
        if not isinstance(data, dict):
            return [], None
        now = now_dt or datetime.now(timezone.utc)
        cutoff_ts = int((now - timedelta(hours=2)).timestamp())
        raw_events = data.get("events") or []
        valid: List[Dict[str, Any]] = []
        for ev in raw_events:
            if not isinstance(ev, dict):
                continue
            start_utc = ev.get("start_utc")
            if isinstance(start_utc, int) and start_utc < cutoff_ts:
                continue
            valid.append(dict(ev))
        updated_at: Optional[datetime] = None
        raw_upd = data.get("updated_at")
        if isinstance(raw_upd, str) and raw_upd:
            try:
                updated_at = datetime.fromisoformat(raw_upd)
            except Exception:
                updated_at = None
        return valid, updated_at
    except Exception as e:
        print(f"⚠️ [MarketEvents] Load cache failed: {_scrub(e)}")
        return [], None


async def refresh_market_events(client: Optional[httpx.AsyncClient] = None):
    """
    Refreshes the Market Events cache every 6 hours from live global feeds
    (FairEconomy/ForexFactory, Nasdaq/Finnhub Earnings, DeFiLlama Unlocks),
    persists to disk, pre-warms Persian translations if DEEPSEEK_API_KEY is set,
    and falls back cleanly to non-expired disk cache if upstream feeds are temporarily down.
    """
    global MARKET_EVENTS_CACHE, LAST_EVENTS_UPDATE, EVENTS_SOURCE_MODE
    from app.engine.market_events_sources import fetch_all_live_market_events
    from app.engine.market_events_translator import translate_events_for_language
    import app.config as config

    owns_client = client is None and getattr(state, 'http_client', None) is None
    c = client or getattr(state, 'http_client', None) or httpx.AsyncClient(timeout=15.0)

    try:
        now_utc = datetime.now(timezone.utc)
        live_events = await fetch_all_live_market_events(c, now_dt=now_utc)

        if live_events:
            for ev in live_events:
                ev['last_synced'] = now_utc.isoformat()
            MARKET_EVENTS_CACHE = live_events
            LAST_EVENTS_UPDATE = now_utc
            EVENTS_SOURCE_MODE = "live"
            _save_events_cache_to_disk(live_events, now_utc)
            print(f"📅 [Market Events] Live sync complete. Loaded {len(MARKET_EVENTS_CACHE)} upcoming high-impact events.")
        else:
            disk_events, disk_updated = _load_events_cache_from_disk(now_dt=now_utc)
            if disk_events:
                MARKET_EVENTS_CACHE = disk_events
                LAST_EVENTS_UPDATE = disk_updated or now_utc
                EVENTS_SOURCE_MODE = "cache"
                print(f"📅 [Market Events] Upstream returned 0 live events; using {len(disk_events)} non-expired cached events.")
            elif not MARKET_EVENTS_CACHE:
                curated_events = [dict(ev) for ev in CURATED_HIGH_IMPACT_CATALOG]
                for ev in curated_events:
                    ev['last_synced'] = now_utc.isoformat()
                MARKET_EVENTS_CACHE = curated_events
                LAST_EVENTS_UPDATE = now_utc
                EVENTS_SOURCE_MODE = "fallback"
                print(f"📅 [Market Events] Fallback catalog loaded ({len(MARKET_EVENTS_CACHE)} events).")

        # Pre-warm Persian ('fa') translation cache in background for global (non-Iran) events only
        if config.DEEPSEEK_API_KEY and MARKET_EVENTS_CACHE:
            non_iran_events = [
                e for e in MARKET_EVENTS_CACHE
                if str(e.get("category") or "").strip().lower() != "iran"
            ]
            if non_iran_events:
                try:
                    await translate_events_for_language(non_iran_events, "fa", client=c)
                except Exception as tr_err:
                    print(f"⚠️ [Market Events] Pre-warm FA translation skipped: {_scrub(tr_err)}")

        # Dispatch Telegram & FCM notifications to subscribed users
        await check_and_dispatch_event_notifications(c)
    except Exception as e:
        print(f"⚠️ [Market Events Sync Error] {_scrub(e)}")
    finally:
        if owns_client:
            await c.aclose()


def get_market_events(categories: Optional[List[str]] = None, now_dt: Optional[datetime] = None) -> List[Dict[str, Any]]:
    """
    Retrieves cached high-impact market events, dynamically computing start_utc when missing,
    pruning expired live events (>2h old), and sorting chronologically.
    """
    now = now_dt or datetime.now(timezone.utc)
    cutoff_ts = int((now - timedelta(hours=2)).timestamp())
    using_live_cache = bool(MARKET_EVENTS_CACHE)
    raw = MARKET_EVENTS_CACHE if using_live_cache else list(CURATED_HIGH_IMPACT_CATALOG)
    events = []
    for e in raw:
        ev = dict(e)
        if not isinstance(ev.get('start_utc'), int):
            time_val = ev.get('time_utc') if ev.get('time_utc') is not None else ev.get('start_utc')
            ev['start_utc'] = parse_event_start_utc(time_val, now_dt=now)
        # Drop expired events when serving live/cached real schedules
        if using_live_cache and isinstance(ev.get('start_utc'), int) and ev['start_utc'] < cutoff_ts:
            continue
        events.append(ev)

    if using_live_cache:
        events.sort(key=lambda e: (e.get('start_utc') is None, int(e.get('start_utc') or 0)))

    if not categories:
        return events

    lower_cats = [c.lower() for c in categories]
    return [e for e in events if e.get('category', '').lower() in lower_cats]

