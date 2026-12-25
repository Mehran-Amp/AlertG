import os
import re
import json
from datetime import datetime, timezone
from pathlib import Path
from typing import Dict, Any, Optional, List
from urllib.parse import urlparse

APP_VERSION = "3.9.2"

DATA_DIR = os.getenv("DATA_DIR", ".")
CATALOG_FILE = os.getenv("CATALOG_FILE") or (os.path.join(DATA_DIR, "catalog.json") if DATA_DIR != "." else "catalog.json")
CATALOG_SNAPSHOTS_DIR = os.getenv("CATALOG_SNAPSHOTS_DIR") or (os.path.join(DATA_DIR, "catalog_snapshots") if DATA_DIR != "." else "catalog_snapshots")
SYNC_RUNS_FILE = os.getenv("SYNC_RUNS_FILE") or (os.path.join(DATA_DIR, "sync_runs.json") if DATA_DIR != "." else "sync_runs.json")
ALERTS_DATA_FILE = os.getenv("ALERTS_DATA_FILE") or (os.path.join(DATA_DIR, "alerts_data.json") if DATA_DIR != "." else "alerts_data.json")
USER_PROFILES_FILE = os.getenv("USER_PROFILES_FILE") or (os.path.join(DATA_DIR, "user_profiles.json") if DATA_DIR != "." else "user_profiles.json")
# Bump when the catalog.json layout changes; load_catalog() refuses files written by a newer schema.
CATALOG_SCHEMA_VERSION = 1

# Automatic .env loading for CLI tools/scripts if not already in os.environ
def _load_env_file():
    candidates = [
        os.getenv("ENV_FILE", ".env"),
        os.path.join(DATA_DIR, ".env") if DATA_DIR != "." else ".env",
        os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), ".env"),
    ]
    for env_path in candidates:
        if os.path.exists(env_path) and os.path.isfile(env_path):
            try:
                with open(env_path, "r", encoding="utf-8") as f:
                    for line in f:
                        line = line.strip()
                        if not line or line.startswith("#") or "=" not in line:
                            continue
                        k, v = line.split("=", 1)
                        k = k.strip()
                        v = v.strip().strip("'\"")
                        if k and k not in os.environ:
                            os.environ[k] = v
                break
            except Exception:
                pass

_load_env_file()

# 0. Security Configuration, Auth Dependencies & Validation Helpers
API_KEY = os.getenv("API_KEY", "").strip()          # shared key the mobile app sends as X-API-Key
ADMIN_KEY = os.getenv("ADMIN_KEY", "").strip()      # operator key: /status, /debug/*, /test/push
CORS_ORIGINS = [o.strip() for o in os.getenv("CORS_ORIGINS", "").split(",") if o.strip()]

# External Global Stocks & Macro Provider API Keys (with robust default fallback demo keys)
FINNHUB_API_KEY = os.getenv("FINNHUB_API_KEY", "").strip() or "sandbox_key"
TWELVE_DATA_API_KEY = os.getenv("TWELVE_DATA_API_KEY", "").strip() or "demo"
FRED_API_KEY = os.getenv("FRED_API_KEY", "").strip() or "demo_fred"

# Optional DeepSeek / OpenAI-compatible LLM Translation for Market Events (server-side only, disk-cached)
DEEPSEEK_API_KEY = os.getenv("DEEPSEEK_API_KEY", "").strip()
DEEPSEEK_BASE_URL = os.getenv("DEEPSEEK_BASE_URL", "https://api.deepseek.com/v1").strip().rstrip("/")
DEEPSEEK_MODEL = os.getenv("DEEPSEEK_MODEL", "deepseek-chat").strip() or "deepseek-chat"

# Phase REGEX-1: widened to match catalog.json and sync.py, per manager decision.
# - SYMBOL_RE: 1-32 chars (11 single-letter tickers exist: A, T, C, D, P, F, J, L, Q, O, V).
# - EXCHANGE_RE: 2-40 chars (matches sync.py; no single-char exchange exists).
# - Space allowed only in the middle (no leading/trailing space).
# - '&' allowed; EXCHANGE_RE also allows öäüéèáà.
# - No \s (avoids tabs/newlines); only a literal space.
# - (?!.*\.\.) rejects ".." (manager requirement) while still allowing "BRK.B".
SYMBOL_RE = re.compile(
    r'^(?!.*\.\.)[A-Za-z0-9^.=_/\-&\(](?:[A-Za-z0-9^.=_/\-& \(\)]{0,30}[A-Za-z0-9^.=_/\-&\)])?$'
)
EXCHANGE_RE = re.compile(
    r'^(?!.*\.\.)[A-Za-z0-9_.\-&öäüéèáà][A-Za-z0-9_.\-&öäüéèáà ]{0,38}[A-Za-z0-9_.\-&öäüéèáà]$',
    re.IGNORECASE,
)
CHAT_ID_RE = re.compile(r'^(-?\d{1,20}|@[A-Za-z0-9_]{3,64})$')
MAX_ALERTS_PER_USER = 200
MAX_NOTE_LEN = 500
MAX_WEBHOOK_LEN = 500

# 1. Firebase Configuration, Auth & Telegram Bot Metadata
SERVICE_ACCOUNT_FILE = os.path.join(DATA_DIR, "serviceAccountKey.json") if DATA_DIR != "." else "serviceAccountKey.json"

GOOGLE_CLIENT_IDS = [c.strip() for c in os.getenv("GOOGLE_CLIENT_IDS", "").split(",") if c.strip()]
TELEGRAM_BOT_USERNAME = os.getenv("TELEGRAM_BOT_USERNAME", "ANIPriceAlert_bot").strip().lstrip("@") or "ANIPriceAlert_bot"
# AC4a: Mandatory session enforcement for non-guest user_id (set 0 only for emergency rollback)
AUTH_ENFORCE = os.getenv("AUTH_ENFORCE", "1").strip().lower() not in ("0", "false", "no", "off")

TELEGRAM_BOT_TOKEN = os.getenv("TELEGRAM_BOT_TOKEN", "").strip()
TELEGRAM_BOT_METADATA: Dict[str, Any] = {
    "username": "aisocialfeedbot",
    "first_name": "AiSFeed",
    "id": 8597547058,
    "is_connected": False
}

CACHE_TTL_IRAN = 60.0 # Strict 60-second cache as requested for Iran markets

# Iran High-Speed Bridge / Relay Endpoint (aegkala.com Host in Iran)
IRAN_BRIDGE_URL = os.environ.get("IRAN_BRIDGE_URL", "https://aegkala.com/market-bridge.php")
IRAN_BRIDGE_TOKEN = os.environ.get("SIGNALALERT_BRIDGE_TOKEN", os.environ.get("IRAN_BRIDGE_TOKEN", "")).strip()

# Admin Telegram Alerts & Notifications
TELEGRAM_ADMIN_CHAT_ID = os.getenv("TELEGRAM_ADMIN_CHAT_ID", "").strip()

# Provider & Category Kill Switches
# Example: KILL_SWITCH_PROVIDERS="yahoo,nobitex" or KILL_SWITCH_CATEGORIES="crypto,forex"
# Or single env: KILL_SWITCHES="yahoo,iran,macro"
KILL_SWITCH_PROVIDERS = [p.strip().lower() for p in os.getenv("KILL_SWITCH_PROVIDERS", os.getenv("DISABLED_PROVIDERS", "")).split(",") if p.strip()]
KILL_SWITCH_CATEGORIES = [c.strip().lower() for c in os.getenv("KILL_SWITCH_CATEGORIES", os.getenv("DISABLED_CATEGORIES", "")).split(",") if c.strip()]
KILL_SWITCHES = [k.strip().lower() for k in os.getenv("KILL_SWITCHES", os.getenv("KILL_SWITCH", "")).split(",") if k.strip()]
# Phase WS-OFF-1: WebSocket is OFF by default until cPanel proxies /ws.
# Set WS_ENABLED=true (and configure reverse proxy) to enable it.
WS_ENABLED = os.getenv("WS_ENABLED", "").strip().lower() in ("1", "true", "yes", "on")

# Phase Sync-Toggle: Automated weekly catalog sync flag (disabled by default; manual CLI sync preferred)
WEEKLY_CATALOG_SYNC_ENABLED = os.getenv("WEEKLY_CATALOG_SYNC_ENABLED", "").strip().lower() in ("1", "true", "yes", "on")

# Phase 3: Strict Crypto Price Core (Rule R1: exchange isolation, zero cross-exchange fallback)
CRYPTO_STRICT_V2 = os.getenv("CRYPTO_STRICT_V2", "false").strip().lower() in ("1", "true", "yes", "on")
# Phase 3: Real-Time Price Engine Stage A (In-memory snapshot store, zero HTTP in evaluation)
CRYPTO_ENGINE_V2 = os.getenv("CRYPTO_ENGINE_V2", "false").strip().lower() in ("1", "true", "yes", "on")
CRYPTO_SNAPSHOT_MAX_AGE_SECONDS = float(os.getenv("CRYPTO_SNAPSHOT_MAX_AGE_SECONDS", "10.0"))
CRYPTO_MIN_CHECK_INTERVAL_SECONDS = int(os.getenv("CRYPTO_MIN_CHECK_INTERVAL_SECONDS", "1"))

# Phase S1: On-Demand Crypto Snapshot Refresh Settings
CRYPTO_ONDEMAND_ENABLED = os.getenv("CRYPTO_ONDEMAND_ENABLED", "true").strip().lower() in ("1", "true", "yes", "on")
CRYPTO_ONDEMAND_TIMEOUT_SECONDS = float(os.getenv("CRYPTO_ONDEMAND_TIMEOUT_SECONDS", "6.0"))
CRYPTO_ONDEMAND_NEG_TTL_SECONDS = float(os.getenv("CRYPTO_ONDEMAND_NEG_TTL_SECONDS", "5.0"))

# Phase 4: Crypto Alert Validation ('false' / 'warn' / 'enforce')
CRYPTO_VALIDATE_ALERTS = os.getenv("CRYPTO_VALIDATE_ALERTS", "false").strip().lower()

# Phase 5: Dynamic Crypto Exchange Catalogs & Safety Settings
CRYPTO_CATALOG_DIR = os.getenv("CRYPTO_CATALOG_DIR") or (os.path.join(DATA_DIR, "crypto_catalogs") if DATA_DIR != "." else "crypto_catalogs")
CRYPTO_CATALOG_SYNC_ENABLED = os.getenv("CRYPTO_CATALOG_SYNC_ENABLED", "true").strip().lower() in ("1", "true", "yes", "on")
CRYPTO_CATALOG_SYNC_INTERVAL_HOURS = int(os.getenv("CRYPTO_CATALOG_SYNC_INTERVAL_HOURS", os.getenv("CRYPTO_CATALOG_SYNC_HOURS", "2")))
CRYPTO_CATALOG_SYNC_HOURS = float(os.getenv("CRYPTO_CATALOG_SYNC_HOURS", str(CRYPTO_CATALOG_SYNC_INTERVAL_HOURS)))
CRYPTO_CATALOG_MIN_PAIRS = int(os.getenv("CRYPTO_CATALOG_MIN_PAIRS", "20"))
CRYPTO_CATALOG_MAX_DROP_RATIO = float(os.getenv("CRYPTO_CATALOG_MAX_DROP_RATIO", "0.50"))
CRYPTO_CATALOG_MIN_RATIO = float(os.getenv("CRYPTO_CATALOG_MIN_RATIO", "0.7"))

# Phase 7: Real-Time Dedicated Crypto Evaluation Job (Stage B - 1s cadence)
CRYPTO_STAGE_B_ENABLED = os.getenv("CRYPTO_STAGE_B_ENABLED", "false").strip().lower() in ("1", "true", "yes", "on")
CRYPTO_DEDICATED_JOB = os.getenv("CRYPTO_DEDICATED_JOB", "false").strip().lower() in ("1", "true", "yes", "on")

# Phase 7: Stage C - WebSocket Producers (Demand-driven, sub-50ms live stream)
CRYPTO_STREAM_ENABLED = os.getenv("CRYPTO_STREAM_ENABLED", "false").strip().lower() in ("1", "true", "yes", "on")
CRYPTO_STREAM_BINANCE = os.getenv("CRYPTO_STREAM_BINANCE", "false").strip().lower() in ("1", "true", "yes", "on")
CRYPTO_STREAM_BYBIT = os.getenv("CRYPTO_STREAM_BYBIT", "false").strip().lower() in ("1", "true", "yes", "on")
CRYPTO_STREAM_OKX = os.getenv("CRYPTO_STREAM_OKX", "false").strip().lower() in ("1", "true", "yes", "on")





# Iranian Bourse (TSETMC) via the tsetmc-gateway service. Separate market; OFF by default.
IRAN_BOURSE_ENABLED = os.getenv("IRAN_BOURSE_ENABLED", "false").strip().lower() in ("1", "true", "yes", "on")
IRAN_BOURSE_GATEWAY_URL = os.getenv("IRAN_BOURSE_GATEWAY_URL", "").strip()
IRAN_BOURSE_GATEWAY_KEY = os.getenv("IRAN_BOURSE_GATEWAY_KEY", "").strip()
IRAN_BOURSE_ALLOWED_VERSIONS = [v.strip() for v in os.getenv("IRAN_BOURSE_ALLOWED_VERSIONS", "0.2.2").split(",") if v.strip()]
IRAN_BOURSE_POLL_SECONDS = max(3.0, float(os.getenv("IRAN_BOURSE_POLL_SECONDS", "5")))
IRAN_BOURSE_STALE_SECONDS = float(os.getenv("IRAN_BOURSE_STALE_SECONDS", "60"))
IRAN_BOURSE_HTTP_TIMEOUT = float(os.getenv("IRAN_BOURSE_HTTP_TIMEOUT", "5"))
IRAN_BOURSE_ALLOWED_USER_IDS = [u.strip() for u in os.getenv("IRAN_BOURSE_ALLOWED_USER_IDS", "").split(",") if u.strip()]
IRAN_BOURSE_HEALTH_LOG_SECONDS = max(60.0, float(os.getenv("IRAN_BOURSE_HEALTH_LOG_SECONDS", "180")))
IRAN_BOURSE_OUTAGE_ALERT_SECONDS = max(60.0, float(os.getenv("IRAN_BOURSE_OUTAGE_ALERT_SECONDS", "600")))
IRAN_BOURSE_OUTAGE_REPEAT_SECONDS = max(300.0, float(os.getenv("IRAN_BOURSE_OUTAGE_REPEAT_SECONDS", "1800")))


# 4-Store App Release Metadata & Share Links (Google Play, Cafe Bazaar, Myket, Apple App Store)
APP_ANDROID_PACKAGE_ID = os.getenv("APP_ANDROID_PACKAGE_ID", "com.faridamp.anipricealert").strip() or "com.faridamp.anipricealert"


def _safe_int_env(key: str, default: int = 0) -> int:
    raw = os.getenv(key, "").strip()
    if not raw:
        return default
    try:
        return max(0, int(raw))
    except Exception:
        return default


def get_store_release_metadata() -> Dict[str, Any]:
    """
    Returns per-store release version metadata and canonical store / share URLs
    dynamically from environment variables so operators can update `.env` without code changes.
    """
    pkg = os.getenv("APP_ANDROID_PACKAGE_ID", APP_ANDROID_PACKAGE_ID).strip() or "com.faridamp.anipricealert"
    default_ver = os.getenv("APP_RELEASE_VERSION", "").strip()
    default_build = _safe_int_env("APP_RELEASE_BUILD", 0)
    default_min_build = _safe_int_env("APP_MIN_REQUIRED_BUILD", 0)

    notes_fa = os.getenv("APP_UPDATE_NOTES_FA", "").strip()
    notes_en = os.getenv("APP_UPDATE_NOTES_EN", "").strip()
    share_url = os.getenv("APP_SHARE_URL", "").strip()

    store_specs = (
        (
            "googleplay",
            "GOOGLEPLAY",
            f"market://details?id={pkg}",
            f"https://play.google.com/store/apps/details?id={pkg}",
        ),
        (
            "cafebazaar",
            "CAFEBAZAAR",
            f"bazaar://details?id={pkg}",
            f"https://cafebazaar.ir/app/{pkg}",
        ),
        (
            "myket",
            "MYKET",
            f"myket://details?id={pkg}",
            f"https://myket.ir/app/{pkg}",
        ),
        (
            "appstore",
            "APPSTORE",
            "",
            "",
        ),
        (
            "direct",
            "DIRECT",
            share_url,
            share_url,
        ),
    )

    stores: Dict[str, Dict[str, Any]] = {}
    for key, env_suffix, default_deep, default_web in store_specs:
        ver = os.getenv(f"APP_RELEASE_VERSION_{env_suffix}", "").strip() or default_ver
        build = _safe_int_env(f"APP_RELEASE_BUILD_{env_suffix}", default_build)
        min_build = _safe_int_env(f"APP_MIN_REQUIRED_BUILD_{env_suffix}", default_min_build)
        custom_url = os.getenv(f"APP_STORE_URL_{env_suffix}", "").strip()
        deep_url = os.getenv(f"APP_STORE_DEEPLINK_{env_suffix}", "").strip() or (custom_url if key in ("appstore", "direct") else default_deep)
        web_url = custom_url or default_web
        stores[key] = {
            "latest_version": ver,
            "latest_build": build,
            "min_required_build": min_build,
            "deep_link_url": deep_url,
            "store_url": web_url,
        }

    return {
        "package_id": pkg,
        "share_url": share_url,
        "release_notes": {
            "fa": notes_fa,
            "en": notes_en,
        },
        "stores": stores,
    }


_DEFAULT_ANNOUNCEMENT_FILE = str(
    Path(__file__).resolve().parent.parent / "config" / "announcement.json"
)
_MAX_ANNOUNCEMENT_FILE_BYTES = 65536
_MAX_ANNOUNCEMENT_URL_LENGTH = 512
_ALLOWED_ANNOUNCEMENT_SEVERITIES = ("info", "warning", "success", "promo")
_ANNOUNCEMENT_ID_RE = re.compile(r"^[A-Za-z0-9._:-]{1,64}$")
_ANNOUNCEMENT_LANG_RE = re.compile(r"^[a-z]{2,8}(?:[-_][a-zA-Z]{2,8})?$")


def _sanitize_announcement_url(raw: Any) -> str:
    if not isinstance(raw, str):
        return ""
    url = raw.strip()
    if not url or len(url) > _MAX_ANNOUNCEMENT_URL_LENGTH:
        return ""
    if any(ord(ch) < 32 or ord(ch) == 127 or ch.isspace() for ch in url):
        return ""
    try:
        parsed = urlparse(url)
    except Exception:
        return ""
    scheme = (parsed.scheme or "").lower()
    if scheme in ("https", "http"):
        if not parsed.netloc:
            return ""
        return url
    if scheme == "tg":
        if not (parsed.netloc or parsed.path.strip("/")):
            return ""
        return url
    return ""


def _sanitize_localized_text(raw: Any, max_len: int) -> Dict[str, str]:
    if isinstance(raw, str):
        text = raw.strip()
        if not text:
            return {}
        clipped = text[:max_len]
        return {"fa": clipped, "en": clipped}
    if isinstance(raw, dict):
        cleaned: Dict[str, str] = {}
        for k, v in raw.items():
            if not isinstance(k, str) or not isinstance(v, str):
                continue
            key = k.strip().lower()
            if not _ANNOUNCEMENT_LANG_RE.match(key):
                continue
            val = v.strip()
            if val:
                cleaned[key] = val[:max_len]
        return cleaned
    return {}


def _parse_iso_utc(raw: Any) -> Optional[datetime]:
    if not isinstance(raw, str):
        return None
    text = raw.strip()
    if not text:
        return None
    if text.endswith("Z"):
        text = text[:-1] + "+00:00"
    try:
        dt = datetime.fromisoformat(text)
    except Exception:
        return None
    if dt.tzinfo is None:
        return dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc)


def get_active_announcement(now_utc: Optional[datetime] = None) -> Optional[Dict[str, Any]]:
    """
    Reads the optional in-app announcement JSON file live from disk (no restart required).
    Path comes exclusively from `APP_ANNOUNCEMENT_FILE` or `<repo_root>/config/announcement.json`.
    Returns a strictly sanitized dict when enabled and unexpired, or `None` otherwise.
    """
    path = os.getenv("APP_ANNOUNCEMENT_FILE", "").strip() or _DEFAULT_ANNOUNCEMENT_FILE
    try:
        if not os.path.isfile(path):
            return None
        if os.path.getsize(path) > _MAX_ANNOUNCEMENT_FILE_BYTES:
            return None
        with open(path, "rb") as f:
            raw_bytes = f.read(_MAX_ANNOUNCEMENT_FILE_BYTES + 1)
        if len(raw_bytes) > _MAX_ANNOUNCEMENT_FILE_BYTES:
            return None
        data = json.loads(raw_bytes.decode("utf-8"))
    except Exception:
        return None

    if not isinstance(data, dict):
        return None
    if data.get("enabled") is not True:
        return None

    raw_id = data.get("id")
    if not isinstance(raw_id, str):
        return None
    ann_id = raw_id.strip()
    if not _ANNOUNCEMENT_ID_RE.match(ann_id):
        return None

    ref_now = (now_utc or datetime.now(timezone.utc)).astimezone(timezone.utc)
    raw_expires = data.get("expires_at")
    expires_iso = ""
    if isinstance(raw_expires, str) and raw_expires.strip():
        expires_dt = _parse_iso_utc(raw_expires)
        if expires_dt is None or expires_dt <= ref_now:
            return None
        expires_iso = expires_dt.isoformat()

    title = _sanitize_localized_text(data.get("title"), max_len=120)
    body = _sanitize_localized_text(data.get("body"), max_len=400)
    if not title and not body:
        return None

    raw_severity = data.get("severity")
    severity = (
        raw_severity.strip().lower()
        if isinstance(raw_severity, str)
        else "info"
    )
    if severity not in _ALLOWED_ANNOUNCEMENT_SEVERITIES:
        severity = "info"

    action_url = _sanitize_announcement_url(data.get("action_url"))
    action_label = _sanitize_localized_text(data.get("action_label"), max_len=48) if action_url else {}

    languages: List[str] = []
    raw_langs = data.get("languages")
    if isinstance(raw_langs, list):
        for item in raw_langs[:16]:
            if isinstance(item, str):
                code = item.strip().lower()
                if code and _ANNOUNCEMENT_LANG_RE.match(code) and code not in languages:
                    languages.append(code)

    return {
        "id": ann_id,
        "severity": severity,
        "title": title,
        "body": body,
        "action_url": action_url,
        "action_label": action_label,
        "expires_at": expires_iso,
        "languages": languages,
    }



