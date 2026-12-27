"""Core CafeBazaar In-App Billing verification & entitlement store (no FastAPI dependency).

Implements official CafeBazaar Developer API v2 endpoints:
- Subscription validation:
  GET https://pardakht.cafebazaar.ir/devapi/v2/api/applications/<package_name>/subscriptions/<subscription_id>/purchases/<purchase_token>
- In-app product (consumable) validation:
  GET https://pardakht.cafebazaar.ir/devapi/v2/api/validate/<package_name>/inapp/<product_id>/purchases/<purchase_token>/
- OAuth 2.0 token refresh:
  POST https://pardakht.cafebazaar.ir/devapi/v2/auth/token/

Also supports optional fallback header `CAFEBAZAAR-PISHKHAN-API-SECRET` if configured
without OAuth credentials (note: Pishkhan API secret is primarily documented for
`api.pishkhan.cafebazaar.ir`, so OAuth 2.0 is preferred for `pardakht.cafebazaar.ir`).

Never logs or persists raw `purchase_token` values; only `sha256(purchase_token)`.
"""

from __future__ import annotations

import hashlib
import json
import logging
import os
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from typing import Any, Callable, Dict, List, Optional, Tuple

import app.config as _app_config

logger = logging.getLogger("anipricealert.billing")

CAFEBAZAAR_BASE_URL = "https://pardakht.cafebazaar.ir"
DEFAULT_PACKAGE_NAME = "com.faridamp.anipricealert"
SUPPORTED_STORES = frozenset({"cafebazaar"})
SUPPORTED_PRODUCT_TYPES = frozenset({"subscription", "consumable"})

# Canonical SKU catalog matching lib/features/subscription/services/billing_adapter.dart
SKU_CATALOG: Dict[str, Dict[str, Any]] = {
    "anipricealert_plus_quarterly": {"tier": "plus", "period": "quarterly", "duration_days": 90},
    "anipricealert_plus_semiannual": {"tier": "plus", "period": "semiannual", "duration_days": 180},
    "anipricealert_plus_yearly": {"tier": "plus", "period": "yearly", "duration_days": 365},
    "anipricealert_premium_quarterly": {"tier": "premium", "period": "quarterly", "duration_days": 90},
    "anipricealert_premium_semiannual": {"tier": "premium", "period": "semiannual", "duration_days": 180},
    "anipricealert_premium_yearly": {"tier": "premium", "period": "yearly", "duration_days": 365},
}

TIER_RANK: Dict[str, int] = {"free": 0, "plus": 1, "premium": 2}

MAX_PURCHASE_TOKEN_LEN = 1024
MAX_ORDER_ID_LEN = 128
HTTP_TIMEOUT_SECONDS = 10.0

_DEFAULT_ENTITLEMENTS_FILE = (
    os.path.join(_app_config.DATA_DIR, "entitlements.json")
    if _app_config.DATA_DIR != "."
    else "entitlements.json"
)
# Explicit override hook for tests (leave None in production to follow app.config.DATA_DIR dynamically).
ENTITLEMENTS_FILE: Optional[str] = None

_store_lock = threading.Lock()
_token_cache_lock = threading.Lock()
_cached_access_token: Optional[str] = None
_cached_access_token_expiry: float = 0.0

_RATE_WINDOW_SECONDS = 60.0
VERIFY_RATE_LIMIT_PER_MIN = 20
_rate_buckets: Dict[str, List[float]] = {}
_rate_lock = threading.Lock()


class BillingError(Exception):
    """Structured domain error mapped cleanly to HTTP status codes by the router."""

    def __init__(self, status_code: int, code: str, message: str = "") -> None:
        super().__init__(message or code)
        self.status_code = int(status_code)
        self.code = code
        self.message = message or code


@dataclass(frozen=True)
class CafeBazaarConfig:
    package_name: str
    product_type: str
    client_id: str
    client_secret: str
    refresh_token: str
    pishkhan_api_secret: str

    @property
    def has_oauth(self) -> bool:
        return bool(self.client_id and self.client_secret and self.refresh_token)

    @property
    def is_configured(self) -> bool:
        return self.has_oauth or bool(self.pishkhan_api_secret)


@dataclass(frozen=True)
class VerificationResult:
    verified: bool
    status: str
    acct_id: str
    store: str
    sku_id: str
    tier: str
    expires_at: Optional[str]
    auto_renewing: bool
    should_consume: bool
    already_processed: bool = False
    previous_tier: Optional[str] = None
    replaced_days: int = 0

    def to_dict(self) -> Dict[str, Any]:
        return {
            "verified": self.verified,
            "status": self.status,
            "acct_id": self.acct_id,
            "store": self.store,
            "sku_id": self.sku_id,
            "tier": self.tier,
            "expires_at": self.expires_at,
            "auto_renewing": self.auto_renewing,
            "should_consume": self.should_consume,
            "already_processed": self.already_processed,
            "previous_tier": self.previous_tier,
            "replaced_days": self.replaced_days,
        }


HttpResponse = Tuple[int, str]
HttpGetFn = Callable[[str, Dict[str, str], float], HttpResponse]
HttpPostFormFn = Callable[[str, Dict[str, str], Dict[str, str], float], HttpResponse]


def load_config_from_env() -> CafeBazaarConfig:
    pkg = (
        os.getenv("CAFEBAZAAR_PACKAGE_NAME", "").strip()
        or os.getenv("APP_ANDROID_PACKAGE_ID", "").strip()
        or DEFAULT_PACKAGE_NAME
    )
    raw_type = os.getenv("CAFEBAZAAR_PRODUCT_TYPE", "consumable").strip().lower()
    product_type = raw_type if raw_type in SUPPORTED_PRODUCT_TYPES else "consumable"
    return CafeBazaarConfig(
        package_name=pkg,
        product_type=product_type,
        client_id=os.getenv("CAFEBAZAAR_CLIENT_ID", "").strip(),
        client_secret=os.getenv("CAFEBAZAAR_CLIENT_SECRET", "").strip(),
        refresh_token=os.getenv("CAFEBAZAAR_REFRESH_TOKEN", "").strip(),
        pishkhan_api_secret=os.getenv("CAFEBAZAAR_PISHKHAN_API_SECRET", "").strip(),
    )


def hash_purchase_token(token: str) -> str:
    return hashlib.sha256(token.strip().encode("utf-8")).hexdigest()


def _get_entitlements_path() -> str:
    if ENTITLEMENTS_FILE is not None:
        return ENTITLEMENTS_FILE
    data_dir = getattr(_app_config, "DATA_DIR", ".") or "."
    if data_dir == ".":
        return "entitlements.json"
    return os.path.join(data_dir, "entitlements.json")


def _empty_store() -> Dict[str, Any]:
    return {"schema_version": 1, "entitlements": {}, "used_tokens": {}}


def _parse_valid_store_bytes(raw: bytes) -> Optional[Dict[str, Any]]:
    try:
        data = json.loads(raw.decode("utf-8"))
    except Exception:
        return None
    if not isinstance(data, dict):
        return None
    ents = data.get("entitlements")
    used = data.get("used_tokens")
    if not isinstance(ents, dict) or not isinstance(used, dict):
        return None
    return {
        "schema_version": 1,
        "entitlements": ents,
        "used_tokens": used,
    }


def _write_bytes_atomic(target_path: str, raw: bytes) -> None:
    parent = os.path.dirname(target_path)
    if parent:
        os.makedirs(parent, exist_ok=True)
    tmp = f"{target_path}.tmp"
    with open(tmp, "wb") as f:
        f.write(raw)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, target_path)


def _quarantine_corrupt_file(path: str) -> Optional[str]:
    epoch = int(time.time())
    bad_path = f"{path}.bad.{epoch}"
    suffix = 1
    while os.path.exists(bad_path):
        bad_path = f"{path}.bad.{epoch}.{suffix}"
        suffix += 1
    try:
        os.replace(path, bad_path)
        return bad_path
    except OSError as exc:
        logger.error("🔴 [Billing] Failed to rename corrupt store %s: %s", path, exc)
        return None


def _list_backup_candidates(path: str) -> List[str]:
    candidates: List[str] = [f"{path}.prev"]
    base_dir = os.path.dirname(path) or "."
    backups_dir = os.path.join(base_dir, "backups")
    if os.path.isdir(backups_dir):
        try:
            names = [
                name
                for name in os.listdir(backups_dir)
                if name.startswith("entitlements-") and name.endswith(".json")
            ]
        except OSError:
            names = []
        for name in sorted(names, reverse=True):
            full = os.path.join(backups_dir, name)
            if os.path.isfile(full):
                candidates.append(full)
    return candidates


def _load_store_unlocked(path: str) -> Dict[str, Any]:
    if not os.path.exists(path):
        return _empty_store()
    try:
        with open(path, "rb") as f:
            raw = f.read()
        parsed = _parse_valid_store_bytes(raw)
        if parsed is not None:
            return parsed
        reason = "invalid store schema or JSON"
    except Exception as exc:
        reason = str(exc)

    bad_path = _quarantine_corrupt_file(path)
    for candidate in _list_backup_candidates(path):
        if not os.path.isfile(candidate):
            continue
        try:
            with open(candidate, "rb") as f:
                cand_raw = f.read()
        except OSError:
            continue
        recovered = _parse_valid_store_bytes(cand_raw)
        if recovered is None:
            continue
        payload = json.dumps(recovered, ensure_ascii=False, indent=2, sort_keys=True).encode("utf-8")
        try:
            _write_bytes_atomic(path, payload)
        except OSError as exc:
            logger.error("🔴 [Billing] Failed to persist recovered store %s: %s", path, exc)
        logger.error("🔴 [Billing] entitlements recovered from %s", os.path.basename(candidate))
        return recovered

    logger.error(
        "🔴 [Billing] CRITICAL: entitlements store %s corrupted (%s, quarantined=%s) and no valid backup found; starting empty!",
        path,
        reason,
        bad_path,
    )
    return _empty_store()


def _save_store_atomic_unlocked(path: str, data: Dict[str, Any]) -> None:
    parent = os.path.dirname(path)
    if parent:
        os.makedirs(parent, exist_ok=True)
    if os.path.isfile(path):
        try:
            with open(path, "rb") as f:
                prev_raw = f.read()
            if _parse_valid_store_bytes(prev_raw) is not None:
                _write_bytes_atomic(f"{path}.prev", prev_raw)
        except OSError as exc:
            logger.warning("⚠️ [Billing] Failed to update .prev backup for %s: %s", path, exc)
    payload = json.dumps(data, ensure_ascii=False, indent=2, sort_keys=True).encode("utf-8")
    _write_bytes_atomic(path, payload)


def _utc_now(now_utc: Optional[datetime] = None) -> datetime:
    if now_utc is None:
        return datetime.now(timezone.utc)
    if now_utc.tzinfo is None:
        return now_utc.replace(tzinfo=timezone.utc)
    return now_utc.astimezone(timezone.utc)


def _format_utc(dt: datetime) -> str:
    return dt.astimezone(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")


def _parse_utc(raw: Optional[str]) -> Optional[datetime]:
    if not raw or not isinstance(raw, str):
        return None
    text = raw.strip()
    if not text:
        return None
    if text.endswith("Z"):
        text = text[:-1] + "+00:00"
    try:
        dt = datetime.fromisoformat(text)
    except ValueError:
        return None
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc)


def _resolve_active_entitlement(
    existing_ent: Any,
    now: datetime,
) -> Tuple[Optional[str], Optional[datetime]]:
    if not isinstance(existing_ent, dict):
        return None, None
    raw_tier = str(existing_ent.get("tier") or "free").strip().lower()
    if raw_tier not in TIER_RANK or raw_tier == "free":
        return None, None
    exp = _parse_utc(existing_ent.get("expires_at"))
    if exp is None or exp <= now:
        return None, None
    return raw_tier, exp


def _remaining_days(expires_at: datetime, now: datetime) -> int:
    remaining = expires_at - now
    if remaining <= timedelta(0):
        return 0
    total_micros = (remaining.days * 86400 + remaining.seconds) * 1_000_000 + remaining.microseconds
    day_micros = 86400 * 1_000_000
    return (total_micros + day_micros - 1) // day_micros


def check_verify_rate_limit(acct_id: str, now_ts: Optional[float] = None) -> None:
    now = time.time() if now_ts is None else float(now_ts)
    cutoff = now - _RATE_WINDOW_SECONDS
    key = acct_id.strip().lower()
    with _rate_lock:
        recent = [t for t in _rate_buckets.get(key, []) if t > cutoff]
        if len(recent) >= VERIFY_RATE_LIMIT_PER_MIN:
            _rate_buckets[key] = recent
            raise BillingError(429, "rate_limited", "Too many verification attempts.")
        recent.append(now)
        _rate_buckets[key] = recent


def reset_billing_caches_for_testing() -> None:
    global _cached_access_token, _cached_access_token_expiry
    with _token_cache_lock:
        _cached_access_token = None
        _cached_access_token_expiry = 0.0
    with _rate_lock:
        _rate_buckets.clear()


def _default_http_get(url: str, headers: Dict[str, str], timeout: float) -> HttpResponse:
    req = urllib.request.Request(url, headers=headers, method="GET")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return int(resp.getcode()), resp.read().decode("utf-8", errors="replace")
    except urllib.error.HTTPError as err:
        body = err.read().decode("utf-8", errors="replace") if err.fp else ""
        return int(err.code), body


def _default_http_post_form(
    url: str,
    form: Dict[str, str],
    headers: Dict[str, str],
    timeout: float,
) -> HttpResponse:
    encoded = urllib.parse.urlencode(form).encode("utf-8")
    merged = {"Content-Type": "application/x-www-form-urlencoded", **headers}
    req = urllib.request.Request(url, data=encoded, headers=merged, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return int(resp.getcode()), resp.read().decode("utf-8", errors="replace")
    except urllib.error.HTTPError as err:
        body = err.read().decode("utf-8", errors="replace") if err.fp else ""
        return int(err.code), body


def build_validation_url(
    package_name: str,
    sku_id: str,
    purchase_token: str,
    product_type: str,
) -> str:
    pkg = urllib.parse.quote(package_name.strip(), safe="")
    sku = urllib.parse.quote(sku_id.strip(), safe="")
    tok = urllib.parse.quote(purchase_token.strip(), safe="")
    if product_type == "subscription":
        return (
            f"{CAFEBAZAAR_BASE_URL}/devapi/v2/api/applications/"
            f"{pkg}/subscriptions/{sku}/purchases/{tok}"
        )
    return (
        f"{CAFEBAZAAR_BASE_URL}/devapi/v2/api/validate/"
        f"{pkg}/inapp/{sku}/purchases/{tok}/"
    )


def _get_auth_headers(
    cfg: CafeBazaarConfig,
    http_post_form: HttpPostFormFn,
    now_ts: float,
) -> Dict[str, str]:
    global _cached_access_token, _cached_access_token_expiry
    if cfg.has_oauth:
        with _token_cache_lock:
            if _cached_access_token and now_ts < (_cached_access_token_expiry - 60.0):
                return {"Authorization": f"Bearer {_cached_access_token}"}

        token_url = f"{CAFEBAZAAR_BASE_URL}/devapi/v2/auth/token/"
        form = {
            "grant_type": "refresh_token",
            "client_id": cfg.client_id,
            "client_secret": cfg.client_secret,
            "refresh_token": cfg.refresh_token,
        }
        try:
            status_code, body = http_post_form(token_url, form, {}, HTTP_TIMEOUT_SECONDS)
        except Exception as exc:
            logger.warning("⚠️ [Billing] CafeBazaar OAuth refresh network error: %s", type(exc).__name__)
            raise BillingError(503, "store_unavailable", "Store verification temporarily unavailable.")

        if status_code != 200:
            logger.warning("⚠️ [Billing] CafeBazaar OAuth refresh failed HTTP %s", status_code)
            raise BillingError(503, "store_unavailable", "Store verification authentication failed.")

        try:
            payload = json.loads(body)
        except ValueError:
            raise BillingError(503, "store_unavailable", "Invalid auth response from store.")

        access_token = str(payload.get("access_token") or "").strip()
        if not access_token:
            raise BillingError(503, "store_unavailable", "Missing access token from store.")
        try:
            expires_in = max(60, int(payload.get("expires_in", 3600)))
        except (TypeError, ValueError):
            expires_in = 3600

        with _token_cache_lock:
            _cached_access_token = access_token
            _cached_access_token_expiry = now_ts + float(expires_in)

        return {"Authorization": f"Bearer {access_token}"}

    if cfg.pishkhan_api_secret:
        return {"CAFEBAZAAR-PISHKHAN-API-SECRET": cfg.pishkhan_api_secret}

    raise BillingError(503, "billing_not_configured", "CafeBazaar server credentials are not configured.")


def _parse_subscription_response(
    payload: Dict[str, Any],
    now: datetime,
) -> Tuple[datetime, bool, bool]:
    raw_valid_until = payload.get("validUntilTimestampMsec")
    try:
        valid_until_ms = int(raw_valid_until)
    except (TypeError, ValueError):
        raise BillingError(502, "invalid_store_response", "Missing validUntilTimestampMsec.")
    if valid_until_ms <= 0:
        raise BillingError(400, "purchase_invalid", "Invalid subscription expiry timestamp.")

    expires_at = datetime.fromtimestamp(valid_until_ms / 1000.0, tz=timezone.utc)
    if expires_at <= now:
        raise BillingError(400, "purchase_expired", "Subscription has expired.")

    auto_renewing = bool(payload.get("autoRenewing", False))
    return expires_at, auto_renewing, False


def _parse_consumable_response(
    payload: Dict[str, Any],
    sku_info: Dict[str, Any],
    existing_expires: Optional[datetime],
    now: datetime,
) -> Tuple[datetime, bool, bool]:
    raw_state = payload.get("purchaseState")
    try:
        purchase_state = int(raw_state)
    except (TypeError, ValueError):
        raise BillingError(502, "invalid_store_response", "Missing purchaseState.")
    # CafeBazaar spec: 0 = purchased, 1 = canceled/refunded
    if purchase_state != 0:
        raise BillingError(400, "purchase_canceled", "Purchase was canceled or refunded.")

    raw_consumption = payload.get("consumptionState", 1)
    try:
        consumption_state = int(raw_consumption)
    except (TypeError, ValueError):
        consumption_state = 1
    # CafeBazaar spec: 0 = consumed, 1 = not consumed
    should_consume = consumption_state == 1

    base_time = existing_expires if (existing_expires and existing_expires > now) else now
    expires_at = base_time + timedelta(days=int(sku_info["duration_days"]))
    return expires_at, False, should_consume


def validate_verify_inputs(
    store: str,
    sku_id: str,
    purchase_token: str,
    order_id: Optional[str],
    product_type: Optional[str],
    default_product_type: str,
) -> Tuple[str, str, str, str, str]:
    clean_store = (store or "").strip().lower()
    if clean_store not in SUPPORTED_STORES:
        raise BillingError(400, "unsupported_store", "Unsupported billing store.")

    clean_sku = (sku_id or "").strip()
    if clean_sku not in SKU_CATALOG:
        raise BillingError(400, "invalid_sku", "Unknown subscription SKU.")

    clean_token = (purchase_token or "").strip()
    if not clean_token or len(clean_token) > MAX_PURCHASE_TOKEN_LEN:
        raise BillingError(400, "invalid_token", "Invalid purchase token.")

    clean_order = (order_id or "").strip()[:MAX_ORDER_ID_LEN]

    raw_server_type = (default_product_type or "consumable").strip().lower()
    server_type = (
        raw_server_type if raw_server_type in SUPPORTED_PRODUCT_TYPES else "consumable"
    )

    requested_type = (product_type or "").strip().lower()
    if requested_type and requested_type != server_type:
        safe_requested = (
            "".join(ch for ch in requested_type[:32] if ch.isalnum() or ch in ("_", "-"))
            or "<invalid>"
        )
        logger.warning(
            "⚠️ [Billing] Client product_type=%s ignored; using server configured product_type=%s sku=%s",
            safe_requested,
            server_type,
            clean_sku,
        )

    return clean_store, clean_sku, clean_token, clean_order, server_type


def verify_and_record_purchase(
    *,
    acct_id: str,
    store: str,
    sku_id: str,
    purchase_token: str,
    order_id: Optional[str] = None,
    product_type: Optional[str] = None,
    cfg: Optional[CafeBazaarConfig] = None,
    http_get: Optional[HttpGetFn] = None,
    http_post_form: Optional[HttpPostFormFn] = None,
    now_utc: Optional[datetime] = None,
) -> VerificationResult:
    clean_acct = (acct_id or "").strip()
    if not clean_acct:
        raise BillingError(401, "session_invalid", "Authenticated account required.")

    active_cfg = cfg or load_config_from_env()
    clean_store, clean_sku, clean_token, clean_order, clean_type = validate_verify_inputs(
        store=store,
        sku_id=sku_id,
        purchase_token=purchase_token,
        order_id=order_id,
        product_type=product_type,
        default_product_type=active_cfg.product_type,
    )

    now = _utc_now(now_utc)
    token_hash = hash_purchase_token(clean_token)
    sku_info = SKU_CATALOG[clean_sku]
    new_tier = str(sku_info["tier"])
    store_path = _get_entitlements_path()

    # Fast replay / idempotency check before making outbound call.
    with _store_lock:
        snapshot = _load_store_unlocked(store_path)
        existing_tok = snapshot["used_tokens"].get(token_hash)
        if isinstance(existing_tok, dict):
            prev_owner = str(existing_tok.get("acct_id") or "")
            if prev_owner and prev_owner != clean_acct:
                logger.warning("⚠️ [Billing] Replay attempt rejected acct=%s sku=%s", clean_acct[:8], clean_sku)
                raise BillingError(409, "token_already_used", "Purchase token is already bound to another account.")
            if prev_owner == clean_acct and clean_type == "consumable":
                prev_exp = existing_tok.get("expires_at")
                prev_tier = str(existing_tok.get("tier") or new_tier)
                prev_plan_tier = existing_tok.get("previous_tier")
                try:
                    prev_replaced_days = int(existing_tok.get("replaced_days") or 0)
                except (TypeError, ValueError):
                    prev_replaced_days = 0
                return VerificationResult(
                    verified=True,
                    status="already_processed",
                    acct_id=clean_acct,
                    store=clean_store,
                    sku_id=clean_sku,
                    tier=prev_tier,
                    expires_at=prev_exp,
                    auto_renewing=False,
                    should_consume=bool(existing_tok.get("should_consume", True)),
                    already_processed=True,
                    previous_tier=prev_plan_tier if isinstance(prev_plan_tier, str) else None,
                    replaced_days=prev_replaced_days,
                )

        active_tier, _ = _resolve_active_entitlement(snapshot["entitlements"].get(clean_acct), now)
        if active_tier is not None and TIER_RANK[new_tier] < TIER_RANK[active_tier]:
            raise BillingError(
                409,
                "lower_tier_active",
                f"Cannot purchase {new_tier} while {active_tier} is active.",
            )

    if not active_cfg.is_configured:
        raise BillingError(503, "billing_not_configured", "CafeBazaar server credentials are not configured.")

    getter = http_get or _default_http_get
    poster = http_post_form or _default_http_post_form
    auth_headers = _get_auth_headers(active_cfg, poster, now.timestamp())

    url = build_validation_url(
        package_name=active_cfg.package_name,
        sku_id=clean_sku,
        purchase_token=clean_token,
        product_type=clean_type,
    )
    try:
        status_code, body = getter(url, auth_headers, HTTP_TIMEOUT_SECONDS)
    except Exception as exc:
        logger.warning("⚠️ [Billing] CafeBazaar verify network error: %s", type(exc).__name__)
        raise BillingError(503, "store_unavailable", "Store verification temporarily unavailable.")

    if status_code in (401, 403):
        # Clear cached OAuth token so next retry refreshes cleanly.
        with _token_cache_lock:
            _cached_access_token_clear()
        logger.warning("⚠️ [Billing] CafeBazaar rejected server auth HTTP %s", status_code)
        raise BillingError(503, "store_unavailable", "Store verification authentication rejected.")
    if status_code == 404:
        raise BillingError(400, "purchase_not_found", "Purchase not found in CafeBazaar.")
    if status_code == 429 or status_code >= 500:
        logger.warning("⚠️ [Billing] CafeBazaar transient error HTTP %s", status_code)
        raise BillingError(503, "store_unavailable", "Store verification temporarily unavailable.")
    if status_code != 200:
        raise BillingError(400, "purchase_invalid", "Purchase could not be verified.")

    try:
        payload = json.loads(body)
        if not isinstance(payload, dict):
            raise ValueError("expected JSON object")
    except ValueError:
        raise BillingError(502, "invalid_store_response", "Invalid JSON returned by CafeBazaar.")

    with _store_lock:
        data = _load_store_unlocked(store_path)
        existing_tok = data["used_tokens"].get(token_hash)
        if isinstance(existing_tok, dict):
            prev_owner = str(existing_tok.get("acct_id") or "")
            if prev_owner and prev_owner != clean_acct:
                raise BillingError(409, "token_already_used", "Purchase token is already bound to another account.")
            if prev_owner == clean_acct and clean_type == "consumable":
                prev_plan_tier = existing_tok.get("previous_tier")
                try:
                    prev_replaced_days = int(existing_tok.get("replaced_days") or 0)
                except (TypeError, ValueError):
                    prev_replaced_days = 0
                return VerificationResult(
                    verified=True,
                    status="already_processed",
                    acct_id=clean_acct,
                    store=clean_store,
                    sku_id=clean_sku,
                    tier=str(existing_tok.get("tier") or new_tier),
                    expires_at=existing_tok.get("expires_at"),
                    auto_renewing=False,
                    should_consume=bool(existing_tok.get("should_consume", True)),
                    already_processed=True,
                    previous_tier=prev_plan_tier if isinstance(prev_plan_tier, str) else None,
                    replaced_days=prev_replaced_days,
                )

        existing_ent = data["entitlements"].get(clean_acct)
        active_tier, active_exp = _resolve_active_entitlement(existing_ent, now)
        if active_tier is not None and TIER_RANK[new_tier] < TIER_RANK[active_tier]:
            raise BillingError(
                409,
                "lower_tier_active",
                f"Cannot purchase {new_tier} while {active_tier} is active.",
            )

        if active_tier is not None:
            previous_tier: Optional[str] = active_tier
            if TIER_RANK[new_tier] > TIER_RANK[active_tier] and active_exp is not None:
                replaced_days = _remaining_days(active_exp, now)
            else:
                replaced_days = 0
        else:
            previous_tier = None
            replaced_days = 0

        if clean_type == "subscription":
            expires_at, auto_renewing, should_consume = _parse_subscription_response(payload, now)
        else:
            same_tier_exp = active_exp if (active_tier == new_tier) else None
            expires_at, auto_renewing, should_consume = _parse_consumable_response(
                payload, sku_info, same_tier_exp, now
            )

        tier = new_tier
        expires_iso = _format_utc(expires_at)
        now_iso = _format_utc(now)

        data["used_tokens"][token_hash] = {
            "acct_id": clean_acct,
            "store": clean_store,
            "sku_id": clean_sku,
            "tier": tier,
            "product_type": clean_type,
            "order_id": clean_order or None,
            "verified_at": now_iso,
            "expires_at": expires_iso,
            "should_consume": should_consume,
            "previous_tier": previous_tier,
            "replaced_days": replaced_days,
        }
        data["entitlements"][clean_acct] = {
            "tier": tier,
            "source": clean_store,
            "sku_id": clean_sku,
            "product_type": clean_type,
            "token_hash": token_hash,
            "expires_at": expires_iso,
            "auto_renewing": auto_renewing,
            "updated_at": now_iso,
        }
        _save_store_atomic_unlocked(store_path, data)

    logger.info(
        "ℹ️ [Billing] Verified acct=%s store=%s sku=%s tier=%s exp=%s",
        clean_acct[:8],
        clean_store,
        clean_sku,
        tier,
        expires_iso,
    )
    return VerificationResult(
        verified=True,
        status="ok",
        acct_id=clean_acct,
        store=clean_store,
        sku_id=clean_sku,
        tier=tier,
        expires_at=expires_iso,
        auto_renewing=auto_renewing,
        should_consume=should_consume,
        already_processed=False,
        previous_tier=previous_tier,
        replaced_days=replaced_days,
    )


def _cached_access_token_clear() -> None:
    global _cached_access_token, _cached_access_token_expiry
    _cached_access_token = None
    _cached_access_token_expiry = 0.0


def get_entitlement(acct_id: str, now_utc: Optional[datetime] = None) -> Dict[str, Any]:
    clean_acct = (acct_id or "").strip()
    now = _utc_now(now_utc)
    store_path = _get_entitlements_path()

    with _store_lock:
        data = _load_store_unlocked(store_path)
        record = data["entitlements"].get(clean_acct)

    if not isinstance(record, dict):
        return {
            "acct_id": clean_acct,
            "tier": "free",
            "raw_tier": "free",
            "source": None,
            "sku_id": None,
            "expires_at": None,
            "expired": False,
            "auto_renewing": False,
        }

    raw_tier = str(record.get("tier") or "free").strip().lower()
    if raw_tier not in ("free", "plus", "premium"):
        raw_tier = "free"
    expires_raw = record.get("expires_at")
    expires_dt = _parse_utc(expires_raw)
    expired = bool(raw_tier != "free" and expires_dt is not None and now > expires_dt)
    effective_tier = "free" if expired else raw_tier

    return {
        "acct_id": clean_acct,
        "tier": effective_tier,
        "raw_tier": raw_tier,
        "source": record.get("source"),
        "sku_id": record.get("sku_id"),
        "expires_at": expires_raw,
        "expired": expired,
        "auto_renewing": bool(record.get("auto_renewing", False)) and not expired,
    }
