import hmac
import math
import logging
from typing import Optional, Any, Dict
from fastapi import Header, HTTPException, Depends
from app.config import (
    API_KEY, ADMIN_KEY, TELEGRAM_BOT_TOKEN,
    SYMBOL_RE, EXCHANGE_RE, CHAT_ID_RE,
    MAX_NOTE_LEN
)

import app.accounts as accounts
import app.config as config

logger = logging.getLogger("anipricealert.security")

def _key_matches(provided: Optional[str], expected: str) -> bool:
    return bool(provided) and bool(expected) and hmac.compare_digest(provided.encode("utf-8"), expected.encode("utf-8"))

async def require_api_key(x_api_key: Optional[str] = Header(None)):
    api_k = getattr(config, 'API_KEY', '')
    admin_k = getattr(config, 'ADMIN_KEY', '')
    if not api_k:
        raise HTTPException(status_code=503, detail="API key is not configured on the server.")
    if not (_key_matches(x_api_key, api_k) or _key_matches(x_api_key, admin_k)):
        raise HTTPException(status_code=401, detail="Invalid or missing API key.")

async def require_admin(x_admin_key: Optional[str] = Header(None)):
    import server
    admin_k = getattr(server, 'ADMIN_KEY', getattr(config, 'ADMIN_KEY', ''))
    if not admin_k:
        raise HTTPException(status_code=503, detail="Admin key is not configured on the server.")
    if not _key_matches(x_admin_key, admin_k):
        raise HTTPException(status_code=401, detail="Invalid or missing admin key.")

def extract_bearer_token(authorization: Optional[str]) -> Optional[str]:
    """Extracts the raw token from an `Authorization: Bearer <token>` header, or None."""
    if not isinstance(authorization, str):
        return None
    clean = authorization.strip()
    if not clean:
        return None
    parts = clean.split(None, 1)
    if len(parts) != 2 or parts[0].lower() != "bearer":
        return None
    token = parts[1].strip()
    return token or None

async def require_session(authorization: Optional[str] = Header(None)) -> str:
    """Validates `Authorization: Bearer <token>` and returns `acct_id`, else 401."""
    token = extract_bearer_token(authorization)
    if not token:
        raise HTTPException(status_code=401, detail={"status": "session_invalid"})
    acct_id = await accounts.resolve_session(token)
    if not acct_id:
        raise HTTPException(status_code=401, detail={"status": "session_invalid"})
    return acct_id

async def optional_session(authorization: Optional[str] = Header(None)) -> Optional[str]:
    """Returns `acct_id` if a valid Bearer header is sent, `None` if absent, or 401 if invalid."""
    if authorization is None or not isinstance(authorization, str) or not authorization.strip():
        return None
    token = extract_bearer_token(authorization)
    if not token:
        raise HTTPException(status_code=401, detail={"status": "session_invalid"})
    acct_id = await accounts.resolve_session(token)
    if not acct_id:
        raise HTTPException(status_code=401, detail={"status": "session_invalid"})
    return acct_id

_warned_auth_enforce_disabled = False

def resolve_owner(
    user_id_param: Optional[str],
    session_acct: Optional[str],
    fcm_token: Optional[str] = None,
) -> str:
    """
    Unified AC4a/AC4c ownership check for alerts, telegram profile, and device health routes.
    - When AUTH_ENFORCE is disabled (emergency rollback 0), logs a warning once and allows legacy user_id.
    - Guest (`user_id` empty or 'user_default') stays guest without session.
    - Non-guest `user_id` without a valid session raises 403 {"status": "auth_required"}.
    - Valid session always fixes effective owner to `acct_id` and rejects mismatched `user_id` with 403.
    """
    global _warned_auth_enforce_disabled
    raw_uid = str(user_id_param).strip() if user_id_param is not None else ""
    clean_session = (
        session_acct.strip()
        if isinstance(session_acct, str) and session_acct.strip()
        else None
    )

    if not bool(getattr(config, "AUTH_ENFORCE", True)):
        if not _warned_auth_enforce_disabled:
            _warned_auth_enforce_disabled = True
            logger.warning("⚠️ [AuthEnforce] AUTH_ENFORCE=0 active; allowing legacy non-guest requests without session")
        return raw_uid or "user_default"

    if clean_session is not None:
        if raw_uid and raw_uid.lower() != clean_session.lower():
            raise HTTPException(status_code=403, detail={"status": "auth_required"})
        return clean_session

    if not raw_uid or raw_uid.lower() == "user_default":
        return "user_default"

    raise HTTPException(status_code=403, detail={"status": "auth_required"})

API_DEP = [Depends(require_api_key)]
ADMIN_DEP = [Depends(require_admin)]

def mask_identifier(value: Any) -> str:
    """Masks sensitive identifier (user_id, telegram_chat_id, email), exposing only the last 3 characters/digits."""
    if value is None:
        return ""
    text = str(value).strip()
    if not text:
        return ""
    if len(text) <= 3:
        return "***" + text
    return "***" + text[-3:]

def _scrub(value: Any) -> str:
    text = str(value)
    return text.replace(TELEGRAM_BOT_TOKEN, "***") if TELEGRAM_BOT_TOKEN else text

import logging
import re

class AccessLogMaskFilter(logging.Filter):
    """
    Masks user_id, telegram_chat_id, and user email in access logs and general logs:
    - Path masking: /api/user/{user_id}/telegram -> /api/user/{mask_identifier(user_id)}/telegram
    - Masking telegram chat_id and email addresses (revealing only the last 3 digits/chars)
    """
    USER_PATH_RE = re.compile(r'((?:/api)?/user/)([^/\s?#]+)(/telegram)?')
    EMAIL_RE = re.compile(r'([a-zA-Z0-9_.+-]+@[a-zA-Z0-9-]+\.[a-zA-Z0-9-.]+)')
    CHAT_ID_RE_LOG = re.compile(r'(chat_id=)([^,\s\n]+)')

    def filter(self, record: logging.LogRecord) -> bool:
        if isinstance(record.msg, str):
            record.msg = self.mask_text(record.msg)
        if record.args:
            if isinstance(record.args, tuple):
                record.args = tuple(self.mask_text(a) if isinstance(a, str) else a for a in record.args)
            elif isinstance(record.args, dict):
                record.args = {k: self.mask_text(v) if isinstance(v, str) else v for k, v in record.args.items()}
        return True

    @classmethod
    def mask_text(cls, text: str) -> str:
        if not isinstance(text, str):
            return text
        text = cls.USER_PATH_RE.sub(
            lambda m: f"{m.group(1)}{mask_identifier(m.group(2))}{m.group(3) or ''}",
            text
        )
        text = cls.EMAIL_RE.sub(
            lambda m: mask_identifier(m.group(1)),
            text
        )
        text = cls.CHAT_ID_RE_LOG.sub(
            lambda m: f"{m.group(1)}{mask_identifier(m.group(2))}",
            text
        )
        return text

def _clamp_interval(value: Any, exchange: Optional[str] = None) -> int:
    try:
        v = int(value)
    except (TypeError, ValueError):
        v = 180
    min_interval = 180
    if exchange and getattr(config, "CRYPTO_ENGINE_V2", False):
        try:
            from app.markets.crypto_registry import is_supported_crypto_exchange
            if is_supported_crypto_exchange(exchange):
                min_interval = getattr(config, "CRYPTO_MIN_CHECK_INTERVAL_SECONDS", 1)
        except Exception:
            pass
    return max(min_interval, min(86400 * 7, v))

def _validate_market_args(exchange: str, symbol: str) -> None:
    if not EXCHANGE_RE.match((exchange or '').lower()) or not SYMBOL_RE.match(symbol or ''):
        raise HTTPException(status_code=400, detail="Invalid exchange or symbol.")

def _normalize_sync_item(item: Any) -> Dict[str, Any]:
    if not isinstance(item, dict):
        raise ValueError("alert item must be an object")
    out = dict(item)
    raw_ex = item.get('exchange')
    raw_sym = item.get('symbol')
    if not raw_ex:
        logger.debug("ℹ️ [Sync Normalize] Missing exchange defaulted to 'tabdeal'")
    if not raw_sym:
        logger.debug("ℹ️ [Sync Normalize] Missing symbol defaulted to 'USDTIRT'")
    out['exchange'] = str(raw_ex or 'tabdeal').strip().lower()

    # Same symbol normalization as POST /api/alerts for crypto (Phase 4 / Item 4)
    from app.markets.common import normalize_symbol
    try:
        from app.markets.crypto_registry import is_supported_crypto_exchange
        is_crypto = is_supported_crypto_exchange(out['exchange'])
    except Exception:
        is_crypto = False

    if is_crypto and raw_sym:
        out['symbol'] = normalize_symbol(str(raw_sym).strip())
    else:
        out['symbol'] = str(raw_sym or 'USDTIRT').strip().upper()

    if not EXCHANGE_RE.match(out['exchange']) or not SYMBOL_RE.match(out['symbol']):
        raise ValueError("invalid exchange or symbol")
    tp = float(item.get('target_price', 0.0))
    if not math.isfinite(tp):
        raise ValueError("invalid target_price")
    out['target_price'] = tp
    out['condition'] = str(item.get('condition') or 'ABOVE').strip().upper()
    out['condition_type'] = str(item.get('condition_type') or 'priceThreshold').strip()
    out['direction'] = str(item.get('direction') or ('below' if out['condition'] == 'BELOW' else 'above')).strip()
    out['both_way_behavior'] = str(item.get('both_way_behavior') or 'oco').strip()
    
    for float_k in ('percent', 'upper_target_price', 'lower_target_price', 'delta_absolute', 'volume_percent', 'base_price', 'base_volume', 'last_macro_value'):
        v = item.get(float_k)
        if v is not None:
            try:
                fv = float(v)
                if math.isfinite(fv):
                    out[float_k] = fv
            except (ValueError, TypeError):
                out[float_k] = None
        else:
            out[float_k] = None

    for note_k in ('upper_note', 'lower_note'):
        nv = item.get(note_k)
        out[note_k] = str(nv)[:MAX_NOTE_LEN] if nv is not None else None

    out['check_interval_seconds'] = _clamp_interval(item.get('check_interval_seconds', 180), exchange=out['exchange'])
    note = item.get('note')
    out['note'] = str(note)[:MAX_NOTE_LEN] if note is not None else None
    
    for k in ('id', 'created_at', 'sound', 'upper_sound', 'lower_sound', 'trigger_mode', 'alert_nature', 'base_currency', 'counter_currency', 'market_symbol', 'language', 'last_macro_release_date'):
        if item.get(k) is not None:
            out[k] = str(item[k])[:128]

    out['sound_enabled'] = bool(item.get('sound_enabled', True))
    out['vibration_enabled'] = bool(item.get('vibration_enabled', True))
    out['flash_enabled'] = bool(item.get('flash_enabled', False))
    out['tts_enabled'] = bool(item.get('tts_enabled', True))
    out['prefer_server_proxy'] = bool(item.get('prefer_server_proxy', False))
    out['is_active'] = bool(item.get('is_active', True))
    
    if isinstance(item.get('raw_rule'), dict):
        out['raw_rule'] = item['raw_rule']

    chat = item.get('telegram_chat_id')
    if chat is not None and str(chat).strip():
        chat = str(chat).strip()
        if not CHAT_ID_RE.match(chat):
            raise ValueError("invalid telegram_chat_id")
        out['telegram_chat_id'] = chat
    else:
        out['telegram_chat_id'] = None
    return out
