import re
import time
from datetime import datetime, time as dtime, timezone, timedelta
from typing import Dict, Any, Optional, Tuple
import zoneinfo

from app.state import PRICE_CACHE
from app.engine.categories import resolve_symbol_category


# Timezone singletons
NY_TZ = zoneinfo.ZoneInfo("America/New_York")
TEHRAN_TZ = zoneinfo.ZoneInfo("Asia/Tehran")


def get_ny_now(now_dt: Optional[datetime] = None) -> datetime:
    """Returns datetime in America/New_York (Eastern Time)."""
    if now_dt is not None:
        if now_dt.tzinfo is None:
            return now_dt.replace(tzinfo=timezone.utc).astimezone(NY_TZ)
        return now_dt.astimezone(NY_TZ)
    return datetime.now(NY_TZ)


def get_tehran_now(now_dt: Optional[datetime] = None) -> datetime:
    """Returns datetime in Asia/Tehran."""
    if now_dt is not None:
        if now_dt.tzinfo is None:
            return now_dt.replace(tzinfo=timezone.utc).astimezone(TEHRAN_TZ)
        return now_dt.astimezone(TEHRAN_TZ)
    return datetime.now(TEHRAN_TZ)


# ===================================================================
# 1. US EQUITIES & INDICES (Yahoo marketState + NYSE/NASDAQ Schedule)
# ===================================================================

def is_us_market_open(now_dt: Optional[datetime] = None, check_cache: bool = True) -> Tuple[bool, str]:
    """
    US Market Calendar (Phase 6):
    - Primary: Evaluates 'marketState' from Yahoo Finance in PRICE_CACHE.
      States: REGULAR (open), CLOSED (closed), PRE (pre-market), POST (after-hours).
    - Fallback: NYSE/NASDAQ standard hours:
      Monday - Friday, 09:30 to 16:00 ET.
      Weekends and outside 09:30-16:00 are CLOSED for regular polling.
    """
    # 1. Check live Yahoo marketState in PRICE_CACHE for benchmark tickers
    if check_cache and now_dt is None:
        for benchmark_key in [
            'global_stocks:^gspc', 'global_stocks:aapl', 'global_stocks:msft',
            'stocks:^gspc', 'stocks:aapl', 'yahoo:^gspc'
        ]:
            entry = PRICE_CACHE.get(benchmark_key)
            if entry and len(entry) > 2 and isinstance(entry[2], dict):
                meta = entry[2]
                state = (meta.get('state') or meta.get('marketState') or '').upper()
                if state:
                    if state == 'REGULAR':
                        return True, 'REGULAR'
                    elif state in ('CLOSED', 'POST', 'PRE'):
                        return False, state

    # 2. Schedule-based check in Eastern Time
    ny_time = get_ny_now(now_dt)
    weekday = ny_time.weekday()  # Monday=0, Friday=4, Saturday=5, Sunday=6
    t = ny_time.time()

    # Weekend (Saturday, Sunday)
    if weekday in (5, 6):
        return False, 'CLOSED'

    # Weekday regular hours: 09:30 - 16:00 ET
    reg_start = dtime(9, 30)
    reg_end = dtime(16, 0)
    pre_start = dtime(4, 0)
    post_end = dtime(20, 0)

    if reg_start <= t < reg_end:
        return True, 'REGULAR'
    elif pre_start <= t < reg_start:
        return False, 'PRE'
    elif reg_end <= t < post_end:
        return False, 'POST'
    else:
        return False, 'CLOSED'


# ===================================================================
# 2. FOREX (24 hours continuously from Sunday night to Friday night)
# ===================================================================

def is_forex_market_open(now_dt: Optional[datetime] = None) -> Tuple[bool, str]:
    """
    Forex Calendar:
    - 24 hours continuously from Sunday 17:00 ET to Friday 17:00 ET.
    - Weekend closed: Friday 17:00 ET to Sunday 17:00 ET.
    - State is REGULAR when open, CLOSED when closed.
    - Uses America/New_York so EDT/EST transitions are handled correctly.
    """
    ny_time = get_ny_now(now_dt)
    weekday = ny_time.weekday()  # Monday=0 ... Sunday=6
    t = ny_time.time()
    border_17 = dtime(17, 0)

    if weekday == 5:  # Saturday
        return False, 'CLOSED'
    if weekday == 6:  # Sunday
        return (True, 'REGULAR') if t >= border_17 else (False, 'CLOSED')
    if weekday == 4:  # Friday
        return (True, 'REGULAR') if t < border_17 else (False, 'CLOSED')
    return True, 'REGULAR'  # Monday..Thursday


def get_canonical_market_state(
    category: str,
    raw_market_state: Optional[str] = None,
    now_dt: Optional[datetime] = None
) -> str:
    """
    Returns canonical market state for stocks, etfs, indices, and forex.
    Strictly one of: 'REGULAR', 'PRE', 'POST', 'CLOSED'.
    - If raw_market_state from Yahoo is recognized, maps directly.
    - Otherwise calculates schedule from calendar:
      * US Equities/ETFs/Indices: 09:30-16:00 ET (PRE 04:00-09:30, POST 16:00-20:00).
      * Forex: Sunday 17:00 ET - Friday 17:00 ET (REGULAR when open, CLOSED when closed).
    """
    if raw_market_state:
        st = str(raw_market_state).strip().upper()
        if st in ('REGULAR', 'PRE', 'POST', 'CLOSED'):
            return st
        if st in ('PREPRE', 'PRE_MARKET'):
            return 'PRE'
        if st in ('POSTPOST', 'AFTER_HOURS', 'POST_MARKET'):
            return 'POST'
        if st in ('CLOSE', 'CLOSED'):
            return 'CLOSED'

    cat = (category or '').strip().lower()
    if cat == 'forex':
        _, state = is_forex_market_open(now_dt)
        return state
    else:
        _, state = is_us_market_open(now_dt, check_cache=False)
        return state


# ===================================================================
# 3. COMMODITIES (24/5 with 1-hour Daily Break)
# ===================================================================

def is_commodity_market_open(now_dt: Optional[datetime] = None) -> Tuple[bool, str]:
    """
    Commodities Calendar (Phase 6):
    - 24/5 trading: Opens Sunday 18:00 ET, Closes Friday 17:00 ET.
    - Daily Maintenance Break: Monday through Thursday from 17:00 to 18:00 ET.
    - During daily break and weekends: CLOSED.
    """
    ny_time = get_ny_now(now_dt)
    weekday = ny_time.weekday()
    t = ny_time.time()
    t_17 = dtime(17, 0)
    t_18 = dtime(18, 0)

    if weekday == 6:  # Sunday
        if t >= t_18:
            return True, 'OPEN'
        return False, 'CLOSED'
    elif weekday == 5:  # Saturday
        return False, 'CLOSED'
    elif weekday == 4:  # Friday
        if t < t_17:
            return True, 'OPEN'
        return False, 'CLOSED'
    else:  # Monday (0), Tuesday (1), Wednesday (2), Thursday (3)
        # Daily break between 17:00 and 18:00 ET
        if t_17 <= t < t_18:
            return False, 'DAILY_BREAK'
        return True, 'OPEN'


# ===================================================================
# 4. TEHRAN STOCK EXCHANGE (TSE - Saturday to Wednesday 09:00 - 12:30)
# ===================================================================

def is_tse_market_open(now_dt: Optional[datetime] = None) -> Tuple[bool, str]:
    """
    Tehran Stock Exchange (TSE) Calendar:
    - Saturday to Wednesday, 09:00 to 12:30 Tehran time.
    - Thursday and Friday closed.
    """
    teh_time = get_tehran_now(now_dt)
    weekday = teh_time.weekday()  # Monday=0, Tuesday=1, Wednesday=2, Thursday=3, Friday=4, Saturday=5, Sunday=6
    t = teh_time.time()

    # Saturday (5), Sunday (6), Monday (0), Tuesday (1), Wednesday (2)
    if weekday in (5, 6, 0, 1, 2):
        if dtime(9, 0) <= t < dtime(12, 30):
            return True, 'OPEN'
    return False, 'CLOSED'


# ===================================================================
# 4b. IRANIAN BOURSE via TSETMC gateway (IB-7). Separate from is_tse_market_open.
# ===================================================================

IRAN_BOURSE_OPEN_TIME = dtime(8, 30)
IRAN_BOURSE_CLOSE_TIME = dtime(19, 0)
IRAN_BOURSE_SEQ_QUIET_SECONDS = 180.0


def is_iran_bourse_open(
    now_dt: Optional[datetime] = None,
    feed_fresh: Optional[bool] = None,
    seq_age_seconds: Optional[float] = None,
) -> Tuple[bool, str]:
    """
    Iranian Bourse session (initial rule, tune after rollout data):
    Tehran Saturday-Wednesday 08:30-19:00, the gateway feed is fresh, and the
    gateway seq changed within the last 180 s.
    feed_fresh / seq_age_seconds = None means "unknown": only the schedule is checked
    (used as the cheap polling gate, which must not depend on the feed it drives).
    Returns (open, state) with state in OPEN / CLOSED / STALE.
    """
    teh = get_tehran_now(now_dt)
    if teh.weekday() not in (5, 6, 0, 1, 2) or not (IRAN_BOURSE_OPEN_TIME <= teh.time() < IRAN_BOURSE_CLOSE_TIME):
        return False, 'CLOSED'
    if feed_fresh is False:
        return False, 'STALE'
    if seq_age_seconds is not None and seq_age_seconds > IRAN_BOURSE_SEQ_QUIET_SECONDS:
        return False, 'CLOSED'
    return True, 'OPEN'


# ===================================================================
# 5. CRYPTO (24/7 Always Open)
# ===================================================================

def is_crypto_market_open() -> Tuple[bool, str]:
    return True, 'OPEN'


# ===================================================================
# 6. UNIFIED DISPATCHER & STATUS REPORTING
# ===================================================================

def is_market_open(exchange: str, symbol: str, now_dt: Optional[datetime] = None) -> bool:
    """
    Unified Market Open/Closed Decider:
    Determines whether polling should proceed for an alert pair.
    When False: polling MUST be paused to avoid wasted requests on closed markets.
    """
    cat = resolve_symbol_category(exchange, symbol)

    if cat == 'crypto':
        return True

    if cat == 'forex':
        return is_forex_market_open(now_dt)[0]

    if cat == 'commodity':
        return is_commodity_market_open(now_dt)[0]

    if cat in ('stock', 'index'):
        return is_us_market_open(now_dt)[0]

    if cat == 'iran_market':
        s_upper = (symbol or '').upper().strip()
        from app.markets.common import normalize_symbol
        from app.markets.iran import BONBAST_MAP, IRAN_CRYPTO_SYMBOL_MAP
        sym_clean = normalize_symbol(symbol)
        # Crypto, Digital Gold, and Bonbast Free Market Gold/Coins/FX are 24/7
        if (
            sym_clean in BONBAST_MAP
            or sym_clean in IRAN_CRYPTO_SYMBOL_MAP
            or s_upper in BONBAST_MAP
            or s_upper in IRAN_CRYPTO_SYMBOL_MAP
            or any(c in s_upper for c in ['USDT', 'PAXG', 'XAUT', 'GOLD', 'GERAM', 'MESGHAL', 'COIN', 'TMN'])
        ):
            return True
        return is_tse_market_open(now_dt)[0]

    if cat == 'iran_bourse':
        # Cheap polling gate: schedule only (feed checks would deadlock the poller they gate)
        return is_iran_bourse_open(now_dt)[0]

    if cat in ('macro', 'bond'):
        # Macro indicators / bonds follow US market calendar
        return is_us_market_open(now_dt)[0]

    return True


def _read_iran_bourse_feed_health() -> Tuple[bool, Optional[bool], Optional[float]]:
    """Reads IRAN_BOURSE_ENABLED and feed_health() when enabled; any exception -> (enabled, None, None)."""
    enabled = False
    fresh = seq_age = None
    try:
        import app.config as _cfg
        enabled = bool(getattr(_cfg, "IRAN_BOURSE_ENABLED", False))
        if enabled:
            from app.markets.iran_bourse.session import feed_health
            fresh, seq_age = feed_health()
    except Exception:
        fresh = seq_age = None
    return enabled, fresh, seq_age


_IRAN_BOURSE_NEXT_OPEN_CACHE_MAX_AGE_SEC = 900.0
_FA_WEEKDAYS: Dict[int, str] = {
    0: "دوشنبه",
    1: "سه‌شنبه",
    2: "چهارشنبه",
    3: "پنج‌شنبه",
    4: "جمعه",
    5: "شنبه",
    6: "یکشنبه",
}
_FA_DIGITS = str.maketrans("0123456789", "۰۱۲۳۴۵۶۷۸۹")


def _read_cached_tse_next_open(now_dt: Optional[datetime] = None) -> Optional[datetime]:
    """Reads cached bridge `tse.next_open` from IRAN_MARKET_CACHE['__markets_status__'] without network I/O.

    Returns an Asia/Tehran datetime only when the cache entry is at most 900 seconds old,
    `tse.next_open` parses cleanly as an ISO datetime, and it is strictly in the future
    relative to `now_dt` (or current Tehran time). Otherwise returns None (never raises).
    """
    try:
        from app.state import IRAN_MARKET_CACHE
        entry = IRAN_MARKET_CACHE.get("__markets_status__")
        if not isinstance(entry, (tuple, list)) or len(entry) < 3:
            return None
        saved_ts = entry[1]
        if isinstance(saved_ts, bool) or not isinstance(saved_ts, (int, float)):
            return None
        cache_age = time.time() - float(saved_ts)
        if not (-60.0 <= cache_age <= _IRAN_BOURSE_NEXT_OPEN_CACHE_MAX_AGE_SEC):
            return None
        markets_dict = entry[2]
        if not isinstance(markets_dict, dict):
            return None
        tse_info = markets_dict.get("tse")
        if not isinstance(tse_info, dict):
            return None
        raw_next_open = tse_info.get("next_open")
        if not isinstance(raw_next_open, str):
            return None
        iso_str = raw_next_open.strip()
        if not iso_str or ("T" not in iso_str and " " not in iso_str):
            return None
        if iso_str.endswith(("Z", "z")):
            iso_str = iso_str[:-1] + "+00:00"
        parsed = datetime.fromisoformat(iso_str)
        if parsed.tzinfo is None:
            parsed_teh = parsed.replace(tzinfo=TEHRAN_TZ)
        else:
            parsed_teh = parsed.astimezone(TEHRAN_TZ)
        ref_teh = get_tehran_now(now_dt)
        if parsed_teh <= ref_teh:
            return None
        return parsed_teh
    except Exception:
        return None


def _format_iran_bourse_next_open_fa(next_open_teh: datetime) -> str:
    """Formats a Tehran datetime as 'جلسه بعدی: <روز هفته فارسی> ساعت <HH:MM فارسی>'."""
    weekday_fa = _FA_WEEKDAYS[next_open_teh.weekday()]
    hhmm_fa = next_open_teh.strftime("%H:%M").translate(_FA_DIGITS)
    return f"جلسه بعدی: {weekday_fa} ساعت {hhmm_fa}"


def _iran_bourse_status(now_dt: Optional[datetime] = None) -> Dict[str, Any]:
    """Status entry for the Bourse (IB-7). Feed info is read only when the feature is enabled."""
    enabled, fresh, seq_age = _read_iran_bourse_feed_health()
    is_open, state = is_iran_bourse_open(now_dt, fresh, seq_age)
    return {
        "name": "بورس ایران (TSETMC)",
        "status": "open" if is_open else "closed",
        "status_fa": "باز" if is_open else "بسته",
        "state": state,
        "state_fa": "باز" if is_open else ("قدیمی" if state == 'STALE' else "بسته"),
        "is_open": is_open,
        "enabled": enabled,
        "schedule": "Saturday-Wednesday 08:30-19:00 IRST",
        "schedule_fa": "شنبه تا چهارشنبه ۰۸:۳۰ تا ۱۹:۰۰",
        "source": "TSETMC gateway",
    }


def get_all_markets_status(now_dt: Optional[datetime] = None) -> Dict[str, Any]:
    """
    Constructs real-time market calendar status object for /api/markets/status.
    Matches Requirement 3:
    Market closed -> 'closed' / 'بسته'.
    """
    us_open, us_state = is_us_market_open(now_dt)
    fx_open, fx_state = is_forex_market_open(now_dt)
    com_open, com_state = is_commodity_market_open(now_dt)
    tse_open, tse_state = is_tse_market_open(now_dt)

    return {
        "us_stocks": {
            "name": "سهام و شاخص‌های آمریکا (NYSE/NASDAQ)",
            "status": "open" if us_open else "closed",
            "status_fa": "باز" if us_open else "بسته",
            "state": us_state,
            "state_fa": "باز" if us_open else "بسته",
            "is_open": us_open,
            "schedule": "Monday-Friday 09:30-16:00 ET",
            "schedule_fa": "دوشنبه تا جمعه ۰۹:۳۰ تا ۱۶:۰۰ به وقت نیویورک",
            "source": "Yahoo marketState / NYSE Calendar"
        },
        "forex": {
            "name": "بازار جهانی ارز (Forex)",
            "status": "open" if fx_open else "closed",
            "status_fa": "باز" if fx_open else "بسته",
            "state": fx_state,
            "state_fa": "باز" if fx_open else "بسته",
            "is_open": fx_open,
            "schedule": "24/5 Sunday 17:00 ET - Friday 17:00 ET",
            "schedule_fa": "۲۴ ساعته از یکشنبه شب تا جمعه شب",
            "source": "Interbank FX Market Hours"
        },
        "commodities": {
            "name": "کامودیتی، فلزات و انرژی (Commodities)",
            "status": "open" if com_open else "closed",
            "status_fa": "باز" if com_open else "بسته",
            "state": com_state,
            "state_fa": "باز" if com_open else "بسته",
            "is_open": com_open,
            "schedule": "24/5 Sunday 18:00 ET - Friday 17:00 ET (Daily break 17:00-18:00 ET)",
            "schedule_fa": "۲۴/۵ با وقفه روزانه ۱۷:۰۰ تا ۱۸:۰۰ به وقت نیویورک",
            "source": "CME / COMEX Market Schedule"
        },
        "crypto": {
            "name": "بازار رمزارزها (Cryptocurrency)",
            "status": "open",
            "status_fa": "باز",
            "state": "OPEN",
            "state_fa": "باز",
            "is_open": True,
            "schedule": "24/7/365",
            "schedule_fa": "۲۴ ساعته ۷ روز هفته",
            "description": "بازار ۲۴ ساعته",
            "source": "Global Crypto Spot & Perpetuals"
        },
        "tse": {
            "name": "بورس اوراق بهادار تهران (TSE)",
            "status": "open" if tse_open else "closed",
            "status_fa": "باز" if tse_open else "بسته",
            "state": tse_state,
            "state_fa": "باز" if tse_open else "بسته",
            "is_open": tse_open,
            "schedule": "Saturday-Wednesday 09:00-12:30 IRST",
            "schedule_fa": "شنبه تا چهارشنبه ۰۹:۰۰ تا ۱۲:۳۰",
            "source": "Tehran Stock Exchange Official Schedule"
        },
        "iran_bourse": _iran_bourse_status(now_dt),
    }


def _format_tehran_next_open_fa(next_open_dt: datetime, tz_suffix: str = "") -> str:
    """Formats a datetime in Asia/Tehran as 'جلسه بعدی: <روز هفته فارسی> ساعت <HH:MM فارسی> به وقت ایران[ (suffix)]'."""
    teh_dt = next_open_dt.astimezone(TEHRAN_TZ)
    weekday_fa = _FA_WEEKDAYS[teh_dt.weekday()]
    hhmm_fa = teh_dt.strftime("%H:%M").translate(_FA_DIGITS)
    base = f"جلسه بعدی: {weekday_fa} ساعت {hhmm_fa} به وقت ایران"
    return f"{base} ({tz_suffix})" if tz_suffix else base


def _compute_next_us_open(now_dt: Optional[datetime] = None) -> datetime:
    """Returns the next NYSE/NASDAQ regular session open (Mon-Fri 09:30 America/New_York)."""
    ny_now = get_ny_now(now_dt)
    candidate_date = ny_now.date()
    if ny_now.weekday() == 5:  # Saturday -> Monday
        candidate_date += timedelta(days=2)
    elif ny_now.weekday() == 6:  # Sunday -> Monday
        candidate_date += timedelta(days=1)
    elif ny_now.time() >= dtime(9, 30):
        candidate_date += timedelta(days=3 if ny_now.weekday() == 4 else 1)
    return datetime(
        candidate_date.year, candidate_date.month, candidate_date.day,
        9, 30, tzinfo=NY_TZ
    )


def _compute_next_forex_open(now_dt: Optional[datetime] = None) -> datetime:
    """Returns the next Forex weekly session open (Sunday 17:00 America/New_York)."""
    ny_now = get_ny_now(now_dt)
    days_to_sunday = (6 - ny_now.weekday()) % 7
    candidate_date = ny_now.date() + timedelta(days=days_to_sunday)
    candidate = datetime(
        candidate_date.year, candidate_date.month, candidate_date.day,
        17, 0, tzinfo=NY_TZ
    )
    if candidate <= ny_now:
        candidate_date += timedelta(days=7)
        candidate = datetime(
            candidate_date.year, candidate_date.month, candidate_date.day,
            17, 0, tzinfo=NY_TZ
        )
    return candidate


def _compute_next_commodity_open(now_dt: Optional[datetime] = None) -> datetime:
    """Returns the next CME/COMEX open (today 18:00 ET during Mon-Thu daily break, else Sunday 18:00 ET)."""
    ny_now = get_ny_now(now_dt)
    wd = ny_now.weekday()
    if wd in (0, 1, 2, 3) and dtime(17, 0) <= ny_now.time() < dtime(18, 0):
        candidate_date = ny_now.date()
    else:
        days_to_sunday = (6 - wd) % 7
        candidate_date = ny_now.date() + timedelta(days=days_to_sunday)
    candidate = datetime(
        candidate_date.year, candidate_date.month, candidate_date.day,
        18, 0, tzinfo=NY_TZ
    )
    if candidate <= ny_now:
        candidate_date += timedelta(days=7)
        candidate = datetime(
            candidate_date.year, candidate_date.month, candidate_date.day,
            18, 0, tzinfo=NY_TZ
        )
    return candidate


def get_symbol_market_detail(exchange: str, symbol: str, now_dt: Optional[datetime] = None) -> Dict[str, Any]:
    """
    Returns rich symbol market information (Phase 8):
    - is_open, status, status_fa, state, state_fa
    - schedule, schedule_fa
    - next_open_fa: Persian time until or datetime of next opening session
    - source: data provider label (e.g. Yahoo Finance, FRED, Finnhub, Tabdeal, Kifpool, Bonbast, TSETMC, Binance)
    - delay: latency label (e.g. بلادرنگ, تأخیر ۱۵ دقیقه, روزانه, ماهانه)
    """
    cat = resolve_symbol_category(exchange, symbol)
    s_upper = (symbol or "").strip().upper()
    ex_lower = (exchange or "").strip().lower()

    if cat in ('crypto', 'iran_crypto'):
        source = "Tabdeal / Kifpool (رمزارز ایرانی)" if ex_lower in ('tabdeal', 'kifpool') else "Binance / Global Crypto"
        return {
            "symbol": s_upper,
            "category": cat,
            "category_fa": "رمزارز",
            "is_open": True,
            "status": "open",
            "status_fa": "باز",
            "state": "OPEN",
            "state_fa": "باز",
            "schedule": "24/7/365 Non-stop",
            "schedule_fa": "۲۴ ساعته و بدون تعطیلی (۷ روز هفته)",
            "next_open_fa": "بازار هم‌اکنون فعال و باز است",
            "source": source,
            "delay": "بلادرنگ (Real-Time)"
        }

    if cat == 'forex':
        fx_open, fx_state = is_forex_market_open(now_dt)
        next_fx_fa = (
            "معاملات فعال است"
            if fx_open
            else _format_tehran_next_open_fa(_compute_next_forex_open(now_dt), "17:00 ET")
        )
        return {
            "symbol": s_upper,
            "category": "forex",
            "category_fa": "فارکس و ارزهای جهانی",
            "is_open": fx_open,
            "status": "open" if fx_open else "closed",
            "status_fa": "باز" if fx_open else "بسته",
            "state": fx_state,
            "state_fa": "باز" if fx_open else "بسته",
            "schedule": "24/5 Sunday 17:00 ET - Friday 17:00 ET",
            "schedule_fa": "۲۴ ساعته از یکشنبه شب تا جمعه شب",
            "next_open_fa": next_fx_fa,
            "source": "Yahoo Finance / Twelve Data",
            "delay": "بلادرنگ (Real-Time)"
        }

    if cat == 'commodity':
        com_open, com_state = is_commodity_market_open(now_dt)
        next_com_fa = (
            "معاملات فعال است"
            if com_open
            else _format_tehran_next_open_fa(_compute_next_commodity_open(now_dt))
        )
        return {
            "symbol": s_upper,
            "category": "commodity",
            "category_fa": "کالاها و کامودیتی",
            "is_open": com_open,
            "status": "open" if com_open else "closed",
            "status_fa": "باز" if com_open else "بسته",
            "state": com_state,
            "state_fa": "باز" if com_open else "بسته",
            "schedule": "24/5 Sunday 18:00 ET - Friday 17:00 ET",
            "schedule_fa": "۲۴/۵ یکشنبه تا جمعه (با وقفه روزانه ۱۷:۰۰ تا ۱۸:۰۰ ET)",
            "next_open_fa": next_com_fa,
            "source": "CME / COMEX / Yahoo Finance",
            "delay": "تأخیر ۱۵ دقیقه (15m Delayed)"
        }

    if cat in ('stock', 'index'):
        us_open, us_state = is_us_market_open(now_dt)
        next_us_fa = (
            "جلسه معاملاتی فعال است"
            if us_open
            else _format_tehran_next_open_fa(_compute_next_us_open(now_dt))
        )
        return {
            "symbol": s_upper,
            "category": cat,
            "category_fa": "سهام بین‌المللی" if cat == "stock" else "شاخص بورس جهانی",
            "is_open": us_open,
            "status": "open" if us_open else "closed",
            "status_fa": "باز" if us_open else "بسته",
            "state": us_state,
            "state_fa": "باز" if us_open else "بسته",
            "schedule": "Monday-Friday 09:30-16:00 ET",
            "schedule_fa": "دوشنبه تا جمعه ۰۹:۳۰ تا ۱۶:۰۰ به وقت نیویورک (۱۸:۰۰ تا ۰۰:۳۰ به وقت ایران)",
            "next_open_fa": next_us_fa,
            "source": "Yahoo Finance / Finnhub",
            "delay": "تأخیر ۱۵ دقیقه (15m Delayed)"
        }

    if cat in ('macro', 'bond'):
        us_open, us_state = is_us_market_open(now_dt)
        return {
            "symbol": s_upper,
            "category": cat,
            "category_fa": "شاخص کلان اقتصادی" if cat == "macro" else "اوراق قرضه",
            "is_open": us_open,
            "status": "open" if us_open else "closed",
            "status_fa": "باز" if us_open else "بسته",
            "state": us_state,
            "state_fa": "باز" if us_open else "بسته",
            "schedule": "Federal Reserve & Treasury Reporting Calendar",
            "schedule_fa": "تقویم رسمی انتشار فدرال رزرو و خزانه‌داری آمریکا",
            "next_open_fa": "انتشار دوره‌ای ماهانه/هفتگی بر اساس تقویم FRED",
            "source": "Federal Reserve (FRED) / BLS",
            "delay": "ماهانه و دوره‌ای (Monthly/Periodic)"
        }

    if cat == 'iran_market':
        from app.markets.common import normalize_symbol
        from app.markets.iran import BONBAST_MAP, IRAN_CRYPTO_SYMBOL_MAP
        sym_clean = normalize_symbol(symbol)
        if sym_clean in IRAN_CRYPTO_SYMBOL_MAP or s_upper in IRAN_CRYPTO_SYMBOL_MAP or any(c in s_upper for c in ['USDT', 'PAXG', 'XAUT']):
            return {
                "symbol": s_upper,
                "category": "iran_market",
                "category_fa": "تتر و طلای دیجیتال ایران",
                "is_open": True,
                "status": "open",
                "status_fa": "باز",
                "state": "OPEN",
                "state_fa": "باز",
                "schedule": "24/7/365",
                "schedule_fa": "۲۴ ساعته ۷ روز هفته",
                "next_open_fa": "معاملات فعال است",
                "source": "Tabdeal / Kifpool",
                "delay": "بلادرنگ (Real-Time)"
            }
        if sym_clean in BONBAST_MAP or s_upper in BONBAST_MAP:
            return {
                "symbol": s_upper,
                "category": "iran_market",
                "category_fa": "طلا، سکه و ارز آزاد تهران",
                "is_open": True,
                "status": "open",
                "status_fa": "باز",
                "state": "OPEN",
                "state_fa": "باز",
                "schedule": "24/7 Free Market",
                "schedule_fa": "بازار آزاد تهران (بروزرسانی مستمر)",
                "next_open_fa": "بازار فعال است",
                "source": "Bonbast (bonbast.com)",
                "delay": "بلادرنگ (Real-Time)"
            }
        tse_open, tse_state = is_tse_market_open(now_dt)
        return {
            "symbol": s_upper,
            "category": "iran_market",
            "category_fa": "بورس اوراق بهادار تهران",
            "is_open": tse_open,
            "status": "open" if tse_open else "closed",
            "status_fa": "باز" if tse_open else "بسته",
            "state": tse_state,
            "state_fa": "باز" if tse_open else "بسته",
            "schedule": "Saturday-Wednesday 09:00-12:30 IRST",
            "schedule_fa": "شنبه تا چهارشنبه ۰۹:۰۰ تا ۱۲:۳۰",
            "next_open_fa": "جلسه معاملاتی فعال است" if tse_open else "جلسه بعدی: ساعت ۰۹:۰۰ روز کاری بعد",
            "source": "TSETMC",
            "delay": "بلادرنگ (Real-Time)"
        }

    if cat == 'iran_bourse':
        _, fresh, seq_age = _read_iran_bourse_feed_health()
        ib_open, ib_state = is_iran_bourse_open(now_dt, fresh, seq_age)
        ib_fa = "باز" if ib_open else ("قدیمی" if ib_state == 'STALE' else "بسته")
        if ib_open:
            ib_next_open_fa = "جلسه معاملاتی فعال است"
        else:
            cached_next_open = _read_cached_tse_next_open(now_dt)
            ib_next_open_fa = (
                _format_iran_bourse_next_open_fa(cached_next_open)
                if cached_next_open is not None
                else "جلسه بعدی: ساعت ۰۸:۳۰ روز کاری بعد"
            )
        return {
            "symbol": s_upper,
            "category": "iran_bourse",
            "category_fa": "بورس ایران (TSETMC)",
            "is_open": ib_open,
            "status": "open" if ib_open else "closed",
            "status_fa": ib_fa,
            "state": ib_state,
            "state_fa": ib_fa,
            "schedule": "Saturday-Wednesday 08:30-19:00 IRST",
            "schedule_fa": "شنبه تا چهارشنبه ۰۸:۳۰ تا ۱۹:۰۰",
            "next_open_fa": ib_next_open_fa,
            "source": "TSETMC gateway",
            "delay": "بلادرنگ (Real-Time)"
        }

    return {
        "symbol": s_upper,
        "category": cat,
        "category_fa": "عمومی",
        "is_open": True,
        "status": "open",
        "status_fa": "باز",
        "state": "OPEN",
        "state_fa": "باز",
        "schedule": "Global Calendar",
        "schedule_fa": "تقویم عمومی",
        "next_open_fa": "فعال",
        "source": "Global Data Provider",
        "delay": "بلادرنگ (Real-Time)"
    }


def get_symbol_next_open_utc(
    exchange: str,
    symbol: str,
    now_dt: Optional[datetime] = None,
) -> Optional[datetime]:
    """Returns the next market opening as an aware UTC datetime (Phase 39 / E1).

    Rules:
    - Returns None when the market is currently open, 24/7 (crypto, iran_crypto,
      Iranian free market), periodic/unknown (macro, bond, iran_market), or when
      the candidate timestamp is missing, stale, or not strictly after `now_dt`.
    - Tehran Bourse (`iran_bourse` / `tsetmc`): uses `_read_cached_tse_next_open(now_dt)`
      with the same 900-second freshness rule as `next_open_fa`; never guesses when
      the bridge cache is missing or stale.
    - Global markets (`stock`, `index`, `forex`, `commodity`): uses the DST-aware
      `America/New_York` schedule helpers converted to UTC (`timezone.utc`).
    """
    if now_dt is not None:
        ref_utc = (
            now_dt.replace(tzinfo=timezone.utc)
            if now_dt.tzinfo is None
            else now_dt.astimezone(timezone.utc)
        )
    else:
        ref_utc = datetime.now(timezone.utc)

    cat = resolve_symbol_category(exchange, symbol)

    if cat in ("crypto", "iran_crypto", "iran_market", "macro", "bond"):
        return None

    candidate: Optional[datetime] = None

    if cat == "iran_bourse":
        _, fresh, seq_age = _read_iran_bourse_feed_health()
        ib_open, _ = is_iran_bourse_open(now_dt, fresh, seq_age)
        if ib_open:
            return None
        cached_next_open = _read_cached_tse_next_open(now_dt)
        if cached_next_open is None:
            return None
        candidate = cached_next_open.astimezone(timezone.utc)
    elif cat == "forex":
        fx_open, _ = is_forex_market_open(now_dt)
        if fx_open:
            return None
        candidate = _compute_next_forex_open(now_dt).astimezone(timezone.utc)
    elif cat == "commodity":
        com_open, _ = is_commodity_market_open(now_dt)
        if com_open:
            return None
        candidate = _compute_next_commodity_open(now_dt).astimezone(timezone.utc)
    elif cat in ("stock", "index"):
        us_open, _ = is_us_market_open(now_dt)
        if us_open:
            return None
        candidate = _compute_next_us_open(now_dt).astimezone(timezone.utc)
    else:
        return None

    if candidate is None or candidate <= ref_utc:
        return None
    return candidate


# ===================================================================
# 6. MARKET EVENTS CALENDAR PARSER (Phase 2B-1: start_utc Epoch)
# ===================================================================

WEEKDAYS: Dict[str, int] = {
    'monday': 0, 'mon': 0,
    'tuesday': 1, 'tue': 1,
    'wednesday': 2, 'wed': 2,
    'thursday': 3, 'thu': 3,
    'friday': 4, 'fri': 4,
    'saturday': 5, 'sat': 5,
    'sunday': 6, 'sun': 6,
}

_WEEKDAY_TIME_RE = re.compile(
    r'^(monday|tuesday|wednesday|thursday|friday|saturday|sunday|mon|tue|wed|thu|fri|sat|sun)\s+(\d{1,2}):(\d{2})',
    re.IGNORECASE
)

_ISO_DATE_TIME_RE = re.compile(
    r'^(\d{4})-(\d{2})-(\d{2})[T\s](\d{1,2}):(\d{2})(?::(\d{2}))?',
    re.IGNORECASE
)


def parse_event_start_utc(time_val: Any, now_dt: Optional[datetime] = None) -> Optional[int]:
    """
    Parses event schedule into an exact integer UTC epoch timestamp (Phase 2B-1).
    - If already int/float: returns int(time_val) if positive.
    - If ISO 8601 string (e.g. '2026-10-28 18:00 UTC' or '2026-10-28T18:00:00Z'): parses exact UTC timestamp.
    - If recurring weekday + time (e.g. 'Wednesday 18:00 UTC'): calculates the next upcoming occurrence in UTC.
    - If vague, invalid, or unparseable (e.g. 'Upcoming Weekend', ''): returns None (no guessing).
    """
    if time_val is None:
        return None

    if isinstance(time_val, (int, float)):
        val = int(time_val)
        return val if val > 0 else None

    if not isinstance(time_val, str):
        return None

    text = time_val.strip()
    if not text:
        return None

    # Reference time in UTC
    if now_dt is not None:
        if now_dt.tzinfo is None:
            now_utc = now_dt.replace(tzinfo=timezone.utc)
        else:
            now_utc = now_dt.astimezone(timezone.utc)
    else:
        now_utc = datetime.now(timezone.utc)

    # 1. Try ISO date-time pattern (YYYY-MM-DD HH:MM[:SS])
    iso_match = _ISO_DATE_TIME_RE.match(text)
    if iso_match:
        try:
            year, month, day, hour, minute, second = iso_match.groups()
            dt = datetime(
                int(year), int(month), int(day),
                int(hour), int(minute), int(second or 0),
                tzinfo=timezone.utc
            )
            return int(dt.timestamp())
        except (ValueError, OverflowError):
            return None

    # 2. Try weekday + time pattern (e.g. 'Wednesday 18:00 UTC')
    wd_match = _WEEKDAY_TIME_RE.match(text)
    if wd_match:
        wd_name, hour_str, min_str = wd_match.groups()
        target_weekday = WEEKDAYS.get(wd_name.lower())
        if target_weekday is not None:
            try:
                target_hour = int(hour_str)
                target_min = int(min_str)
                if not (0 <= target_hour < 24 and 0 <= target_min < 60):
                    return None

                # Calculate next occurrence in UTC
                current_weekday = now_utc.weekday()
                days_ahead = (target_weekday - current_weekday) % 7
                candidate = now_utc.replace(
                    hour=target_hour, minute=target_min, second=0, microsecond=0
                ) + timedelta(days=days_ahead)

                # If candidate is before or equal to now_utc, roll forward to next week
                if candidate <= now_utc:
                    candidate += timedelta(days=7)

                return int(candidate.timestamp())
            except (ValueError, OverflowError):
                return None

    # 3. Unparseable, vague, or unsupported format -> return None (no guessing)
    return None

