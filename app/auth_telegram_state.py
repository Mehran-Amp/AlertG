"""Phase AC3a: Atomic persistence for Telegram deep-link login nonces.

Stores `<DATA_DIR>/telegram_login.json` with atomic temp-file + fsync + os.replace writes.
Security invariants:
- `poll_secret` is NEVER persisted or logged; only its SHA-256 hex digest is stored.
- `poll_secret` verification uses constant-time `hmac.compare_digest`.
- Confirmed nonces are strictly single-use (transitioning `confirmed -> used` on first poll).
"""

from __future__ import annotations

import asyncio
import hashlib
import hmac
import json
import logging
import os
import secrets
import threading
import time
import weakref
from typing import Any, Callable, Dict, Optional, Tuple, Union

import app.config as config

logger = logging.getLogger("anipricealert.auth_telegram")

DEFAULT_NONCE_TTL_SECONDS = 600
_MAX_NONCE_LEN = 64

_file_lock = threading.RLock()
_loop_locks: "weakref.WeakKeyDictionary[asyncio.AbstractEventLoop, asyncio.Lock]" = weakref.WeakKeyDictionary()
_loaded_path: Optional[str] = None
_cache: Dict[str, Dict[str, Any]] = {}

# Injectable clock for deterministic tests.
_now_fn: Callable[[], float] = time.time


def _now() -> int:
    return int(_now_fn())


def _get_async_lock() -> asyncio.Lock:
    loop = asyncio.get_running_loop()
    with _file_lock:
        lock = _loop_locks.get(loop)
        if lock is None:
            lock = asyncio.Lock()
            _loop_locks[loop] = lock
        return lock


def hash_secret(raw: str) -> str:
    return hashlib.sha256(str(raw).strip().encode("utf-8")).hexdigest()


def get_telegram_login_file_path() -> str:
    data_dir = getattr(config, "DATA_DIR", ".") or "."
    if data_dir == ".":
        return "telegram_login.json"
    return os.path.join(data_dir, "telegram_login.json")


def _read_from_disk_locked(path: str) -> Dict[str, Dict[str, Any]]:
    if not os.path.exists(path):
        return {}
    try:
        with open(path, "r", encoding="utf-8") as f:
            content = f.read()
        if not content.strip():
            return {}
        raw = json.loads(content)
        if not isinstance(raw, dict):
            return {}
        nonces_raw = raw.get("nonces", raw)
        if not isinstance(nonces_raw, dict):
            return {}
        cleaned: Dict[str, Dict[str, Any]] = {}
        for nonce, rec in nonces_raw.items():
            if (
                isinstance(nonce, str)
                and nonce.strip()
                and isinstance(rec, dict)
                and isinstance(rec.get("poll_secret_hash"), str)
                and len(rec["poll_secret_hash"]) == 64
            ):
                state_val = str(rec.get("state") or "pending").strip().lower()
                if state_val not in ("pending", "confirmed", "used"):
                    state_val = "pending"
                cleaned[nonce.strip()] = {
                    "poll_secret_hash": rec["poll_secret_hash"],
                    "created_at": int(rec.get("created_at", 0) or 0),
                    "expires_at": int(rec.get("expires_at", 0) or 0),
                    "state": state_val,
                    "telegram_user_id": (
                        str(rec["telegram_user_id"]).strip()
                        if rec.get("telegram_user_id") is not None
                        else None
                    ),
                    "username": (
                        str(rec["username"]).strip()
                        if rec.get("username") is not None and str(rec["username"]).strip()
                        else None
                    ),
                }
        return cleaned
    except Exception as exc:
        logger.warning("Could not read %s (%s); keeping .bak copy", path, type(exc).__name__)
        try:
            os.replace(path, f"{path}.bak")
        except Exception:
            pass
        return {}


def _ensure_loaded_locked() -> Dict[str, Dict[str, Any]]:
    global _loaded_path, _cache
    path = get_telegram_login_file_path()
    if _loaded_path != path:
        _cache = _read_from_disk_locked(path)
        _loaded_path = path
    return _cache


def _prune_expired_locked(nonces: Dict[str, Dict[str, Any]], now: int) -> None:
    expired = [k for k, v in nonces.items() if int(v.get("expires_at", 0) or 0) <= now]
    for k in expired:
        nonces.pop(k, None)


def _save_to_disk_locked(path: str, nonces: Dict[str, Dict[str, Any]], now: int) -> None:
    _prune_expired_locked(nonces, now)
    parent = os.path.dirname(path)
    if parent:
        os.makedirs(parent, exist_ok=True)
    payload = json.dumps({"version": 1, "nonces": nonces}, ensure_ascii=False, indent=2)
    tmp_path = f"{path}.tmp.{os.getpid()}.{threading.get_ident()}"
    try:
        with open(tmp_path, "w", encoding="utf-8") as f:
            f.write(payload)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp_path, path)
    except Exception:
        try:
            if os.path.exists(tmp_path):
                os.remove(tmp_path)
        except Exception:
            pass
        raise


async def create_nonce(ttl_seconds: int = DEFAULT_NONCE_TTL_SECONDS) -> Tuple[str, str]:
    """Creates a one-time Telegram login nonce and polling secret."""
    ttl = max(30, int(ttl_seconds))
    async with _get_async_lock():
        with _file_lock:
            nonces = _ensure_loaded_locked()
            now = _now()
            _prune_expired_locked(nonces, now)

            nonce = ""
            for _ in range(16):
                candidate = secrets.token_urlsafe(9)
                if candidate not in nonces:
                    nonce = candidate
                    break
            if not nonce:
                raise RuntimeError("Failed to generate unique Telegram login nonce")

            poll_secret = secrets.token_urlsafe(24)
            nonces[nonce] = {
                "poll_secret_hash": hash_secret(poll_secret),
                "created_at": now,
                "expires_at": now + ttl,
                "state": "pending",
                "telegram_user_id": None,
                "username": None,
            }
            _save_to_disk_locked(get_telegram_login_file_path(), nonces, now=now)
            return nonce, poll_secret


async def confirm_nonce(
    nonce: str,
    tg_user_id: Union[int, str],
    username: Optional[str] = None,
) -> bool:
    """Confirms a pending nonce from the Telegram bot (private chat only)."""
    clean_nonce = str(nonce or "").strip()
    clean_uid = str(tg_user_id or "").strip()
    if not clean_nonce or len(clean_nonce) > _MAX_NONCE_LEN or not clean_uid:
        return False
    clean_uname = str(username).strip().lstrip("@") if username is not None else None
    if clean_uname == "":
        clean_uname = None

    async with _get_async_lock():
        with _file_lock:
            nonces = _ensure_loaded_locked()
            now = _now()
            _prune_expired_locked(nonces, now)
            rec = nonces.get(clean_nonce)
            if not rec or rec.get("state") != "pending" or int(rec.get("expires_at", 0) or 0) <= now:
                return False

            rec["state"] = "confirmed"
            rec["telegram_user_id"] = clean_uid
            rec["username"] = clean_uname
            _save_to_disk_locked(get_telegram_login_file_path(), nonces, now=now)
            return True


async def consume_nonce_for_poll(
    nonce: str,
    poll_secret: str,
) -> Tuple[str, Optional[str], Optional[str]]:
    """Checks or consumes a login nonce using constant-time `poll_secret` comparison.

    Returns `(status, telegram_user_id, username)` where `status` is one of:
    - `"pending"`
    - `"confirmed"` (transitions nonce to `"used"` atomically)
    - `"invalid"` (missing, expired, bad secret, or already used)
    """
    clean_nonce = str(nonce or "").strip()
    clean_secret = str(poll_secret or "").strip()
    if not clean_nonce or not clean_secret or len(clean_nonce) > _MAX_NONCE_LEN:
        return "invalid", None, None

    cand_hash = hash_secret(clean_secret)

    async with _get_async_lock():
        with _file_lock:
            nonces = _ensure_loaded_locked()
            now = _now()
            rec = nonces.get(clean_nonce)
            if not rec:
                return "invalid", None, None

            stored_hash = str(rec.get("poll_secret_hash") or "")
            secret_ok = hmac.compare_digest(cand_hash.encode("utf-8"), stored_hash.encode("utf-8"))
            if not secret_ok:
                return "invalid", None, None

            if int(rec.get("expires_at", 0) or 0) <= now:
                nonces.pop(clean_nonce, None)
                _save_to_disk_locked(get_telegram_login_file_path(), nonces, now=now)
                return "invalid", None, None

            state = rec.get("state")
            if state == "pending":
                return "pending", None, None
            if state == "confirmed":
                tg_uid = rec.get("telegram_user_id")
                tg_uname = rec.get("username")
                if not tg_uid:
                    return "invalid", None, None
                rec["state"] = "used"
                _save_to_disk_locked(get_telegram_login_file_path(), nonces, now=now)
                return "confirmed", tg_uid, tg_uname

            return "invalid", None, None


def reset_cache_for_testing() -> None:
    global _loaded_path, _cache
    with _file_lock:
        _loaded_path = None
        _cache = {}
