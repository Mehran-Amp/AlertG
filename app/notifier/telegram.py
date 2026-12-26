import html
import re
import time
import asyncio
from typing import Optional, Any, Dict
import httpx
import app.config as config
from app.config import TELEGRAM_BOT_TOKEN, TELEGRAM_BOT_METADATA
from app.auth_telegram_state import confirm_nonce
from app.security import _scrub
from app.state import METRICS
import app.state as state
import app.storage as storage
from app.engine.formatter import format_exact_decimal, format_display_price

_LOGIN_START_RE = re.compile(r"^/start login_([A-Za-z0-9_-]{4,64})$")

# Persistent menu keyboard for Telegram Bot
TELEGRAM_BOT_KEYBOARD = {
    "keyboard": [
        [
            {"text": "START"},
            {"text": "Get Telegram ID"}
        ],
        [
            {"text": "Download App"}
        ]
    ],
    "resize_keyboard": True,
    "is_persistent": True
}

_DOWNLOAD_STORES = (
    ("appstore", "App Store"),
    ("googleplay", "Google Play"),
    ("myket", "Myket"),
    ("cafebazaar", "Cafe Bazaar"),
)


def build_download_reply() -> tuple[str, Optional[dict]]:
    """Builds the English download message and inline store buttons from app config."""
    stores = (config.get_store_release_metadata() or {}).get("stores") or {}
    buttons = []
    coming_soon = []

    for store_key, label in _DOWNLOAD_STORES:
        url = str((stores.get(store_key) or {}).get("store_url") or "").strip()
        if url.startswith(("https://", "http://")):
            buttons.append({"text": label, "url": url})
        else:
            coming_soon.append(label)

    rows = [buttons[i:i + 2] for i in range(0, len(buttons), 2)]
    lines = [
        "📲 <b>Download ANI PriceAlert</b>",
        "",
        "<blockquote>",
        "Choose your preferred store below to install or update the app.",
        "</blockquote>",
    ]
    if coming_soon:
        soon_lines = "\n".join(f"• {name}: <i>Coming soon</i>" for name in coming_soon)
        lines.extend(["", f"<blockquote>{soon_lines}</blockquote>"])

    reply_markup = {"inline_keyboard": rows} if rows else None
    return "\n".join(lines), reply_markup

def get_exchange_display_name(exchange_id: str) -> str:
    mapping = {
        'nobitex': 'Nobitex', 'wallex': 'Wallex', 'binance': 'Binance',
        'tabdeal': 'Tabdeal', 'kifpool': 'Kifpool', 'kucoin': 'KuCoin',
        'mexc': 'MEXC', 'gateio': 'Gate.io', 'gate': 'Gate.io',
        'okx': 'OKX', 'bybit': 'Bybit',
        'lbank': 'LBank', 'bitget': 'Bitget', 'kraken': 'Kraken', 'htx': 'HTX', 'huobi': 'HTX',
        'bingx': 'BingX', 'coinbase': 'Coinbase', 'xt': 'XT.COM', 'toobit': 'Toobit',
        'poloniex': 'Poloniex', 'bitfinex': 'Bitfinex',
        'bitbarg': 'BitBarg', 'tetherland': 'Tetherland', 'abantether': 'AbanTether',
        'global_stocks': 'Global Stocks', 'stocks': 'Stocks', 'forex': 'Forex',
        'macro': 'Macro', 'bonds': 'Bonds', 'wallstreet': 'Wall Street', 'iran_market': 'IR_M',
        'tsetmc': 'بورس ایران',
        # Catalog exchanges that need explicit casing (capitalize() would
        # lowercase internal letters like "ö" in "Deutsche börse").
        'deutsche börse': 'Deutsche Börse',
        'euronext paris': 'Euronext Paris',
        'us treasury': 'US Treasury',
        'forex major': 'Forex Major',
        'us indices': 'US Indices',
        'tokyo stock exchange': 'Tokyo Stock Exchange',
        'london stock exchange': 'London Stock Exchange',
        'nyse arca': 'NYSE Arca',
    }
    return mapping.get((exchange_id or '').lower(), (exchange_id or 'Market').capitalize())

TELEGRAM_5XX_BACKOFF = (1.0, 3.0, 7.0)

async def send_telegram_alert(
    client: httpx.AsyncClient,
    chat_id: str,
    message: str,
    bot_token: Optional[str] = None,
    reply_markup: Optional[dict] = None
) -> bool:
    token = bot_token or TELEGRAM_BOT_TOKEN
    if not token or not chat_id:
        return False

    url = f"https://api.telegram.org/bot{token}/sendMessage"
    payload = {
        "chat_id": chat_id,
        "text": message,
        "parse_mode": "HTML",
        "disable_web_page_preview": True,
        "reply_markup": reply_markup if reply_markup is not None else TELEGRAM_BOT_KEYBOARD
    }

    retried_429 = False
    max_5xx_attempts = 3
    attempt_5xx = 0

    while True:
        try:
            res = await client.post(url, json=payload, timeout=6.0)
            status = res.status_code

            if status == 200:
                METRICS["telegram_sent"] = METRICS.get("telegram_sent", 0) + 1
                return True

            if status == 429:
                if not retried_429:
                    retried_429 = True
                    retry_after = 1.0
                    try:
                        data = res.json()
                        if isinstance(data, dict):
                            retry_after = float(data.get("parameters", {}).get("retry_after", 1.0))
                    except Exception:
                        pass
                    if "retry-after" in res.headers:
                        try:
                            retry_after = float(res.headers["retry-after"])
                        except Exception:
                            pass
                    sleep_sec = max(0.0, min(float(retry_after), 30.0))
                    await asyncio.sleep(sleep_sec)
                    continue
                else:
                    print(f"⚠️ [Telegram API 429] Rate limit persists after retry for {chat_id}")
                    return False

            if 500 <= status < 600:
                attempt_5xx += 1
                if attempt_5xx < max_5xx_attempts:
                    delay = TELEGRAM_5XX_BACKOFF[attempt_5xx - 1] if attempt_5xx - 1 < len(TELEGRAM_5XX_BACKOFF) else 7.0
                    await asyncio.sleep(delay)
                    continue
                else:
                    print(f"⚠️ [Telegram API {status}] 5xx persistent error after {max_5xx_attempts} attempts for {chat_id}: {_scrub(res.text)}")
                    return False

            if status == 400 and payload.get("parse_mode") == "HTML":
                import re
                plain_text = re.sub(r'<[^>]+>', '', message)
                payload["parse_mode"] = None
                payload["text"] = plain_text
                continue

            # Other 4xx (non-429) or persistent 400 fail without further retry
            print(f"⚠️ [Telegram API {status}] Dispatch failed (no retry) for {chat_id}: {_scrub(res.text)}")
            return False

        except (httpx.TimeoutException, httpx.RequestError) as net_err:
            attempt_5xx += 1
            if attempt_5xx < max_5xx_attempts:
                delay = TELEGRAM_5XX_BACKOFF[attempt_5xx - 1] if attempt_5xx - 1 < len(TELEGRAM_5XX_BACKOFF) else 7.0
                await asyncio.sleep(delay)
                continue
            else:
                print(f"⚠️ [Telegram Network Error] Failed after {max_5xx_attempts} attempts for {chat_id}: {_scrub(net_err)}")
                return False
        except Exception as e:
            print(f"⚠️ [Telegram Dispatch Error] {_scrub(e)}")
            return False

_RECENT_ADMIN_ALERTS: Dict[str, float] = {}

async def notify_admin_telegram(message: str, client: Optional[httpx.AsyncClient] = None):
    """
    Sends critical operational notification to admin Telegram chat with flood suppression:
    - Provider outages / errors
    - Provider quota usage > 80%
    - Failed or halted catalog syncs
    """
    from app.config import TELEGRAM_ADMIN_CHAT_ID
    target_chat = TELEGRAM_ADMIN_CHAT_ID
    if not target_chat:
        print(f"ℹ️ [Admin Telegram Alert] (No TELEGRAM_ADMIN_CHAT_ID set): {message}")
        return

    # Deduplication & Flood Guard: Suppress identical alert within 120 seconds
    now = time.time()
    last_sent = _RECENT_ADMIN_ALERTS.get(message, 0.0)
    if (now - last_sent) < 120.0:
        return
    _RECENT_ADMIN_ALERTS[message] = now
    if len(_RECENT_ADMIN_ALERTS) > 100:
        cutoff = now - 3600.0
        for k in list(_RECENT_ADMIN_ALERTS.keys()):
            if _RECENT_ADMIN_ALERTS[k] < cutoff:
                _RECENT_ADMIN_ALERTS.pop(k, None)

    c = client or getattr(state, 'http_client', None)
    if c is None:
        class _FallbackClient:
            async def post(self, *a, **kw): pass
        c = _FallbackClient()
    await send_telegram_alert(c, target_chat, message)

def format_alert_registered_telegram_msg(alert: Any, lang: Optional[str] = None) -> str:
    """Formats a sleek confirmation message when an alert is added to the server using quotes."""
    from app.i18n import resolve_user_lang, t
    eff_lang = resolve_user_lang(
        alert=alert,
        user_profile={"language": lang} if (lang and str(lang).strip()) else None,
        default="fa",
    )
    if str(getattr(alert, 'exchange', '') or '').lower() == 'tsetmc':
        from app.markets.iran_bourse.messages import telegram_registered
        return telegram_registered(alert, lang=eff_lang)
    display_symbol = getattr(alert, 'symbol', '') or ''
    if '/' not in display_symbol and len(display_symbol) > 3:
        for q in ['USDT', 'USDC', 'BUSD', 'FDUSD', 'EUR', 'USD', 'TMN', 'IRT', 'BTC', 'ETH']:
            if display_symbol.endswith(q) and len(display_symbol) > len(q):
                display_symbol = f"{display_symbol[:-len(q)]}/{q}"
                break
    exchange_name = get_exchange_display_name(getattr(alert, 'exchange', ''))

    condition = (getattr(alert, 'condition', 'ABOVE') or 'ABOVE').upper()
    cond_arrow = "▲" if condition == "ABOVE" else "▼"
    if condition == "BOTHSIDES":
        cond_arrow = "⇅"

    cond_type = getattr(alert, 'condition_type', 'priceThreshold')
    percent_val = getattr(alert, 'percent', None)
    delta_abs_val = getattr(alert, 'delta_absolute', None)
    target_price = getattr(alert, 'target_price', 0.0) or 0.0
    tmn_lbl = t(eff_lang, 'toman')

    if cond_type == "percentChange" and percent_val:
        target_repr = f"{percent_val:g}%"
    elif cond_type == "absolutePriceChange" and delta_abs_val and delta_abs_val > 0:
        counter = (getattr(alert, 'counter_currency', '') or '').strip().upper()
        sym_raw = (getattr(alert, 'symbol', '') or '').strip().upper()
        is_tmn = counter in ('TMN', 'IRT', 'RLS') or sym_raw.endswith(('TMN', 'IRT', 'RLS')) or getattr(alert, 'exchange', '').lower() in ('tse', 'iran_market')
        delta_str = format_display_price(delta_abs_val, currency_prefix="$", is_tmn=is_tmn, tmn_label=tmn_lbl)
        prefix = "±" if condition == "BOTHSIDES" else ("+" if condition == "ABOVE" else "-")
        target_repr = f"{prefix}{delta_str}"
    else:
        counter = (getattr(alert, 'counter_currency', '') or '').strip().upper()
        sym_raw = (getattr(alert, 'symbol', '') or '').strip().upper()
        is_tmn = counter in ('TMN', 'IRT', 'RLS') or sym_raw.endswith(('TMN', 'IRT', 'RLS')) or getattr(alert, 'exchange', '').lower() in ('tse', 'iran_market')
        target_repr = format_display_price(target_price, currency_prefix="$", is_tmn=is_tmn, tmn_label=tmn_lbl)

    features = []
    interval_sec = getattr(alert, 'check_interval_seconds', 180)
    if interval_sec >= 86400 and interval_sec % 86400 == 0:
        features.append(f"⏱️ {interval_sec // 86400}d")
    elif interval_sec >= 3600 and interval_sec % 3600 == 0:
        features.append(f"⏱️ {interval_sec // 3600}h")
    elif interval_sec % 60 == 0:
        features.append(f"⏱️ {interval_sec // 60}m")
    else:
        features.append(f"⏱️ {interval_sec}s")

    if getattr(alert, 'sound_enabled', True):
        features.append("🔊")
    if getattr(alert, 'vibration_enabled', True):
        features.append("📳")
    if getattr(alert, 'tts_enabled', False):
        features.append("🗣️")
    if getattr(alert, 'trigger_mode', 'oneShot') == "recurring":
        features.append("🔄")

    feat_str = " ".join(features)

    lines = [
        f"✅ <b>{html.escape(display_symbol)}</b> <code>{target_repr}</code> {cond_arrow}",
        f"🏛️ {html.escape(exchange_name)} | {feat_str}"
    ]
    custom_n = getattr(alert, 'note', None) or getattr(alert, 'upper_note', None) or getattr(alert, 'lower_note', None)
    if custom_n and str(custom_n).strip():
        n = str(custom_n).strip()
        if n.startswith('📝'):
            n = n[1:].strip()
        if n:
            lines.append(f"📝 {html.escape(n)}")

    body = "\n".join(lines)
    return f"<blockquote>{body}</blockquote>"

def format_telegram_history_card(
    alert: Any,
    current_price: float,
    triggered_target: Optional[float] = None,
    previous_price: Optional[float] = None,
    cached_meta: Optional[dict] = None,
    custom_note: Optional[str] = None,
    lang: Optional[str] = None,
) -> str:
    """
    Formats a rich Telegram notification matching the exact structure and visual fields
    of the app's History card across all 10 supported languages.
    Defaults to English when `lang` is None for strict backward compatibility.
    """
    if str(getattr(alert, 'exchange', '') or '').lower() == 'tsetmc':
        from app.markets.iran_bourse.messages import telegram_history_card
        return telegram_history_card(alert, current_price, triggered_target, previous_price, cached_meta, custom_note, lang=lang)
    from datetime import datetime, timezone
    from app.i18n import normalize_lang, t

    eff_lang = normalize_lang(lang, default="en") if lang else "en"

    # 1. Symbol & Market
    display_symbol = getattr(alert, 'symbol', '') or ''
    if '/' not in display_symbol and len(display_symbol) > 3:
        for q in ['USDT', 'USDC', 'BUSD', 'FDUSD', 'EUR', 'USD', 'TMN', 'IRT', 'BTC', 'ETH']:
            if display_symbol.endswith(q) and len(display_symbol) > len(q):
                display_symbol = f"{display_symbol[:-len(q)]}/{q}"
                break

    raw_exchange = str(getattr(alert, 'exchange', '') or '')
    exchange_name = get_exchange_display_name(raw_exchange)
    exchange_badge = exchange_name.upper()

    # 2. Condition Type & Direction
    cond_type_raw = str(getattr(alert, 'condition_type', '') or 'priceThreshold')
    cond_key = f"cond_{cond_type_raw}"
    cond_type_label = t(eff_lang, cond_key) if cond_type_raw in (
        'priceThreshold', 'percentChange', 'absolutePriceChange', 'volumeChange', 'macro'
    ) else cond_type_raw

    direction_raw = str(getattr(alert, 'direction', '') or getattr(alert, 'condition', '') or 'above').lower()
    if direction_raw in ('above', 'up'):
        dir_label = t(eff_lang, 'dir_above')
    elif direction_raw in ('below', 'down'):
        dir_label = t(eff_lang, 'dir_below')
    else:
        dir_label = t(eff_lang, 'dir_both')

    # Price Formatter
    counter = (getattr(alert, 'counter_currency', '') or '').strip().upper()
    is_tmn = counter in ('TMN', 'IRT', 'RLS') or display_symbol.endswith(('TMN', 'IRT', 'RLS')) or raw_exchange.lower() in ('tse', 'iran_market')
    tmn_lbl = t(eff_lang, 'toman')
    def _fmt(val: Optional[float]) -> str:
        return format_display_price(val, currency_prefix="$", is_tmn=is_tmn, tmn_label=tmn_lbl)

    curr_fmt = _fmt(current_price)

    # Reference Price for Movement Calculation
    if cond_type_raw == 'absolutePriceChange' and previous_price and previous_price > 0:
        ref_price = previous_price
    else:
        ref_price = triggered_target or previous_price or getattr(alert, 'base_price', None) or getattr(alert, 'target_price', None)
    pct_str = ""
    arrow_icon = "🟢 ▲"

    if ref_price and ref_price > 0:
        diff = current_price - ref_price
        is_upward = diff >= 0
        move_pct = (diff / ref_price) * 100.0
        sign = "+" if is_upward else ""
        if abs(move_pct) >= 0.01:
            pct_str = f"{sign}{move_pct:.2f}%"
        elif abs(move_pct) > 0:
            pct_str = f"{sign}{format_exact_decimal(abs(move_pct))}%"
        else:
            pct_str = f"{sign}0.00%"
        arrow_icon = "🟢 ▲" if is_upward else "🔴 ▼"
    else:
        arrow_icon = "🟢" if direction_raw in ('above', 'up') else "🔴"

    # 3. Price Movement Box
    price_lines = []
    if ref_price and ref_price > 0 and abs(current_price - ref_price) > 1e-6:
        ref_fmt = _fmt(ref_price)
        price_lines.append(f"🎯 <b>{t(eff_lang, 'target_ref')}:</b> <code>{ref_fmt}</code>")
        price_lines.append(f"⚡ <b>{t(eff_lang, 'triggered_at')}:</b> <b><code>{curr_fmt}</code></b>")
        if pct_str:
            price_lines.append(f"📈 <b>{t(eff_lang, 'price_movement')}:</b> <code>{pct_str}</code> {arrow_icon}")
    else:
        price_lines.append(f"⚡ <b>{t(eff_lang, 'triggered_at')}:</b> <b><code>{curr_fmt}</code></b> {arrow_icon}")

    # 4. Detail description
    if cond_type_raw == 'percentChange' and pct_str:
        detail_msg = t(eff_lang, 'detail_pct', symbol=display_symbol, pct=pct_str, curr=curr_fmt)
    elif ref_price and ref_price > 0:
        detail_msg = t(eff_lang, 'detail_cross', symbol=display_symbol, curr=curr_fmt, ref=_fmt(ref_price))
    else:
        detail_msg = t(eff_lang, 'detail_generic', symbol=display_symbol, curr=curr_fmt)

    # 5. Note block
    note_val = custom_note or getattr(alert, 'note', None) or getattr(alert, 'upper_note', None) or getattr(alert, 'lower_note', None)
    note_line = ""
    if note_val and str(note_val).strip():
        clean_n = str(note_val).strip()
        if clean_n.startswith('📝'):
            clean_n = clean_n[1:].strip()
        if clean_n:
            note_line = f"\n📝 <b>{t(eff_lang, 'strategy_note')}:</b>\n<i>{html.escape(clean_n)}</i>"

    # 6. Mode & Features
    mode_raw = getattr(alert, 'trigger_mode', 'oneShot')
    mode_str = t(eff_lang, 'one_shot') if mode_raw == "oneShot" else t(eff_lang, 'recurring')

    features = []
    if getattr(alert, 'sound_enabled', True):
        features.append(f"🔊 {t(eff_lang, 'sound')}")
    if getattr(alert, 'vibration_enabled', True):
        features.append(f"📳 {t(eff_lang, 'vibrate')}")
    if getattr(alert, 'tts_enabled', False):
        features.append(f"🗣️ {t(eff_lang, 'voice')}")
    feat_str = " | ".join(features)
    if feat_str:
        feat_str = f"({feat_str})"

    # 7. Timestamp
    now_str = datetime.now(timezone.utc).strftime('%Y-%m-%d %H:%M:%S UTC')

    details_content = "\n".join([
        f"🏷️ <b>{t(eff_lang, 'asset')}:</b> <code>{html.escape(display_symbol)}</code>",
        f"🏛️ <b>{t(eff_lang, 'exchange')}:</b> <code>{html.escape(exchange_badge)}</code>",
        f"🎯 <b>{t(eff_lang, 'condition')}:</b> <code>{html.escape(cond_type_label)}</code>",
        f"🧭 <b>{t(eff_lang, 'direction')}:</b> {html.escape(dir_label)}",
        "",
        f"📊 <b>{t(eff_lang, 'price_movement')}:</b>",
        *price_lines,
        "",
        f"📢 <b>{t(eff_lang, 'summary')}:</b>",
        f"<i>{html.escape(detail_msg)}</i>" + note_line,
    ])

    footer_content = "\n".join([
        f"🕒 <b>{t(eff_lang, 'time')}:</b> <code>{now_str}</code>",
        f"⚡ <b>{t(eff_lang, 'status')}:</b> ✅ {t(eff_lang, 'triggered_status')} | {html.escape(mode_str)} {feat_str}".strip(),
        f"🚀 <b>{t(eff_lang, 'engine')}:</b> <i>{t(eff_lang, 'engine_radar')}</i>"
    ])

    # Formatted with native Telegram quotes instead of line dividers
    return (
        f"🔔 <b>{t(eff_lang, 'alert_triggered_header')}</b>\n\n"
        f"<blockquote>{details_content}</blockquote>\n\n"
        f"<blockquote>{footer_content}</blockquote>"
    )

def format_telegram_macro_history_card(
    symbol: str,
    price: float,
    source: str,
    trigger_reason: str,
    release_date: Optional[str] = None,
    note: Optional[str] = None,
    lang: Optional[str] = None,
) -> str:
    """Formats macro economic alerts matching the History card layout across all 10 supported languages."""
    from datetime import datetime, timezone
    from app.i18n import normalize_lang, t

    eff_lang = normalize_lang(lang, default="en") if lang else "en"
    now_str = datetime.now(timezone.utc).strftime('%Y-%m-%d %H:%M:%S UTC')
    note_line = ""
    if note and str(note).strip():
        n = str(note).strip()
        if n.startswith('📝'):
            n = n[1:].strip()
        if n:
            note_line = f"\n📝 <b>{t(eff_lang, 'strategy_note')}:</b>\n<i>{html.escape(n)}</i>"

    macro_body = "\n".join([
        f"📊 <b>{t(eff_lang, 'indicator')}:</b> <code>{html.escape(symbol)}</code>",
        f"🏛️ <b>{t(eff_lang, 'data_source')}:</b> <code>{html.escape(source.upper())}</code>",
        f"🎯 <b>{t(eff_lang, 'category')}:</b> <code>{t(eff_lang, 'macro_category_name')}</code>",
        "",
        f"⚡ <b>{t(eff_lang, 'reported_value')}:</b> <b><code>{price:g}</code></b>",
        f"📢 <b>{t(eff_lang, 'event')}:</b> <i>{html.escape(trigger_reason)}</i>" + note_line,
    ])

    macro_footer = "\n".join([
        f"🕒 <b>{t(eff_lang, 'release_time')}:</b> <code>{html.escape(release_date or now_str)}</code>",
        f"⚡ <b>{t(eff_lang, 'status')}:</b> ✅ {t(eff_lang, 'data_published')}",
        f"🚀 <b>{t(eff_lang, 'engine')}:</b> <i>{t(eff_lang, 'engine_radar')}</i>"
    ])

    header = "MACRO ALERT | HISTORY CARD" if eff_lang == "en" else t(eff_lang, "macro_card_header")
    return (
        f"🔔 <b>{header}</b>\n\n"
        f"<blockquote>{macro_body}</blockquote>\n\n"
        f"<blockquote>{macro_footer}</blockquote>"
    )

async def init_telegram_bot(client: httpx.AsyncClient):
    global TELEGRAM_BOT_METADATA
    if not TELEGRAM_BOT_TOKEN:
        return
    try:
        res = await client.get(f"https://api.telegram.org/bot{TELEGRAM_BOT_TOKEN}/getMe", timeout=6.0)
        if res.status_code == 200:
            data = res.json().get("result", {})
            TELEGRAM_BOT_METADATA["username"] = data.get("username", "aisocialfeedbot")
            TELEGRAM_BOT_METADATA["first_name"] = data.get("first_name", "AiSFeed")
            TELEGRAM_BOT_METADATA["id"] = data.get("id", 8597547058)
            TELEGRAM_BOT_METADATA["is_connected"] = True
            print(f"🤖 [Telegram Bot] Connected to @{TELEGRAM_BOT_METADATA['username']} ({TELEGRAM_BOT_METADATA['first_name']})")

            # Register Bot Command Menu (START, Get Telegram ID & Download)
            try:
                await client.post(
                    f"https://api.telegram.org/bot{TELEGRAM_BOT_TOKEN}/setMyCommands",
                    json={
                        "commands": [
                            {"command": "start", "description": "Start & Main Menu"},
                            {"command": "id", "description": "Get Telegram Chat ID"},
                            {"command": "download", "description": "Download ANI PriceAlert App"}
                        ]
                    },
                    timeout=6.0
                )
            except Exception as cmd_err:
                print(f"⚠️ [Telegram Bot setMyCommands Note] {_scrub(cmd_err)}")
    except Exception as e:
        print(f"⚠️ [Telegram Bot Init Note] {_scrub(e)}")

async def handle_telegram_bot_update(update: Dict[str, Any], client: Optional[Any] = None) -> bool:
    """Processes a single Telegram Bot update.

    Preserves existing `/start` and `/id` flows while adding private-chat
    `/start login_<nonce>` confirmation for AC3b.
    """
    http = client or state.http_client
    bot_token = TELEGRAM_BOT_TOKEN or getattr(config, "TELEGRAM_BOT_TOKEN", "")
    if http is None or not bot_token or not isinstance(update, dict):
        return False

    msg = update.get("message") or {}
    callback_query = update.get("callback_query") or {}

    if callback_query:
        cb_id = callback_query.get("id")
        if cb_id:
            try:
                await http.post(
                    f"https://api.telegram.org/bot{bot_token}/answerCallbackQuery",
                    json={"callback_query_id": cb_id},
                    timeout=3.0
                )
            except Exception:
                pass
        cb_msg = callback_query.get("message") or {}
        chat = cb_msg.get("chat") or {}
        chat_id = chat.get("id") or callback_query.get("from", {}).get("id")
        text = callback_query.get("data") or ""
        user_name = html.escape(str(callback_query.get("from", {}).get("first_name") or "User"))
        chat_type = str(chat.get("type") or "").strip().lower()
        from_user = {}
    else:
        chat = msg.get("chat") or {}
        chat_id = chat.get("id")
        chat_type = str(chat.get("type") or "").strip().lower()
        from_user = msg.get("from") or {}
        text = (msg.get("text") or "").strip()
        user_name = html.escape(str(chat.get("first_name") or chat.get("username") or "User"))

    if not chat_id:
        return False

    reply_url = f"https://api.telegram.org/bot{bot_token}/sendMessage"
    text_clean = text.strip()

    # AC3b: Deep-link login confirmation (`/start login_<nonce>`) in private chat only
    login_match = None if callback_query else _LOGIN_START_RE.match(text_clean)
    if login_match:
        if chat_type != "private":
            return False
        tg_user_id = from_user.get("id")
        if not tg_user_id:
            return False
        nonce = login_match.group(1)
        tg_username = from_user.get("username")
        confirmed = await confirm_nonce(nonce, tg_user_id, tg_username)
        if confirmed:
            login_reply = (
                "ورود تأیید شد؛ به اپ برگردید.\n"
                "Login confirmed. Please return to the app."
            )
        else:
            login_reply = (
                "لینک ورود منقضی شده است؛ از اپ دوباره بزنید.\n"
                "Login link expired or invalid. Please try again from the app."
            )
        await http.post(reply_url, json={
            "chat_id": chat_id,
            "text": login_reply,
            "disable_web_page_preview": True,
        }, timeout=5.0)
        return True

    text_lower = text_clean.lower()

    is_id_request = (
        "get telegram id" in text_lower or
        text_lower in ("/id", "id", "chat_id", "myid", "my_id", "get_id", "cmd_id")
    )
    is_download_request = (
        "download app" in text_lower or
        text_lower in ("/download", "download", "get app", "cmd_download")
    )

    reply_markup: dict = TELEGRAM_BOT_KEYBOARD
    if is_download_request:
        reply_text, inline_markup = build_download_reply()
        if inline_markup is not None:
            reply_markup = inline_markup
    elif is_id_request:
        reply_text = (
            f"<blockquote>"
            f"🆔 <b>Your Telegram Chat ID:</b>\n"
            f"<code>{chat_id}</code>"
            f"</blockquote>\n\n"
            f"<blockquote>"
            f"📋 <i>Tap the number above to copy it instantly, then paste it in <b>ANI PriceAlert App ➔ Settings ➔ Telegram Chat ID</b> to link your alerts.</i>"
            f"</blockquote>"
        )
    else:
        reply_text = (
            f"👋 Hello <b>{user_name}</b>!\n\n"
            f"<blockquote>"
            f"⚡ <b>ANI PriceAlert Real-Time Market Radar</b>\n"
            f"Live high-frequency price & volatility alerts for Crypto, Stocks, Gold & Forex."
            f"</blockquote>\n\n"
            f"<blockquote>"
            f"🆔 <b>Your Telegram Chat ID:</b> <code>{chat_id}</code>\n"
            f"Tap the number above to copy and paste it into the <b>ANI PriceAlert</b> app settings to receive real-time alert cards directly here."
            f"</blockquote>\n\n"
            f"<blockquote>"
            f"👇 Use the menu buttons below to interact with the bot anytime."
            f"</blockquote>"
        )

    await http.post(reply_url, json={
        "chat_id": chat_id,
        "text": reply_text,
        "parse_mode": "HTML",
        "disable_web_page_preview": True,
        "reply_markup": reply_markup
    }, timeout=5.0)
    return True


async def telegram_bot_polling_loop():
    """Background listener for user interactions with persistent menu and quote layout."""
    if not TELEGRAM_BOT_TOKEN:
        return
    offset = 0
    print("📡 [Telegram Bot] Polling listener active with persistent menu [START, Get Telegram ID, Download App].")
    while True:
        try:
            if state.http_client is None:
                await asyncio.sleep(2)
                continue

            url = f"https://api.telegram.org/bot{TELEGRAM_BOT_TOKEN}/getUpdates"
            params = {"offset": offset, "timeout": 20, "allowed_updates": ["message", "callback_query"]}
            res = await state.http_client.get(url, params=params, timeout=25.0)
            if res.status_code == 200:
                data = res.json()
                for update in data.get("result", []):
                    offset = update.get("update_id", offset) + 1
                    await handle_telegram_bot_update(update, client=state.http_client)
            else:
                print(f"⚠️ [Telegram Polling] HTTP {res.status_code}: {res.text[:120]}")
                await asyncio.sleep(15 if res.status_code in (401, 409, 429) else 5)
        except asyncio.CancelledError:
            break
        except Exception as e:
            print(f"⚠️ [Telegram Polling Error] {_scrub(e)}")
            await asyncio.sleep(4)


def format_coin_delisted_telegram_msg(
    alert: Any,
    exchange_name: Optional[str] = None,
    reason: Optional[str] = None
) -> str:
    """
    Phase 9 template: notifies the user that an alert's coin has disappeared
    or was delisted from the selected exchange catalog.
    Preserves 100% backward compatibility - existing templates are untouched.
    """
    ex_id = str(getattr(alert, 'exchange', '') or '')
    ex_label = exchange_name or get_exchange_display_name(ex_id)
    sym = str(getattr(alert, 'symbol', '') or 'N/A')
    desc = reason or getattr(alert, 'needs_attention_reason', None) or f"Symbol {sym} is no longer listed on {ex_label} spot market."

    lines = [
        "⚠️ <b>Market Alert: Coin Unavailable</b>",
        f"🏛️ <b>Exchange:</b> {html.escape(ex_label)}",
        f"🪙 <b>Pair:</b> <code>{html.escape(sym)}</code>",
        f"ℹ️ <i>{html.escape(str(desc))}</i>",
        "📌 <i>Your alert remains saved on the server but is marked as needing attention.</i>"
    ]
    body = "\n".join(lines)
    return f"<blockquote>{body}</blockquote>"
