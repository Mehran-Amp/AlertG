import os
import json
import time
import hashlib
import threading
from typing import Optional, Dict, Any
from datetime import datetime, timezone

from fastapi import APIRouter, HTTPException, Depends
from pydantic import BaseModel

import app.config as _app_config
from app.config import DATA_DIR
from app.security import API_DEP, optional_session, resolve_owner

router = APIRouter()

DEVICE_HEALTH_FILE = os.path.join(DATA_DIR, "device_health.json") if DATA_DIR != "." else "device_health.json"
_DEFAULT_HEARTBEAT_HISTORY_FILE = (
    os.path.join(DATA_DIR, "device_heartbeat_history.jsonl")
    if DATA_DIR != "."
    else "device_heartbeat_history.jsonl"
)
DEVICE_HEARTBEAT_HISTORY_FILE = _DEFAULT_HEARTBEAT_HISTORY_FILE
HEARTBEAT_HISTORY_RETENTION_SECONDS = 7 * 24 * 3600  # 7 days
HEARTBEAT_HISTORY_MAX_BYTES = 2 * 1024 * 1024  # ~2 MB
HEARTBEAT_HISTORY_ROTATE_EVERY = 500  # every ~500 writes

_heartbeat_history_lock = threading.Lock()
_heartbeat_history_write_count = 0


def _load_device_health_from_disk() -> Dict[str, Dict[str, Any]]:
    if os.path.exists(DEVICE_HEALTH_FILE):
        try:
            with open(DEVICE_HEALTH_FILE, "r", encoding="utf-8") as f:
                data = json.load(f)
            if isinstance(data, dict):
                return {str(k).strip().lower(): v for k, v in data.items() if isinstance(v, dict)}
        except Exception as e:
            print(f"⚠️ [DeviceHealth] Could not read {DEVICE_HEALTH_FILE}: {e} (keeping a .bad copy)")
            try:
                os.replace(DEVICE_HEALTH_FILE, DEVICE_HEALTH_FILE + ".bad")
            except Exception:
                pass
    return {}


DEVICE_HEALTH: Dict[str, Dict[str, Any]] = _load_device_health_from_disk()


def save_device_health_to_disk() -> None:
    """Atomically persists the device health dictionary to disk via temp file."""
    try:
        payload = json.dumps(DEVICE_HEALTH, ensure_ascii=False, indent=2)
        tmp = f"{DEVICE_HEALTH_FILE}.tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            f.write(payload)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, DEVICE_HEALTH_FILE)
    except Exception as e:
        print(f"⚠️ [DeviceHealth] Failed to save {DEVICE_HEALTH_FILE}: {e}")


def get_user_device_health(user_id: str) -> Optional[Dict[str, Any]]:
    """Helper to retrieve the latest device health record for a user."""
    if not user_id:
        return None
    return DEVICE_HEALTH.get(str(user_id).strip().lower())


def _heartbeat_user_hash(user_id: str) -> str:
    """Returns first 8 hex chars of sha256(user_id.strip().lower())."""
    return hashlib.sha256(str(user_id).strip().lower().encode("utf-8")).hexdigest()[:8]


def _get_heartbeat_history_file() -> str:
    """Resolves history JSONL path dynamically from app.config.DATA_DIR unless explicitly overridden."""
    if DEVICE_HEARTBEAT_HISTORY_FILE != _DEFAULT_HEARTBEAT_HISTORY_FILE:
        return DEVICE_HEARTBEAT_HISTORY_FILE
    current_data_dir = getattr(_app_config, "DATA_DIR", DATA_DIR)
    return (
        os.path.join(current_data_dir, "device_heartbeat_history.jsonl")
        if current_data_dir != "."
        else "device_heartbeat_history.jsonl"
    )


def _rotate_heartbeat_history(path: str, now_ts: int) -> None:
    """Rewrites history JSONL keeping only valid records within the 7-day retention window."""
    cutoff = int(now_ts) - HEARTBEAT_HISTORY_RETENTION_SECONDS
    tmp = f"{path}.tmp"
    kept_lines = []
    try:
        with open(path, "r", encoding="utf-8") as f:
            for line in f:
                raw = line.strip()
                if not raw:
                    continue
                try:
                    entry = json.loads(raw)
                except (ValueError, TypeError):
                    continue
                if not isinstance(entry, dict):
                    continue
                ts = entry.get("t")
                u = entry.get("u")
                if isinstance(ts, bool) or not isinstance(ts, (int, float)):
                    continue
                if not isinstance(u, str) or not u:
                    continue
                if int(ts) >= cutoff:
                    kept_lines.append(json.dumps({"u": u[:8], "t": int(ts)}, separators=(",", ":")) + "\n")

        with open(tmp, "w", encoding="utf-8") as f:
            f.writelines(kept_lines)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, path)
    except Exception:
        try:
            if os.path.exists(tmp):
                os.remove(tmp)
        except OSError:
            pass
        raise


def append_device_heartbeat_history(user_id: str, received_at: int) -> None:
    """Best-effort append of hashed heartbeat entry to JSONL history (NR0b-1).

    Never stores raw user_id/token and never raises so heartbeat handling is unaffected.
    """
    global _heartbeat_history_write_count
    try:
        path = _get_heartbeat_history_file()
        parent = os.path.dirname(path)
        if parent:
            os.makedirs(parent, exist_ok=True)
        entry = {"u": _heartbeat_user_hash(user_id), "t": int(received_at)}
        line = json.dumps(entry, separators=(",", ":")) + "\n"

        with _heartbeat_history_lock:
            with open(path, "a", encoding="utf-8") as f:
                f.write(line)
                f.flush()
                os.fsync(f.fileno())
            _heartbeat_history_write_count += 1
            should_rotate = (_heartbeat_history_write_count % HEARTBEAT_HISTORY_ROTATE_EVERY == 0)
            if not should_rotate:
                try:
                    should_rotate = os.path.getsize(path) > HEARTBEAT_HISTORY_MAX_BYTES
                except OSError:
                    should_rotate = False
            if should_rotate:
                _rotate_heartbeat_history(path, int(received_at))
    except Exception as e:
        print(f"⚠️ [DeviceHealth] Failed to append heartbeat history: {e}")


class DeviceHeartbeatPayload(BaseModel):
    user_id: str
    fcm_token_tail: Optional[str] = None
    app_version: Optional[str] = None
    notifications_enabled: Optional[bool] = None
    battery_unrestricted: Optional[bool] = None
    fgs_running: Optional[bool] = None
    ts_ms: Optional[int] = None


@router.post("/api/device/heartbeat", dependencies=API_DEP)
@router.post("/device/heartbeat", dependencies=API_DEP)
def record_device_heartbeat(
    payload: DeviceHeartbeatPayload,
    session_acct: Optional[str] = Depends(optional_session),
):
    """
    Records periodic heartbeat from device service isolate (Phase 3A-1).
    Stores latest health indicators atomically on disk.
    """
    raw_uid = payload.user_id.strip()
    if not raw_uid:
        raise HTTPException(status_code=400, detail="user_id is required")
    clean_uid = resolve_owner(raw_uid, session_acct).strip().lower()

    tail = (payload.fcm_token_tail or "").strip()
    if len(tail) > 6:
        tail = tail[-6:]

    now_ts = int(time.time())
    now_iso = datetime.now(timezone.utc).isoformat()

    record = {
        "user_id": clean_uid,
        "fcm_token_tail": tail or None,
        "app_version": payload.app_version,
        "notifications_enabled": payload.notifications_enabled,
        "battery_unrestricted": payload.battery_unrestricted,
        "fgs_running": payload.fgs_running,
        "ts_ms": payload.ts_ms,
        "received_at": now_ts,
        "received_at_iso": now_iso,
    }

    DEVICE_HEALTH[clean_uid] = record
    save_device_health_to_disk()
    append_device_heartbeat_history(clean_uid, now_ts)

    return {
        "status": "ok",
        "user_id": clean_uid,
        "received_at": now_ts
    }


@router.get("/api/device/health/{user_id}", dependencies=API_DEP)
@router.get("/device/health/{user_id}", dependencies=API_DEP)
def get_device_health(
    user_id: str,
    session_acct: Optional[str] = Depends(optional_session),
):
    """
    Retrieves the latest device health record for a user (Phase 3A-1).
    """
    clean_uid = resolve_owner(user_id, session_acct).strip().lower()
    record = DEVICE_HEALTH.get(clean_uid)
    if not record:
        raise HTTPException(status_code=404, detail=f"No device health records found for user '{user_id}'")

    now = int(time.time())
    age_seconds = max(0, now - int(record.get("received_at", now)))

    return {
        "status": "ok",
        "data": record,
        "age_seconds": age_seconds
    }


@router.get("/api/app-version")
@router.get("/app-version")
def get_app_version_info():
    """
    Returns per-store release version metadata (Google Play, Cafe Bazaar, Myket, App Store)
    and canonical share/store URLs so the mobile app only shows an update badge when a newer
    build is actually published on the user's distribution store.
    """
    from app.config import get_active_announcement, get_store_release_metadata

    meta = get_store_release_metadata()
    return {
        "status": "ok",
        **meta,
        "announcement": get_active_announcement(),
    }

