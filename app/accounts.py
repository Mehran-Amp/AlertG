"""Phase AC1: Atomic JSON store for accounts, federated identities, and hashed sessions.

Persists to `<DATA_DIR>/accounts.json` using temp-file + fsync + os.replace writes.
Security invariants:
- Account IDs are random internal identifiers (`acct_<uuid4hex>`), never emails/chat IDs.
- Session tokens are 32-byte `secrets.token_urlsafe(32)` values; ONLY SHA-256 hashes are stored.
- Token lookup uses constant-time `hmac.compare_digest`.
- Raw tokens and raw FCM tokens are NEVER written to disk or logged.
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
import uuid
import weakref
from typing import Any, Callable, Dict, List, Optional, Tuple

import app.config as config

logger = logging.getLogger("anipricealert.accounts")

ALLOWED_PROVIDERS = frozenset({"google", "telegram", "apple"})
DEFAULT_SESSION_TTL_DAYS = 180
SESSION_TOUCH_INTERVAL_SECONDS = 3600
_MAX_SUBJECT_LEN = 256
_MAX_EMAIL_LEN = 320
_MAX_USERNAME_LEN = 128

_file_lock = threading.RLock()
_loop_locks: "weakref.WeakKeyDictionary[asyncio.AbstractEventLoop, asyncio.Lock]" = weakref.WeakKeyDictionary()
_loaded_path: Optional[str] = None
_cache: Dict[str, Any] = {
    "version": 1,
    "accounts": {},
    "identities": {},
    "sessions": {},
}

# Injectable clock for deterministic tests.
_now_fn: Callable[[], float] = time.time


class AccountError(Exception):
    """Base exception for account storage operations."""


class IdentityAlreadyLinked(AccountError):
    """Raised when attempting to link an identity already attached to a different account."""


class LastIdentityError(AccountError):
    """Raised when attempting to unlink the only remaining login identity on an account."""


class AccountNotFoundError(AccountError):
    """Raised when referencing a non-existent or deleted account."""


def _empty_store() -> Dict[str, Any]:
    return {
        "version": 1,
        "accounts": {},
        "identities": {},
        "sessions": {},
    }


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


def hash_token(raw_token: str) -> str:
    """Returns the hex SHA-256 digest of a stripped secret token."""
    return hashlib.sha256(str(raw_token).strip().encode("utf-8")).hexdigest()


def new_account_id() -> str:
    """Generates a random opaque internal account ID (`acct_<uuid4hex>`)."""
    return f"acct_{uuid.uuid4().hex}"


def get_accounts_file_path() -> str:
    """Resolves `<DATA_DIR>/accounts.json` dynamically from `app.config.DATA_DIR`."""
    data_dir = getattr(config, "DATA_DIR", ".") or "."
    if data_dir == ".":
        return "accounts.json"
    return os.path.join(data_dir, "accounts.json")


def _normalize_provider(provider: str) -> str:
    clean = str(provider or "").strip().lower()
    if clean not in ALLOWED_PROVIDERS:
        raise ValueError(f"Unsupported identity provider: {clean!r}")
    return clean


def _normalize_subject(subject: str) -> str:
    clean = str(subject or "").strip()
    if not clean or len(clean) > _MAX_SUBJECT_LEN:
        raise ValueError("Identity subject must be a non-empty string.")
    return clean


def _normalize_email(email: Optional[str]) -> Optional[str]:
    if email is None:
        return None
    clean = str(email).strip().lower()
    if not clean:
        return None
    return clean[:_MAX_EMAIL_LEN]


def _normalize_username(username: Optional[str]) -> Optional[str]:
    if username is None:
        return None
    clean = str(username).strip()
    if not clean:
        return None
    return clean[:_MAX_USERNAME_LEN]


def _identity_key(provider: str, subject: str) -> str:
    return f"{provider}:{subject}"


def _read_from_disk_locked(path: str) -> Dict[str, Any]:
    if not os.path.exists(path):
        return _empty_store()
    try:
        with open(path, "r", encoding="utf-8") as f:
            content = f.read()
        if not content.strip():
            raise ValueError("Empty accounts file")
        raw = json.loads(content)
        if not isinstance(raw, dict):
            raise ValueError("Root JSON value must be an object")

        store = _empty_store()
        store["version"] = int(raw.get("version", 1) or 1)

        raw_accounts = raw.get("accounts")
        if isinstance(raw_accounts, dict):
            for acct_id, info in raw_accounts.items():
                if isinstance(acct_id, str) and acct_id.strip() and isinstance(info, dict):
                    store["accounts"][acct_id.strip()] = {
                        "created_at": int(info.get("created_at", 0) or 0),
                        "deleted": bool(info.get("deleted", False)),
                        **({"deleted_at": int(info["deleted_at"])} if info.get("deleted_at") is not None else {}),
                    }

        raw_identities = raw.get("identities")
        if isinstance(raw_identities, dict):
            for key, info in raw_identities.items():
                if (
                    isinstance(key, str)
                    and ":" in key
                    and isinstance(info, dict)
                    and isinstance(info.get("acct_id"), str)
                    and info["acct_id"].strip()
                ):
                    prov, subj = key.split(":", 1)
                    prov_clean = prov.strip().lower()
                    subj_clean = subj.strip()
                    if prov_clean in ALLOWED_PROVIDERS and subj_clean:
                        store["identities"][_identity_key(prov_clean, subj_clean)] = {
                            "acct_id": info["acct_id"].strip(),
                            "email": _normalize_email(info.get("email")),
                            "username": _normalize_username(info.get("username")),
                            "linked_at": int(info.get("linked_at", 0) or 0),
                        }

        raw_sessions = raw.get("sessions")
        if isinstance(raw_sessions, dict):
            for tok_hash, info in raw_sessions.items():
                if (
                    isinstance(tok_hash, str)
                    and len(tok_hash) == 64
                    and isinstance(info, dict)
                    and isinstance(info.get("acct_id"), str)
                    and info["acct_id"].strip()
                ):
                    store["sessions"][tok_hash] = {
                        "acct_id": info["acct_id"].strip(),
                        "created_at": int(info.get("created_at", 0) or 0),
                        "last_used": int(info.get("last_used", 0) or 0),
                        "expires_at": int(info.get("expires_at", 0) or 0),
                        "fcm_hash": (
                            info["fcm_hash"].strip()
                            if isinstance(info.get("fcm_hash"), str) and len(info["fcm_hash"].strip()) == 64
                            else None
                        ),
                    }
        return store
    except Exception as exc:
        logger.warning("Could not read %s (%s); moving aside to .bak", path, type(exc).__name__)
        try:
            os.replace(path, f"{path}.bak")
        except Exception:
            pass
        return _empty_store()


def _ensure_loaded_locked() -> Dict[str, Any]:
    global _loaded_path, _cache
    path = get_accounts_file_path()
    if _loaded_path != path:
        _cache = _read_from_disk_locked(path)
        _loaded_path = path
    return _cache


def _prune_expired_sessions_locked(store: Dict[str, Any], now: int) -> int:
    sessions = store.get("sessions", {})
    expired = [
        h for h, info in sessions.items()
        if int(info.get("expires_at", 0) or 0) <= now
    ]
    for h in expired:
        sessions.pop(h, None)
    return len(expired)


def _save_to_disk_locked(path: str, store: Dict[str, Any], now: Optional[int] = None) -> None:
    _prune_expired_sessions_locked(store, now if now is not None else _now())
    parent = os.path.dirname(path)
    if parent:
        os.makedirs(parent, exist_ok=True)
    payload = json.dumps(store, ensure_ascii=False, indent=2)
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


def _is_account_active_locked(store: Dict[str, Any], acct_id: str) -> bool:
    rec = store["accounts"].get(acct_id)
    return bool(rec) and not bool(rec.get("deleted", False))


async def get_or_create_account_for_identity(
    provider: str,
    subject: str,
    email: Optional[str] = None,
    username: Optional[str] = None,
) -> Tuple[str, bool]:
    """Finds an active account for `(provider, subject)` or creates a new one atomically."""
    clean_prov = _normalize_provider(provider)
    clean_subj = _normalize_subject(subject)
    clean_email = _normalize_email(email)
    clean_user = _normalize_username(username)
    key = _identity_key(clean_prov, clean_subj)

    async with _get_async_lock():
        with _file_lock:
            store = _ensure_loaded_locked()
            now = _now()
            existing = store["identities"].get(key)
            if existing:
                acct_id = existing.get("acct_id", "")
                if _is_account_active_locked(store, acct_id):
                    changed = False
                    if clean_email is not None and existing.get("email") != clean_email:
                        existing["email"] = clean_email
                        changed = True
                    if clean_user is not None and existing.get("username") != clean_user:
                        existing["username"] = clean_user
                        changed = True
                    if changed:
                        _save_to_disk_locked(get_accounts_file_path(), store, now=now)
                    return acct_id, False

            acct_id = new_account_id()
            store["accounts"][acct_id] = {
                "created_at": now,
                "deleted": False,
            }
            store["identities"][key] = {
                "acct_id": acct_id,
                "email": clean_email,
                "username": clean_user,
                "linked_at": now,
            }
            _save_to_disk_locked(get_accounts_file_path(), store, now=now)
            logger.info("[Accounts] Created %s via provider=%s", acct_id, clean_prov)
            return acct_id, True


async def link_identity(
    acct_id: str,
    provider: str,
    subject: str,
    email: Optional[str] = None,
    username: Optional[str] = None,
) -> Dict[str, Any]:
    """Explicitly attaches `(provider, subject)` to `acct_id`.

    Raises `IdentityAlreadyLinked` if linked to a different active account.
    Idempotent if already linked to `acct_id`.
    """
    clean_acct = str(acct_id or "").strip()
    clean_prov = _normalize_provider(provider)
    clean_subj = _normalize_subject(subject)
    clean_email = _normalize_email(email)
    clean_user = _normalize_username(username)
    key = _identity_key(clean_prov, clean_subj)

    async with _get_async_lock():
        with _file_lock:
            store = _ensure_loaded_locked()
            if not _is_account_active_locked(store, clean_acct):
                raise AccountNotFoundError(f"Account not found: {clean_acct}")

            now = _now()
            existing = store["identities"].get(key)
            if existing:
                owner_acct = existing.get("acct_id", "")
                if owner_acct != clean_acct and _is_account_active_locked(store, owner_acct):
                    raise IdentityAlreadyLinked(
                        f"Identity {clean_prov} is already linked to another account."
                    )
                if owner_acct == clean_acct:
                    changed = False
                    if clean_email is not None and existing.get("email") != clean_email:
                        existing["email"] = clean_email
                        changed = True
                    if clean_user is not None and existing.get("username") != clean_user:
                        existing["username"] = clean_user
                        changed = True
                    if changed:
                        _save_to_disk_locked(get_accounts_file_path(), store, now=now)
                    return {
                        "provider": clean_prov,
                        "subject": clean_subj,
                        "acct_id": clean_acct,
                        "email": existing.get("email"),
                        "username": existing.get("username"),
                        "linked_at": existing.get("linked_at"),
                    }

            record = {
                "acct_id": clean_acct,
                "email": clean_email,
                "username": clean_user,
                "linked_at": now,
            }
            store["identities"][key] = record
            _save_to_disk_locked(get_accounts_file_path(), store, now=now)
            logger.info("[Accounts] Linked provider=%s to %s", clean_prov, clean_acct)
            return {
                "provider": clean_prov,
                "subject": clean_subj,
                **record,
            }


async def unlink_identity(acct_id: str, provider: str) -> bool:
    """Removes `provider` from `acct_id`, refusing if it is the last login identity."""
    clean_acct = str(acct_id or "").strip()
    clean_prov = _normalize_provider(provider)

    async with _get_async_lock():
        with _file_lock:
            store = _ensure_loaded_locked()
            if not _is_account_active_locked(store, clean_acct):
                raise AccountNotFoundError(f"Account not found: {clean_acct}")

            acct_keys = [
                k for k, v in store["identities"].items()
                if v.get("acct_id") == clean_acct
            ]
            matching_keys = [k for k in acct_keys if k.startswith(f"{clean_prov}:")]
            if not matching_keys:
                return False
            if len(acct_keys) - len(matching_keys) < 1:
                raise LastIdentityError("Cannot unlink the last login identity of an account.")

            for k in matching_keys:
                store["identities"].pop(k, None)
            _save_to_disk_locked(get_accounts_file_path(), store)
            logger.info("[Accounts] Unlinked provider=%s from %s", clean_prov, clean_acct)
            return True


async def list_identities(acct_id: str) -> List[Dict[str, Any]]:
    """Lists all login identities attached to an active `acct_id`."""
    clean_acct = str(acct_id or "").strip()
    if not clean_acct:
        return []

    async with _get_async_lock():
        with _file_lock:
            store = _ensure_loaded_locked()
            if not _is_account_active_locked(store, clean_acct):
                return []
            items: List[Dict[str, Any]] = []
            for key, info in store["identities"].items():
                if info.get("acct_id") == clean_acct and ":" in key:
                    prov, subj = key.split(":", 1)
                    items.append({
                        "provider": prov,
                        "subject": subj,
                        "acct_id": clean_acct,
                        "email": info.get("email"),
                        "username": info.get("username"),
                        "linked_at": info.get("linked_at", 0),
                    })
            items.sort(key=lambda x: (int(x.get("linked_at", 0) or 0), x["provider"]))
            return items


async def get_account(acct_id: str) -> Optional[Dict[str, Any]]:
    """Returns active account metadata or None if missing/deleted."""
    clean_acct = str(acct_id or "").strip()
    if not clean_acct:
        return None
    async with _get_async_lock():
        with _file_lock:
            store = _ensure_loaded_locked()
            if not _is_account_active_locked(store, clean_acct):
                return None
            rec = store["accounts"][clean_acct]
            return {
                "acct_id": clean_acct,
                "created_at": rec.get("created_at", 0),
                "deleted": False,
            }


async def create_session(
    acct_id: str,
    fcm_token: Optional[str] = None,
    ttl_days: int = DEFAULT_SESSION_TTL_DAYS,
) -> str:
    """Creates a random 32-byte URL-safe session token and persists ONLY its SHA-256 hash."""
    clean_acct = str(acct_id or "").strip()
    ttl_sec = max(1, int(ttl_days) * 86400)
    clean_fcm = str(fcm_token or "").strip()
    fcm_hash = hash_token(clean_fcm) if clean_fcm else None

    async with _get_async_lock():
        with _file_lock:
            store = _ensure_loaded_locked()
            if not _is_account_active_locked(store, clean_acct):
                raise AccountNotFoundError(f"Account not found: {clean_acct}")

            now = _now()
            raw_token = secrets.token_urlsafe(32)
            tok_hash = hash_token(raw_token)
            store["sessions"][tok_hash] = {
                "acct_id": clean_acct,
                "created_at": now,
                "last_used": now,
                "expires_at": now + ttl_sec,
                "fcm_hash": fcm_hash,
            }
            _save_to_disk_locked(get_accounts_file_path(), store, now=now)
            logger.info("[Accounts] Created session for %s (token=...%s)", clean_acct, tok_hash[-3:])
            return raw_token


def _find_session_hash_locked(sessions: Dict[str, Any], candidate_hash: str) -> Optional[str]:
    """Constant-time lookup across all stored session SHA-256 hashes."""
    matched: Optional[str] = None
    cand_bytes = candidate_hash.encode("utf-8")
    for stored_hash in sessions.keys():
        if hmac.compare_digest(cand_bytes, stored_hash.encode("utf-8")):
            if matched is None:
                matched = stored_hash
    return matched


async def resolve_session(raw_token: Optional[str]) -> Optional[str]:
    """Validates a raw Bearer session token and returns `acct_id` or None.

    Throttles disk updates of `last_used` / sliding `expires_at` to at most once per hour.
    """
    clean = str(raw_token or "").strip()
    if not clean:
        return None
    candidate_hash = hash_token(clean)

    async with _get_async_lock():
        with _file_lock:
            store = _ensure_loaded_locked()
            now = _now()
            matched_hash = _find_session_hash_locked(store["sessions"], candidate_hash)
            if matched_hash is None:
                return None

            sess = store["sessions"][matched_hash]
            if int(sess.get("expires_at", 0) or 0) <= now:
                store["sessions"].pop(matched_hash, None)
                _save_to_disk_locked(get_accounts_file_path(), store, now=now)
                return None

            acct_id = sess.get("acct_id", "")
            if not _is_account_active_locked(store, acct_id):
                return None

            last_used = int(sess.get("last_used", 0) or 0)
            if (now - last_used) >= SESSION_TOUCH_INTERVAL_SECONDS:
                sess["last_used"] = now
                sess["expires_at"] = now + DEFAULT_SESSION_TTL_DAYS * 86400
                _save_to_disk_locked(get_accounts_file_path(), store, now=now)

            return acct_id


async def revoke_session(raw_token: Optional[str]) -> bool:
    """Revokes a single session by raw token."""
    clean = str(raw_token or "").strip()
    if not clean:
        return False
    candidate_hash = hash_token(clean)

    async with _get_async_lock():
        with _file_lock:
            store = _ensure_loaded_locked()
            matched_hash = _find_session_hash_locked(store["sessions"], candidate_hash)
            if matched_hash is None:
                return False
            store["sessions"].pop(matched_hash, None)
            _save_to_disk_locked(get_accounts_file_path(), store)
            return True


async def revoke_all_sessions(acct_id: str) -> int:
    """Revokes all active sessions belonging to `acct_id`."""
    clean_acct = str(acct_id or "").strip()
    if not clean_acct:
        return 0

    async with _get_async_lock():
        with _file_lock:
            store = _ensure_loaded_locked()
            keys = [
                h for h, info in store["sessions"].items()
                if info.get("acct_id") == clean_acct
            ]
            if not keys:
                return 0
            for h in keys:
                store["sessions"].pop(h, None)
            _save_to_disk_locked(get_accounts_file_path(), store)
            return len(keys)


async def delete_account(acct_id: str) -> bool:
    """Deletes an account's identities and sessions and marks the account as deleted."""
    clean_acct = str(acct_id or "").strip()
    if not clean_acct:
        return False

    async with _get_async_lock():
        with _file_lock:
            store = _ensure_loaded_locked()
            rec = store["accounts"].get(clean_acct)
            if not rec:
                return False

            now = _now()
            rec["deleted"] = True
            rec["deleted_at"] = now

            ident_keys = [
                k for k, v in store["identities"].items()
                if v.get("acct_id") == clean_acct
            ]
            for k in ident_keys:
                store["identities"].pop(k, None)

            sess_keys = [
                h for h, v in store["sessions"].items()
                if v.get("acct_id") == clean_acct
            ]
            for h in sess_keys:
                store["sessions"].pop(h, None)

            _save_to_disk_locked(get_accounts_file_path(), store, now=now)
            logger.info("[Accounts] Deleted %s", clean_acct)
            return True


def reset_cache_for_testing() -> None:
    """Clears the in-memory store cache so tests can isolate DATA_DIR cleanly."""
    global _loaded_path, _cache
    with _file_lock:
        _loaded_path = None
        _cache = _empty_store()
