"""
Live High-Impact Market Events & Catalysts Fetchers.

Sources (all work directly from non-Iran cloud hosts with zero mandatory API keys):
1. FairEconomy / ForexFactory public weekly JSON feeds (thisweek + nextweek)
   -> Macro & Forex (FOMC, CPI, NFP, GDP, ECB, BoE, PCE, Retail Sales)
   -> Energy (EIA Crude Oil Inventories, Natural Gas Storage, OPEC+)
2. Nasdaq public Earnings Calendar API (next 7 days, filtered for Mega-Cap market movers)
   -> Optional Finnhub Earnings fallback when FINNHUB_API_KEY is configured
3. DeFiLlama Emissions / Token Unlocks API (next 14 days, major cliffs >= $15M)
4. Roshdeto Economic & Political Calendar (SSR HTML, current + next Jalali month)
   -> Iran Bourse, Macro, Gold/Coin, Budget & Political catalysts (gated for Persian / Iran-markets users)
"""
import asyncio
import hashlib
import html
import re
from datetime import datetime, timezone, timedelta
from typing import Any, Dict, List, Optional, Tuple
import httpx

from app.config import FINNHUB_API_KEY
from app.security import _scrub

FAIRECONOMY_URLS = (
    "https://nfs.faireconomy.media/ff_calendar_thisweek.json",
    "https://nfs.faireconomy.media/ff_calendar_nextweek.json",
)

NASDAQ_EARNINGS_URL = "https://api.nasdaq.com/api/calendar/earnings"
DEFILLAMA_EMISSIONS_URL = "https://api.llama.fi/emissions"
ROSHDETO_CALENDAR_URL = "https://roshdeto.ir/calendar/economic-political"

# High-impact energy keywords inside economic calendars
_ENERGY_KEYWORDS = (
    "crude oil",
    "oil inventories",
    "eia ",
    "opec",
    "natural gas",
    "petroleum",
    "brent",
    "wti",
)

# Major currencies tracked for Macro & Forex catalysts
_MAJOR_CURRENCIES = {"USD", "EUR", "GBP", "JPY", "CNY", "CAD", "AUD", "CHF", "ALL"}

# Market-moving Mega-Cap US equities for earnings catalysts
_MEGACAP_STOCKS: Dict[str, str] = {
    "NVDA": "NVIDIA",
    "AAPL": "Apple",
    "MSFT": "Microsoft",
    "AMZN": "Amazon",
    "GOOGL": "Alphabet (Google)",
    "GOOG": "Alphabet (Google)",
    "META": "Meta Platforms",
    "TSLA": "Tesla",
    "AMD": "AMD",
    "AVGO": "Broadcom",
    "NFLX": "Netflix",
    "JPM": "JPMorgan Chase",
    "GS": "Goldman Sachs",
    "COIN": "Coinbase",
    "MSTR": "Strategy (MSTR)",
    "ORCL": "Oracle",
    "PLTR": "Palantir",
    "TSM": "TSMC",
    "INTC": "Intel",
    "CRM": "Salesforce",
    "UBER": "Uber",
    "V": "Visa",
    "MA": "Mastercard",
    "XOM": "ExxonMobil",
    "CVX": "Chevron",
    "LLY": "Eli Lilly",
    "WMT": "Walmart",
}

# Major crypto tokens tracked for large cliff unlocks
_MAJOR_CRYPTO_TOKENS = {
    "SOL", "SUI", "APT", "ARB", "OP", "AVAX", "TON", "ONDO", "TRUMP",
    "ENA", "NEAR", "TIA", "SEI", "STRK", "WLD", "JUP", "ETHFI", "EIGEN",
    "IMX", "HYPE", "ZRO", "PYTH", "JTO", "BERA", "MOVE", "ETH", "BTC",
}

_CURRENCY_MARKET_MAP = {
    "USD": "US Macro & Forex",
    "EUR": "Eurozone Macro & Forex",
    "GBP": "UK Macro & Forex",
    "JPY": "Japan Macro & Forex",
    "CNY": "China Macro & Global",
    "CAD": "Canada Macro & Forex",
    "AUD": "Australia Macro & Forex",
    "CHF": "Switzerland Macro & Forex",
    "ALL": "Global Macro",
}

_BROWSER_HEADERS = {
    "User-Agent": (
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
        "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"
    ),
    "Accept": "application/json, text/plain, */*",
    "Accept-Language": "en-US,en;q=0.9",
}


def _stable_id(prefix: str, *parts: str) -> str:
    raw = "|".join(p.strip().lower() for p in parts if p)
    digest = hashlib.sha1(raw.encode("utf-8")).hexdigest()[:12]
    return f"{prefix}_{digest}"


def _format_utc_label(dt_utc: datetime, suffix: str = "") -> str:
    base = dt_utc.strftime("%Y-%m-%d %H:%M UTC")
    return f"{base} ({suffix})" if suffix else base


def _parse_iso_to_utc(raw_date: Any) -> Optional[datetime]:
    if not raw_date or not isinstance(raw_date, str):
        return None
    s = raw_date.strip()
    if not s:
        return None
    if s.endswith("Z"):
        s = s[:-1] + "+00:00"
    try:
        dt = datetime.fromisoformat(s)
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=timezone.utc)
        return dt.astimezone(timezone.utc)
    except Exception:
        return None


def parse_faireconomy_payload(
    items: Any,
    now_dt: Optional[datetime] = None,
) -> List[Dict[str, Any]]:
    """Pure parser for FairEconomy / ForexFactory JSON calendar rows."""
    if not isinstance(items, list):
        return []
    now = now_dt or datetime.now(timezone.utc)
    cutoff_past = now - timedelta(hours=2)
    cutoff_future = now + timedelta(days=14)
    results: List[Dict[str, Any]] = []

    for row in items:
        if not isinstance(row, dict):
            continue
        title = str(row.get("title") or "").strip()
        country = str(row.get("country") or "").strip().upper()
        impact = str(row.get("impact") or "").strip().lower()
        if not title:
            continue

        lower_title = title.lower()
        is_energy = any(kw in lower_title for kw in _ENERGY_KEYWORDS)

        # Keep High impact macro events + High/Medium energy (EIA Crude Oil is often Medium/High)
        if is_energy:
            if impact not in ("high", "medium"):
                continue
        else:
            if impact != "high":
                continue
            if country and country not in _MAJOR_CURRENCIES:
                continue

        dt_utc = _parse_iso_to_utc(row.get("date"))
        if dt_utc is None or dt_utc < cutoff_past or dt_utc > cutoff_future:
            continue

        forecast = str(row.get("forecast") or "").strip()
        previous = str(row.get("previous") or "").strip()

        if is_energy:
            category = "energy"
            badge_color = "#F59E0B"
            market = "Crude Oil & Energy" if "oil" in lower_title or "opec" in lower_title else "Global Energy"
            symbol = "WTI" if "crude" in lower_title or "oil" in lower_title else ("NGAS" if "gas" in lower_title else "BRENT")
            summary_parts = [f"Official {market} scheduled release."]
        else:
            category = "macro"
            badge_color = "#0284C7"
            market = _CURRENCY_MARKET_MAP.get(country, f"{country} Macro & Forex" if country else "Global Macro")
            symbol = country or "USD"
            summary_parts = [f"High-impact {symbol} macroeconomic indicator release."]

        if forecast and previous:
            summary_parts.append(f"Forecast: {forecast} | Previous: {previous}.")
        elif forecast:
            summary_parts.append(f"Forecast: {forecast}.")
        elif previous:
            summary_parts.append(f"Previous: {previous}.")

        ev_id = _stable_id(category, country, title, dt_utc.strftime("%Y-%m-%d-%H%M"))
        display_title = title if (not country or country in title.upper() or is_energy) else f"{country} {title}"

        results.append({
            "id": ev_id,
            "category": category,
            "market": market,
            "title": display_title,
            "summary": " ".join(summary_parts),
            "impact": "high",
            "time_utc": _format_utc_label(dt_utc),
            "start_utc": int(dt_utc.timestamp()),
            "badge_color": badge_color,
            "symbol": symbol,
            "forecast": forecast,
            "previous": previous,
            "source": "ForexFactory",
        })

    return results


async def fetch_faireconomy_events(
    client: httpx.AsyncClient,
    now_dt: Optional[datetime] = None,
) -> List[Dict[str, Any]]:
    """Fetches this week + next week economic calendar from FairEconomy JSON feeds."""
    async def _get(url: str) -> Any:
        try:
            resp = await client.get(url, headers=_BROWSER_HEADERS, timeout=12.0)
            if resp.status_code == 200:
                return resp.json()
        except Exception as e:
            print(f"⚠️ [MarketEvents][FairEconomy] {url} failed: {_scrub(e)}")
        return []

    payloads = await asyncio.gather(*(_get(u) for u in FAIRECONOMY_URLS))
    combined: List[Dict[str, Any]] = []
    for p in payloads:
        combined.extend(parse_faireconomy_payload(p, now_dt=now_dt))
    return combined


def parse_nasdaq_earnings_payload(
    payload: Any,
    date_str: str,
    now_dt: Optional[datetime] = None,
) -> List[Dict[str, Any]]:
    """Pure parser for Nasdaq public earnings calendar JSON for a single YYYY-MM-DD day."""
    if not isinstance(payload, dict):
        return []
    rows = ((payload.get("data") or {}).get("rows")) or []
    if not isinstance(rows, list):
        return []

    now = now_dt or datetime.now(timezone.utc)
    cutoff_past = now - timedelta(hours=2)
    results: List[Dict[str, Any]] = []

    try:
        base_day = datetime.strptime(date_str, "%Y-%m-%d").replace(tzinfo=timezone.utc)
    except Exception:
        return []

    for row in rows:
        if not isinstance(row, dict):
            continue
        sym = str(row.get("symbol") or "").strip().upper()
        if sym not in _MEGACAP_STOCKS:
            continue

        company = str(row.get("name") or _MEGACAP_STOCKS[sym]).strip()
        time_slot = str(row.get("time") or "").strip().lower()
        if "pre" in time_slot:
            dt_utc = base_day.replace(hour=12, minute=0)
            suffix = "BMO"
        else:
            dt_utc = base_day.replace(hour=20, minute=30)
            suffix = "AMC"

        if dt_utc < cutoff_past:
            continue

        eps_forecast = str(row.get("epsForecast") or "").strip()
        last_year_eps = str(row.get("lastYearEPS") or "").strip()
        quarter = str(row.get("fiscalQuarterEnding") or "").strip()

        summary_bits = [f"{company} quarterly earnings release ({suffix})."]
        if quarter:
            summary_bits.append(f"Quarter ending {quarter}.")
        if eps_forecast and eps_forecast.lower() not in ("n/a", "none"):
            summary_bits.append(f"EPS Forecast: {eps_forecast}.")
        if last_year_eps and last_year_eps.lower() not in ("n/a", "none"):
            summary_bits.append(f"Prior Year EPS: {last_year_eps}.")

        results.append({
            "id": _stable_id("stocks", sym, date_str),
            "category": "stocks",
            "market": "US Stocks / NASDAQ & S&P 500",
            "title": f"{_MEGACAP_STOCKS[sym]} ({sym}) Quarterly Earnings Release",
            "summary": " ".join(summary_bits),
            "impact": "high",
            "time_utc": _format_utc_label(dt_utc, suffix=suffix),
            "start_utc": int(dt_utc.timestamp()),
            "badge_color": "#8B5CF6",
            "symbol": sym,
            "forecast": eps_forecast if eps_forecast.lower() not in ("n/a", "none") else "",
            "previous": last_year_eps if last_year_eps.lower() not in ("n/a", "none") else "",
            "source": "Nasdaq",
        })

    return results


async def fetch_nasdaq_earnings_events(
    client: httpx.AsyncClient,
    now_dt: Optional[datetime] = None,
    days_ahead: int = 7,
) -> List[Dict[str, Any]]:
    """Fetches Mega-Cap US equity earnings from Nasdaq for the next `days_ahead` days."""
    now = now_dt or datetime.now(timezone.utc)
    dates = [(now + timedelta(days=i)).strftime("%Y-%m-%d") for i in range(days_ahead)]
    headers = {
        **_BROWSER_HEADERS,
        "Origin": "https://www.nasdaq.com",
        "Referer": "https://www.nasdaq.com/market-activity/earnings",
    }

    sem = asyncio.Semaphore(3)

    async def _fetch_day(d: str) -> List[Dict[str, Any]]:
        async with sem:
            try:
                resp = await client.get(
                    NASDAQ_EARNINGS_URL,
                    params={"date": d},
                    headers=headers,
                    timeout=10.0,
                )
                if resp.status_code == 200:
                    return parse_nasdaq_earnings_payload(resp.json(), d, now_dt=now)
            except Exception as e:
                print(f"⚠️ [MarketEvents][Nasdaq] {d} failed: {_scrub(e)}")
            return []

    day_lists = await asyncio.gather(*(_fetch_day(d) for d in dates))
    results: List[Dict[str, Any]] = []
    for lst in day_lists:
        results.extend(lst)

    # Optional Finnhub fallback if Nasdaq returned nothing and user configured a real key
    if not results and FINNHUB_API_KEY and FINNHUB_API_KEY != "sandbox_key":
        try:
            start_str = now.strftime("%Y-%m-%d")
            end_str = (now + timedelta(days=days_ahead)).strftime("%Y-%m-%d")
            resp = await client.get(
                "https://finnhub.io/api/v1/calendar/earnings",
                params={"from": start_str, "to": end_str, "token": FINNHUB_API_KEY},
                timeout=10.0,
            )
            if resp.status_code == 200:
                cal = (resp.json() or {}).get("earningsCalendar") or []
                for row in cal:
                    if not isinstance(row, dict):
                        continue
                    sym = str(row.get("symbol") or "").strip().upper()
                    d = str(row.get("date") or "").strip()
                    if sym not in _MEGACAP_STOCKS or not d:
                        continue
                    try:
                        base_day = datetime.strptime(d, "%Y-%m-%d").replace(tzinfo=timezone.utc)
                    except Exception:
                        continue
                    hour_tag = str(row.get("hour") or "amc").strip().lower()
                    dt_utc = base_day.replace(hour=12, minute=0) if hour_tag == "bmo" else base_day.replace(hour=20, minute=30)
                    suffix = "BMO" if hour_tag == "bmo" else "AMC"
                    eps_est = row.get("epsEstimate")
                    eps_str = f"${eps_est:.2f}" if isinstance(eps_est, (int, float)) else ""
                    results.append({
                        "id": _stable_id("stocks", sym, d),
                        "category": "stocks",
                        "market": "US Stocks / NASDAQ & S&P 500",
                        "title": f"{_MEGACAP_STOCKS[sym]} ({sym}) Quarterly Earnings Release",
                        "summary": f"{_MEGACAP_STOCKS[sym]} quarterly earnings release ({suffix})."
                        + (f" EPS Forecast: {eps_str}." if eps_str else ""),
                        "impact": "high",
                        "time_utc": _format_utc_label(dt_utc, suffix=suffix),
                        "start_utc": int(dt_utc.timestamp()),
                        "badge_color": "#8B5CF6",
                        "symbol": sym,
                        "forecast": eps_str,
                        "previous": "",
                        "source": "Finnhub",
                    })
        except Exception as e:
            print(f"⚠️ [MarketEvents][Finnhub] fallback failed: {_scrub(e)}")

    return results


def _clean_symbol(raw: Any) -> str:
    s = re.sub(r"[^A-Za-z0-9]", "", str(raw or "")).upper()
    return s[:12] if s else "CRYPTO"


def parse_defillama_unlocks_payload(
    payload: Any,
    now_dt: Optional[datetime] = None,
    min_usd: float = 15_000_000.0,
) -> List[Dict[str, Any]]:
    """Pure parser for DeFiLlama /emissions JSON (upcoming major crypto token unlocks)."""
    if not isinstance(payload, list):
        return []
    now = now_dt or datetime.now(timezone.utc)
    now_ts = int(now.timestamp())
    max_ts = int((now + timedelta(days=14)).timestamp())
    results: List[Dict[str, Any]] = []

    for item in payload:
        if not isinstance(item, dict):
            continue
        name = str(item.get("name") or "").strip()
        sym = _clean_symbol(item.get("symbol") or item.get("token") or name)
        next_event = item.get("nextEvent")
        if not isinstance(next_event, dict):
            continue

        raw_ts = next_event.get("date")
        try:
            ev_ts = int(float(raw_ts))
        except (TypeError, ValueError):
            continue
        if ev_ts < (now_ts - 7200) or ev_ts > max_ts:
            continue

        # Compute USD value of unlock if token price & unlocked token count exist
        to_unlock = next_event.get("toUnlock")
        total_tokens = 0.0
        if isinstance(to_unlock, list):
            for v in to_unlock:
                try:
                    total_tokens += float(v)
                except (TypeError, ValueError):
                    pass
        elif isinstance(to_unlock, (int, float)):
            total_tokens = float(to_unlock)

        price = 0.0
        try:
            price = float(item.get("price") or item.get("tokenPrice") or 0.0)
        except (TypeError, ValueError):
            price = 0.0

        unlock_usd = total_tokens * price if (total_tokens > 0 and price > 0) else 0.0
        is_major = sym in _MAJOR_CRYPTO_TOKENS

        if unlock_usd < min_usd and not (is_major and total_tokens > 0):
            continue

        dt_utc = datetime.fromtimestamp(ev_ts, tz=timezone.utc)
        if unlock_usd >= 1_000_000:
            usd_label = f"~${unlock_usd / 1_000_000:.1f}M"
            title = f"{name or sym} ({sym}) Major Token Unlock ({usd_label})"
            summary = f"Scheduled token unlock of approximately {usd_label} entering circulating supply."
        else:
            title = f"{name or sym} ({sym}) Scheduled Token Unlock"
            summary = f"Scheduled {sym} ecosystem token unlock entering circulating supply."

        results.append({
            "id": _stable_id("crypto_unlock", sym, dt_utc.strftime("%Y-%m-%d")),
            "category": "crypto",
            "market": f"{name or sym} Ecosystem",
            "title": title,
            "summary": summary,
            "impact": "high",
            "time_utc": _format_utc_label(dt_utc),
            "start_utc": ev_ts,
            "badge_color": "#10B981",
            "symbol": sym,
            "forecast": "",
            "previous": "",
            "source": "DeFiLlama",
            "_sort_usd": unlock_usd,
        })

    # Keep the top 6 largest upcoming crypto unlocks so crypto never floods macro/stocks
    results.sort(key=lambda e: (-float(e.get("_sort_usd") or 0.0), int(e.get("start_utc") or 0)))
    trimmed = results[:6]
    for ev in trimmed:
        ev.pop("_sort_usd", None)
    return trimmed


async def fetch_defillama_unlocks(
    client: httpx.AsyncClient,
    now_dt: Optional[datetime] = None,
) -> List[Dict[str, Any]]:
    """Fetches major upcoming crypto token cliff unlocks from DeFiLlama."""
    try:
        resp = await client.get(DEFILLAMA_EMISSIONS_URL, headers=_BROWSER_HEADERS, timeout=15.0)
        if resp.status_code == 200:
            return parse_defillama_unlocks_payload(resp.json(), now_dt=now_dt)
    except Exception as e:
        print(f"⚠️ [MarketEvents][DeFiLlama] failed: {_scrub(e)}")
    return []


# -------------------------------------------------------------------
# Iran Economic & Political Calendar (Roshdeto SSR HTML)
# -------------------------------------------------------------------

_PERSIAN_MONTHS: Dict[str, int] = {
    "فروردین": 1,
    "اردیبهشت": 2,
    "خرداد": 3,
    "تیر": 4,
    "مرداد": 5,
    "شهریور": 6,
    "مهر": 7,
    "آبان": 8,
    "آذر": 9,
    "دی": 10,
    "بهمن": 11,
    "اسفند": 12,
}

_DIGIT_TRANS = str.maketrans("۰۱۲۳۴۵۶۷۸۹٠١٢٣٤٥٦٧٨٩", "01234567890123456789")

_ROSHDETO_CARD_RE = re.compile(
    r'x-show="\(filterType===\'\'\|\|filterType===\'([^\']+)\'\).*?'
    r'filterImportance===\'([^\']+)\'\).*?'
    r'<span[^>]*>\s*([0-9۰-۹٠-٩]+)\s*</span>\s*'
    r'<span[^>]*>\s*([^<]+?)\s*</span>.*?'
    r'href="(/calendar/economic-political/[^"]+)"[^>]*>.*?'
    r'<h3[^>]*>(.*?)</h3>\s*'
    r'<p[^>]*>(.*?)</p>',
    flags=re.DOTALL | re.IGNORECASE,
)

# Explicit Iran markers that always keep an event even if it mentions global powers
_IRAN_INCLUSION_MARKERS = (
    "iran",
    "tehran",
    "majlis",
    "cbi",
    "tse",
    "ایران",
    "تهران",
    "مجلس",
    "بورس",
    "فرابورس",
    "کدال",
    "سکه",
    "تومان",
    "ریال",
    "مرکز آمار",
    "بودجه",
    "خودرو",
    "برجام",
    "تحریم",
    "یارانه",
    "بنزین",
    "ارز نیما",
    "مرکز مبادله",
    "شورا",
    "دولت",
    "انتخابات",
)

# Global non-Iran calendar events already covered by ForexFactory with exact UTC times
_GLOBAL_DUPLICATE_MARKERS = (
    "fomc",
    "fed-",
    "federal-reserve",
    "فدرال رزرو",
    "ecb-",
    "ecb ",
    "(ecb)",
    "بانک مرکزی اروپا",
    "boe-",
    "(boe)",
    "بانک مرکزی انگلستان",
    "boj-",
    "(boj)",
    "بانک مرکزی ژاپن",
    "us-cpi",
    "us-nfp",
    "us-gdp",
    "us-pce",
    "us-jobs",
    "us-retail",
    "nonfarm",
    "nfp",
    "نرخ بهره آمریکا",
    "تورم آمریکا",
    "اشتغال آمریکا",
    "opec",
    "اوپک",
    "jackson-hole",
    "davos",
)


def gregorian_to_jalali(gy: int, gm: int, gd: int) -> Tuple[int, int, int]:
    """Pure, dependency-free Gregorian (gy, gm, gd) -> Jalali (jy, jm, jd) converter."""
    g_d_m = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334]
    gy2 = gy + 1 if gm > 2 else gy
    days = (
        355666
        + (365 * gy)
        + ((gy2 + 3) // 4)
        - ((gy2 + 99) // 100)
        + ((gy2 + 399) // 400)
        + gd
        + g_d_m[gm - 1]
    )
    jy = -1595 + (33 * (days // 12053))
    days %= 12053
    jy += 4 * (days // 1461)
    days %= 1461
    if days > 365:
        jy += (days - 1) // 365
        days = (days - 1) % 365
    if days < 186:
        jm = 1 + (days // 31)
        jd = 1 + (days % 31)
    else:
        jm = 7 + ((days - 186) // 30)
        jd = 1 + ((days - 186) % 30)
    return jy, jm, jd


def jalali_to_gregorian(jy: int, jm: int, jd: int) -> Tuple[int, int, int]:
    """Pure, dependency-free Jalali (jy, jm, jd) -> Gregorian (gy, gm, gd) converter."""
    jy_adj = jy + 1595
    days = (
        -355668
        + (365 * jy_adj)
        + ((jy_adj // 33) * 8)
        + (((jy_adj % 33) + 3) // 4)
        + jd
    )
    if jm < 7:
        days += (jm - 1) * 31
    else:
        days += ((jm - 7) * 30) + 186
    gy = 400 * (days // 146097)
    days %= 146097
    if days > 36524:
        days -= 1
        gy += 100 * (days // 36524)
        days %= 36524
        if days >= 365:
            days += 1
    gy += 4 * (days // 1461)
    days %= 1461
    if days > 365:
        gy += (days - 1) // 365
        days = (days - 1) % 365
    gd = days + 1
    is_leap = (gy % 4 == 0 and gy % 100 != 0) or (gy % 400 == 0)
    sal_a = [0, 31, 29 if is_leap else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
    gm = 0
    while gm < 13 and gd > sal_a[gm]:
        gd -= sal_a[gm]
        gm += 1
    return gy, gm, gd


def _clean_html_text(raw: str) -> str:
    stripped = re.sub(r"<[^>]+>", " ", str(raw or ""))
    unescaped = html.unescape(stripped)
    return re.sub(r"\s+", " ", unescaped).strip()


def _normalize_persian_token(raw: str) -> str:
    return (
        _clean_html_text(raw)
        .translate(_DIGIT_TRANS)
        .replace("ي", "ی")
        .replace("ك", "ک")
        .strip()
    )


def _is_global_non_iran_event(slug: str, title: str, summary: str) -> bool:
    """Returns True for global Fed/ECB/OPEC events that duplicate ForexFactory."""
    combined = f"{slug} {title}".lower()
    if any(marker in combined for marker in _IRAN_INCLUSION_MARKERS):
        return False
    combined_full = f"{combined} {summary}".lower()
    return any(marker in combined_full for marker in _GLOBAL_DUPLICATE_MARKERS)


def _classify_iran_event_meta(sub_type: str, title: str) -> Tuple[str, str]:
    """Returns (symbol, persian_market_label) for an Iran economic/political catalyst."""
    t = _normalize_persian_token(title)
    st = (sub_type or "").strip().lower()
    if st == "political":
        return "IR-POL", "سیاست و مجلس ایران"
    if "سکه" in t or "طلا" in t:
        return "GOLD-IR", "بازار طلا و سکه ایران"
    if "خودرو" in t:
        return "AUTO", "بازار خودرو و بورس کالا"
    if "تورم" in t or "شاخص قیمت" in t:
        return "CPI-IR", "اقتصاد کلان ایران"
    if "بودجه" in t:
        return "BUDGET", "اقتصاد کلان و بودجه ایران"
    if "بانک مرکزی" in t or "نرخ بهره" in t or "ارز" in t or "دلار" in t:
        return "CBI", "بانک مرکزی و ارز ایران"
    if st == "market" or "بورس" in t or "فرابورس" in t or "کدال" in t or "سهام" in t:
        return "TSE", "بورس و فرابورس تهران"
    return "IR-ECO", "بورس و اقتصاد ایران"


def parse_roshdeto_calendar_html(
    html_text: Any,
    jalali_year: int,
    jalali_month: int,
    now_dt: Optional[datetime] = None,
) -> List[Dict[str, Any]]:
    """
    Pure parser for Roshdeto SSR HTML (`/calendar/economic-political?jy=...&jm=...`).
    Extracts upcoming Iran-specific economic, bourse, gold/coin, and political catalysts,
    filters out global Fed/ECB duplicates and low-impact noise, and anchors each event to
    09:00 IRST (05:30 UTC — Tehran Stock Exchange open) so 30-minute reminders fire at 08:30 IRST.
    """
    if not isinstance(html_text, str) or not html_text.strip():
        return []

    now = now_dt or datetime.now(timezone.utc)
    cutoff_past = now - timedelta(hours=2)
    cutoff_future = now + timedelta(days=45)
    results: List[Dict[str, Any]] = []
    seen_ids = set()

    for match in _ROSHDETO_CARD_RE.finditer(html_text):
        sub_type = match.group(1).strip().lower()
        importance_raw = match.group(2).strip().lower()
        day_token = _normalize_persian_token(match.group(3))
        month_token = _normalize_persian_token(match.group(4))
        href = match.group(5).strip()
        title = _clean_html_text(match.group(6))
        summary = _clean_html_text(match.group(7))

        if not title or importance_raw == "low":
            continue
        if not href.startswith("/calendar/economic-political/"):
            continue

        slug = href.rsplit("/", 1)[-1].strip()
        if not slug or _is_global_non_iran_event(slug, title, summary):
            continue

        try:
            day_num = int(day_token)
        except ValueError:
            continue

        jm = _PERSIAN_MONTHS.get(month_token, jalali_month)
        if not (1 <= jm <= 12 and 1 <= day_num <= 31):
            continue

        try:
            gy, gm, gd = jalali_to_gregorian(jalali_year, jm, day_num)
            # 05:30 UTC == 09:00 IRST (Tehran Stock Exchange market open)
            dt_utc = datetime(gy, gm, gd, 5, 30, tzinfo=timezone.utc)
        except Exception:
            continue

        if dt_utc < cutoff_past or dt_utc > cutoff_future:
            continue

        date_str = dt_utc.strftime("%Y-%m-%d")
        ev_id = _stable_id("iran", slug, date_str)
        if ev_id in seen_ids:
            continue
        seen_ids.add(ev_id)

        symbol, market_label = _classify_iran_event_meta(sub_type, title)
        impact = "high" if importance_raw in ("critical", "high") else "medium"
        safe_href = re.sub(r"[^A-Za-z0-9/_\-]", "", href)
        event_url = f"https://roshdeto.ir{safe_href}" if safe_href.startswith("/calendar/economic-political/") else ROSHDETO_CALENDAR_URL

        results.append({
            "id": ev_id,
            "category": "iran",
            "market": market_label,
            "title": title,
            "summary": summary or f"رویداد مهم {market_label} با اثرگذاری بر بازار سرمایه و اقتصاد ایران.",
            "impact": impact,
            "time_utc": _format_utc_label(dt_utc),
            "start_utc": int(dt_utc.timestamp()),
            "badge_color": "#D97706",
            "symbol": symbol,
            "forecast": "",
            "previous": "",
            "source": "Roshdeto",
            "source_lang": "fa",
            "lang": "fa",
            "url": event_url,
            "sub_type": sub_type,
            "importance_raw": importance_raw,
        })

    return results


async def fetch_roshdeto_iran_events(
    client: httpx.AsyncClient,
    now_dt: Optional[datetime] = None,
) -> List[Dict[str, Any]]:
    """Fetches current and next Jalali month economic/political Iran events from Roshdeto."""
    now = now_dt or datetime.now(timezone.utc)
    # Convert current Tehran date to Jalali (IRST = UTC+03:30)
    tehran_now = now + timedelta(hours=3, minutes=30)
    jy, jm, _ = gregorian_to_jalali(tehran_now.year, tehran_now.month, tehran_now.day)
    next_jy, next_jm = (jy + 1, 1) if jm == 12 else (jy, jm + 1)

    headers = {
        "User-Agent": _BROWSER_HEADERS["User-Agent"],
        "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
        "Accept-Language": "fa-IR,fa;q=0.9,en-US;q=0.5",
    }

    async def _fetch_month(y: int, m: int) -> List[Dict[str, Any]]:
        try:
            resp = await client.get(
                ROSHDETO_CALENDAR_URL,
                params={"jy": str(y), "jm": str(m)},
                headers=headers,
                timeout=12.0,
            )
            if resp.status_code == 200:
                return parse_roshdeto_calendar_html(resp.text, y, m, now_dt=now)
        except Exception as e:
            print(f"⚠️ [MarketEvents][Roshdeto] {y}/{m} failed: {_scrub(e)}")
        return []

    batches = await asyncio.gather(
        _fetch_month(jy, jm),
        _fetch_month(next_jy, next_jm),
    )
    merged: Dict[str, Dict[str, Any]] = {}
    for batch in batches:
        for ev in batch:
            merged[ev["id"]] = ev

    ordered = sorted(
        merged.values(),
        key=lambda e: (e.get("start_utc") is None, int(e.get("start_utc") or 0)),
    )
    return ordered[:15]


async def fetch_all_live_market_events(
    client: httpx.AsyncClient,
    now_dt: Optional[datetime] = None,
) -> List[Dict[str, Any]]:
    """
    Concurrently fetches live high-impact catalysts across Macro/Energy, Mega-Cap Stocks,
    Crypto Unlocks, and Iran Economic/Political Calendar (Roshdeto).
    Deduplicates, drops expired events, caps global (35) and Iran (15) separately so neither
    crowds out the other, and sorts chronologically.
    """
    now = now_dt or datetime.now(timezone.utc)
    cutoff_ts = int((now - timedelta(hours=2)).timestamp())

    results = await asyncio.gather(
        fetch_faireconomy_events(client, now_dt=now),
        fetch_nasdaq_earnings_events(client, now_dt=now),
        fetch_defillama_unlocks(client, now_dt=now),
        fetch_roshdeto_iran_events(client, now_dt=now),
        return_exceptions=True,
    )

    global_merged: Dict[str, Dict[str, Any]] = {}
    iran_merged: Dict[str, Dict[str, Any]] = {}

    for batch in results:
        if isinstance(batch, Exception) or not isinstance(batch, list):
            continue
        for ev in batch:
            ev_id = str(ev.get("id") or "").strip()
            start_utc = ev.get("start_utc")
            if not ev_id:
                continue
            if isinstance(start_utc, int) and start_utc < cutoff_ts:
                continue
            if str(ev.get("category") or "").strip().lower() == "iran":
                iran_merged[ev_id] = ev
            else:
                global_merged[ev_id] = ev

    global_ordered = sorted(
        global_merged.values(),
        key=lambda e: (e.get("start_utc") is None, int(e.get("start_utc") or 0)),
    )[:35]
    iran_ordered = sorted(
        iran_merged.values(),
        key=lambda e: (e.get("start_utc") is None, int(e.get("start_utc") or 0)),
    )[:15]

    combined = global_ordered + iran_ordered
    combined.sort(key=lambda e: (e.get("start_utc") is None, int(e.get("start_utc") or 0)))
    return combined
