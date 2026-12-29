"""Server-side editable subscription plan entitlements configuration (no FastAPI dependency).

Allows operators to adjust plan limits and feature toggles (e.g., changing Plus from
25 to 30 active alerts) without releasing an app update:
- Edit `plans_config.json` directly on disk (auto-reloaded on file mtime/size change), OR
- Call `PUT /api/billing/plans` with `X-Admin-Key`.

All values are strictly validated and clamped to safe bounds; invalid edits fall back
to the last known valid configuration or built-in defaults without crashing.
"""

from __future__ import annotations

import copy
import json
import logging
import os
import threading
from datetime import datetime, timezone
from typing import Any, Dict, Optional, Tuple

import app.config as _app_config

logger = logging.getLogger("anipricealert.plans_config")

VALID_TIERS = ("free", "plus", "premium")

# Canonical defaults matching lib/features/subscription/models/subscription_tier.dart.
DEFAULT_PLANS: Dict[str, Dict[str, Any]] = {
    "free": {
        "max_active_alerts": 5,
        "all_markets_access": True,
        "allow_price_threshold": True,
        "allow_percent_change": True,
        "allow_absolute_change": True,
        "allow_two_way_oco": True,
        "allow_dual_active_channel": False,
        "allow_bourse_queue_alerts": False,
        "allow_volume_alerts": False,
        "allow_macro_alerts": False,
        "allow_recurring": False,
        "min_crypto_interval_seconds": 300,
        "min_non_crypto_interval_seconds": 900,
        "allow_custom_ringtone": False,
        "allow_dual_ringtone": False,
        "allow_tts_voice": False,
        "allow_sos_flash": False,
        "allow_telegram_alerts": True,
        "max_telegram_alerts": 2,
        "allow_telegram_fcm_fallback": False,
        "allow_event_card_share": True,
        "max_event_reminders": 0,
        "allow_home_widget": False,
        "all_themes_access": False,
    },
    "plus": {
        "max_active_alerts": 25,
        "all_markets_access": True,
        "allow_price_threshold": True,
        "allow_percent_change": True,
        "allow_absolute_change": True,
        "allow_two_way_oco": True,
        "allow_dual_active_channel": False,
        "allow_bourse_queue_alerts": False,
        "allow_volume_alerts": False,
        "allow_macro_alerts": False,
        "allow_recurring": True,
        "min_crypto_interval_seconds": 30,
        "min_non_crypto_interval_seconds": 180,
        "allow_custom_ringtone": True,
        "allow_dual_ringtone": True,
        "allow_tts_voice": False,
        "allow_sos_flash": False,
        "allow_telegram_alerts": True,
        "max_telegram_alerts": None,  # null = unlimited
        "allow_telegram_fcm_fallback": False,
        "allow_event_card_share": True,
        "max_event_reminders": 3,
        "allow_home_widget": True,
        "all_themes_access": True,
    },
    "premium": {
        "max_active_alerts": 50,
        "all_markets_access": True,
        "allow_price_threshold": True,
        "allow_percent_change": True,
        "allow_absolute_change": True,
        "allow_two_way_oco": True,
        "allow_dual_active_channel": True,
        "allow_bourse_queue_alerts": True,
        "allow_volume_alerts": True,
        "allow_macro_alerts": True,
        "allow_recurring": True,
        "min_crypto_interval_seconds": 2,
        "min_non_crypto_interval_seconds": 180,
        "allow_custom_ringtone": True,
        "allow_dual_ringtone": True,
        "allow_tts_voice": True,
        "allow_sos_flash": True,
        "allow_telegram_alerts": True,
        "max_telegram_alerts": None,  # null = unlimited
        "allow_telegram_fcm_fallback": True,
        "allow_event_card_share": True,
        "max_event_reminders": None,  # null = unlimited
        "allow_home_widget": True,
        "all_themes_access": True,
    },
}

_INT_BOUNDS: Dict[str, Tuple[int, int]] = {
    "max_active_alerts": (1, 500),
    "min_crypto_interval_seconds": (1, 86400),
    "min_non_crypto_interval_seconds": (60, 86400),
}

_BOOL_KEYS = frozenset(
    k for k, v in DEFAULT_PLANS["free"].items() if isinstance(v, bool)
)

# Test override hook (keep None in production to follow app.config.DATA_DIR dynamically).
PLANS_CONFIG_FILE: Optional[str] = None

_lock = threading.Lock()
_cached_path: Optional[str] = None
_cached_sig: Optional[Tuple[int, int]] = None
_cached_config: Optional[Dict[str, Any]] = None


class PlanConfigError(Exception):
    """Validation error for admin plan config updates."""

    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


def _get_config_path() -> str:
    if PLANS_CONFIG_FILE is not None:
        return PLANS_CONFIG_FILE
    data_dir = getattr(_app_config, "DATA_DIR", ".") or "."
    if data_dir == ".":
        return "plans_config.json"
    return os.path.join(data_dir, "plans_config.json")


def _utc_iso() -> str:
    return datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")


def default_plans_config() -> Dict[str, Any]:
    return {
        "schema_version": 1,
        "version": 1,
        "updated_at": None,
        "plans": copy.deepcopy(DEFAULT_PLANS),
    }


def _validate_int(key: str, raw: Any, lo: int, hi: int) -> int:
    if isinstance(raw, bool) or not isinstance(raw, int):
        raise PlanConfigError("invalid_field", f"{key} must be an integer between {lo} and {hi}.")
    if raw < lo or raw > hi:
        raise PlanConfigError("out_of_range", f"{key} must be between {lo} and {hi}.")
    return raw


def validate_tier_patch(tier: str, patch: Any, base: Dict[str, Any]) -> Dict[str, Any]:
    if not isinstance(patch, dict):
        raise PlanConfigError("invalid_tier", f"Plan '{tier}' must be an object.")
    merged = copy.deepcopy(base)
    for key, val in patch.items():
        if key in _INT_BOUNDS:
            lo, hi = _INT_BOUNDS[key]
            merged[key] = _validate_int(f"{tier}.{key}", val, lo, hi)
        elif key == "max_event_reminders":
            if val is None:
                merged[key] = None
            else:
                merged[key] = _validate_int(f"{tier}.{key}", val, 0, 1000)
        elif key == "max_telegram_alerts":
            if val is None:
                merged[key] = None
            else:
                merged[key] = _validate_int(f"{tier}.{key}", val, 0, 500)
        elif key in _BOOL_KEYS:
            if not isinstance(val, bool):
                raise PlanConfigError("invalid_field", f"{tier}.{key} must be a boolean.")
            merged[key] = val
        else:
            raise PlanConfigError("unknown_field", f"Unknown field '{key}' in plan '{tier}'.")
    return merged


def _normalize_loaded_config(raw: Any) -> Dict[str, Any]:
    if not isinstance(raw, dict):
        raise PlanConfigError("invalid_config", "Config root must be an object.")
    raw_plans = raw.get("plans")
    if not isinstance(raw_plans, dict):
        raise PlanConfigError("invalid_config", "'plans' must be an object.")

    merged_plans = copy.deepcopy(DEFAULT_PLANS)
    for tier, patch in raw_plans.items():
        clean_tier = str(tier).strip().lower()
        if clean_tier not in VALID_TIERS:
            continue
        merged_plans[clean_tier] = validate_tier_patch(clean_tier, patch, merged_plans[clean_tier])

    raw_version = raw.get("version", 1)
    version = raw_version if (not isinstance(raw_version, bool) and isinstance(raw_version, int) and raw_version >= 1) else 1
    updated_at = raw.get("updated_at")
    clean_updated = str(updated_at).strip() if isinstance(updated_at, str) and updated_at.strip() else None

    return {
        "schema_version": 1,
        "version": version,
        "updated_at": clean_updated,
        "plans": merged_plans,
    }


def _save_atomic_unlocked(path: str, data: Dict[str, Any]) -> None:
    parent = os.path.dirname(path)
    if parent:
        os.makedirs(parent, exist_ok=True)
    tmp = f"{path}.tmp"
    payload = json.dumps(data, ensure_ascii=False, indent=2, sort_keys=True)
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(payload)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, path)


def _file_signature(path: str) -> Optional[Tuple[int, int]]:
    try:
        st = os.stat(path)
        return (int(st.st_mtime_ns), int(st.st_size))
    except OSError:
        return None


def reset_plans_config_cache_for_testing() -> None:
    global _cached_path, _cached_sig, _cached_config
    with _lock:
        _cached_path = None
        _cached_sig = None
        _cached_config = None


def get_plans_config() -> Dict[str, Any]:
    """Returns validated plan configuration, auto-reloading if `plans_config.json` changes on disk."""
    global _cached_path, _cached_sig, _cached_config
    path = _get_config_path()

    with _lock:
        sig = _file_signature(path)
        if sig is None:
            # File absent: return defaults (and reset cache if path changed).
            if _cached_path != path or _cached_sig is not None or _cached_config is None:
                _cached_path = path
                _cached_sig = None
                _cached_config = default_plans_config()
            return copy.deepcopy(_cached_config)

        if _cached_path == path and _cached_sig == sig and _cached_config is not None:
            return copy.deepcopy(_cached_config)

        try:
            with open(path, "r", encoding="utf-8") as f:
                raw = json.load(f)
            normalized = _normalize_loaded_config(raw)
            _cached_path = path
            _cached_sig = sig
            _cached_config = normalized
            return copy.deepcopy(normalized)
        except Exception as exc:
            logger.warning("⚠️ [PlansConfig] Invalid %s (%s); keeping previous valid config", path, exc)
            if _cached_path == path and _cached_config is not None:
                _cached_sig = sig
                return copy.deepcopy(_cached_config)
            fallback = default_plans_config()
            _cached_path = path
            _cached_sig = sig
            _cached_config = fallback
            return copy.deepcopy(fallback)


def update_plans_config(plans_patch: Any) -> Dict[str, Any]:
    """Validates a partial `{"free": {...}, "plus": {...}, "premium": {...}}` patch and saves atomically."""
    global _cached_path, _cached_sig, _cached_config
    if not isinstance(plans_patch, dict) or not plans_patch:
        raise PlanConfigError("invalid_patch", "'plans' must be a non-empty object.")

    unknown_tiers = [str(k) for k in plans_patch.keys() if str(k).strip().lower() not in VALID_TIERS]
    if unknown_tiers:
        raise PlanConfigError("unknown_tier", f"Unknown plan tier(s): {', '.join(unknown_tiers)}.")

    path = _get_config_path()
    with _lock:
        if os.path.exists(path):
            try:
                with open(path, "r", encoding="utf-8") as f:
                    current = _normalize_loaded_config(json.load(f))
            except Exception:
                current = copy.deepcopy(_cached_config) if (_cached_path == path and _cached_config) else default_plans_config()
        else:
            current = default_plans_config()

        next_plans = copy.deepcopy(current["plans"])
        for raw_tier, patch in plans_patch.items():
            tier = str(raw_tier).strip().lower()
            next_plans[tier] = validate_tier_patch(tier, patch, next_plans[tier])

        next_cfg = {
            "schema_version": 1,
            "version": int(current.get("version", 1)) + 1,
            "updated_at": _utc_iso(),
            "plans": next_plans,
        }
        _save_atomic_unlocked(path, next_cfg)
        _cached_path = path
        _cached_sig = _file_signature(path)
        _cached_config = next_cfg
        return copy.deepcopy(next_cfg)
