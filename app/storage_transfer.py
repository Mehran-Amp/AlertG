"""Phase C1 (41): Persistent transfer ledger storing ONLY sha256 token hashes.

Persists `{ "<sha256(old_token)>": {"new_hash": "<sha256(new_token)>", "ts": <unix_sec>} }`
to `<DATA_DIR>/transferred_tokens.json` using atomic temp-file + os.replace writes.

Security invariant: raw FCM tokens are NEVER stored on disk or logged.
"""

from __future__ import annotations

import hashlib
import json
import logging
import os
import threading
import time
from typing import Any, Dict, Optional

import app.config as config

logger = logging.getLogger("anipricealert.transfer")

_lock = threading.RLock()
_loaded_path: Optional[str] = None
_cache: Dict[str, Dict[str, Any]] = {}


def hash_token(token: str) -> str:
    """Returns the hex SHA-256 digest of a stripped FCM token."""
    return hashlib.sha256(str(token).strip().encode("utf-8")).hexdigest()


def get_transfer_file_path() -> str:
    """Resolves the transfer ledger path dynamically from app.config.DATA_DIR."""
    data_dir = getattr(config, "DATA_DIR", ".") or "."
    if data_dir == ".":
        return "transferred_tokens.json"
    return os.path.join(data_dir, "transferred_tokens.json")


def _read_from_disk_locked(path: str) -> Dict[str, Dict[str, Any]]:
    if not os.path.exists(path):
        return {}
    try:
        with open(path, "r", encoding="utf-8") as f:
            raw = json.load(f)
        if not isinstance(raw, dict):
            return {}
        cleaned: Dict[str, Dict[str, Any]] = {}
        for k, v in raw.items():
            if (
                isinstance(k, str)
                and len(k) == 64
                and isinstance(v, dict)
                and isinstance(v.get("new_hash"), str)
                and len(v["new_hash"]) == 64
            ):
                cleaned[k] = {
                    "new_hash": v["new_hash"],
                    "ts": int(v.get("ts", 0)),
                }
        return cleaned
    except Exception as exc:
        logger.warning("Could not read %s (%s); keeping .bad copy", path, type(exc).__name__)
        try:
            os.replace(path, f"{path}.bad")
        except Exception:
            pass
        return {}


def _ensure_loaded_locked() -> Dict[str, Dict[str, Any]]:
    global _loaded_path, _cache
    path = get_transfer_file_path()
    if _loaded_path != path:
        _cache = _read_from_disk_locked(path)
        _loaded_path = path
    return _cache


def _save_to_disk_locked(path: str, records: Dict[str, Dict[str, Any]]) -> None:
    parent = os.path.dirname(path)
    if parent:
        os.makedirs(parent, exist_ok=True)
    payload = json.dumps(records, ensure_ascii=False, indent=2)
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


def load_transferred_tokens() -> Dict[str, Dict[str, Any]]:
    """Returns a shallow copy of the persisted hash-only transfer ledger."""
    with _lock:
        records = _ensure_loaded_locked()
        return {k: dict(v) for k, v in records.items()}


def record_transfer(
    old_token: str,
    new_token: str,
    now_ts: Optional[int] = None,
) -> Optional[Dict[str, Any]]:
    """Records `sha256(old_token) -> {new_hash, ts}` atomically on disk.

    If `old_token` and `new_token` hash to the same value, does nothing so a
    device cannot accidentally lock itself out. If `new_token` was previously
    marked transferred (e.g., A -> B then later B -> A), clears `new_hash` so
    the active destination device can sync normally.
    """
    clean_old = (old_token or "").strip()
    clean_new = (new_token or "").strip()
    if not clean_old or not clean_new:
        return None
    old_hash = hash_token(clean_old)
    new_hash = hash_token(clean_new)
    if old_hash == new_hash:
        return None

    ts = int(now_ts if now_ts is not None else time.time())
    entry = {"new_hash": new_hash, "ts": ts}
    with _lock:
        records = _ensure_loaded_locked()
        records[old_hash] = entry
        records.pop(new_hash, None)
        _save_to_disk_locked(get_transfer_file_path(), records)
    return dict(entry)


def is_token_transferred(token: Optional[str]) -> bool:
    """Returns True iff `sha256(token)` is recorded as transferred away."""
    if not token:
        return False
    clean = str(token).strip()
    if not clean:
        return False
    token_hash = hash_token(clean)
    with _lock:
        records = _ensure_loaded_locked()
        return token_hash in records


def get_transfer_record(token: Optional[str]) -> Optional[Dict[str, Any]]:
    """Returns `{new_hash, ts}` if `token` has been transferred, else None."""
    if not token:
        return None
    clean = str(token).strip()
    if not clean:
        return None
    token_hash = hash_token(clean)
    with _lock:
        records = _ensure_loaded_locked()
        rec = records.get(token_hash)
        return dict(rec) if rec is not None else None


def erase_transfer_records_for_token(token: Optional[str]) -> int:
    """Removes any persisted transfer ledger records where `token` is the source
    (`old_hash`) or destination (`new_hash`). Returns the number of entries removed.
    """
    if not token:
        return 0
    clean = str(token).strip()
    if not clean:
        return 0
    token_hash = hash_token(clean)
    with _lock:
        records = _ensure_loaded_locked()
        keys_to_remove = [
            k
            for k, v in records.items()
            if k == token_hash or (isinstance(v, dict) and v.get("new_hash") == token_hash)
        ]
        if not keys_to_remove:
            return 0
        for k in keys_to_remove:
            records.pop(k, None)
        _save_to_disk_locked(get_transfer_file_path(), records)
        return len(keys_to_remove)


def reset_cache_for_testing() -> None:
    """Clears the in-memory cache so tests can isolate DATA_DIR cleanly."""
    global _loaded_path, _cache
    with _lock:
        _loaded_path = None
        _cache = {}
