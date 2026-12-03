"""
Server-side, strictly faithful, disk-cached translation layer for Market Events.

Uses DeepSeek / OpenAI-compatible Chat Completions API configured purely via server `.env`:
  - DEEPSEEK_API_KEY
  - DEEPSEEK_BASE_URL (default: https://api.deepseek.com/v1)
  - DEEPSEEK_MODEL    (default: deepseek-chat; set to your V4 Flash model ID in .env)

Key guarantees:
1. Translates ONLY `title`, `summary`, and `market` — zero added commentary/analysis.
2. Preserves tickers, financial abbreviations (FOMC, CPI, NFP, GDP, EIA, OPEC+, NVDA, BTC, etc.),
   and all numeric values/units verbatim.
3. Disk-cached by (event_id, content_hash, lang) with 14-day TTL + per-language asyncio.Lock
   so 10,000 users in Persian trigger only ONE translation call per new event batch.
4. Graceful fallback: if DEEPSEEK_API_KEY is unset or request fails, returns original English
   events without ever failing the API request.
"""
import asyncio
import hashlib
import json
import os
import re
import time
from typing import Any, Dict, List, Optional
import httpx

import app.config as config
from app.security import _scrub

TRANSLATION_CACHE_FILE = (
    os.path.join(config.DATA_DIR, "market_events_translations.json")
    if config.DATA_DIR != "."
    else "market_events_translations.json"
)
TRANSLATION_TTL_SECONDS = 14 * 24 * 3600  # 14 days

SUPPORTED_LANG_NAMES: Dict[str, str] = {
    "fa": "Persian (Farsi)",
    "ar": "Arabic",
    "ckb": "Central Kurdish (Sorani)",
    "tr": "Turkish",
    "de": "German",
    "fr": "French",
    "es": "Spanish",
    "ru": "Russian",
    "zh": "Simplified Chinese",
}

# In-memory mirror of disk cache: "event_id:hash:lang" -> {"title": ..., "summary": ..., "market": ..., "ts": float}
_TRANSLATION_CACHE: Dict[str, Dict[str, Any]] = {}
_CACHE_LOADED = False
_LANG_LOCKS: Dict[str, asyncio.Lock] = {}


def _get_lang_lock(lang: str) -> asyncio.Lock:
    lock = _LANG_LOCKS.get(lang)
    if lock is None:
        lock = asyncio.Lock()
        _LANG_LOCKS[lang] = lock
    return lock


def _content_hash(ev: Dict[str, Any]) -> str:
    raw = f"{ev.get('title', '')}\n{ev.get('summary', '')}\n{ev.get('market', '')}"
    return hashlib.sha1(raw.encode("utf-8")).hexdigest()[:12]


def _cache_key(ev: Dict[str, Any], lang: str) -> str:
    return f"{ev.get('id', '')}:{_content_hash(ev)}:{lang}"


def _load_translation_cache() -> None:
    global _CACHE_LOADED
    if _CACHE_LOADED:
        return
    _CACHE_LOADED = True
    if not os.path.exists(TRANSLATION_CACHE_FILE):
        return
    try:
        with open(TRANSLATION_CACHE_FILE, "r", encoding="utf-8") as f:
            data = json.load(f)
        if isinstance(data, dict):
            now = time.time()
            entries = data.get("entries", data)
            if isinstance(entries, dict):
                for k, v in entries.items():
                    if isinstance(v, dict) and (now - float(v.get("ts", now))) <= TRANSLATION_TTL_SECONDS:
                        _TRANSLATION_CACHE[str(k)] = v
    except Exception as e:
        print(f"⚠️ [MarketEventsTranslator] Cache load failed: {_scrub(e)}")


def _save_translation_cache() -> None:
    try:
        now = time.time()
        pruned = {
            k: v for k, v in _TRANSLATION_CACHE.items()
            if isinstance(v, dict) and (now - float(v.get("ts", now))) <= TRANSLATION_TTL_SECONDS
        }
        payload = json.dumps({"version": 1, "entries": pruned}, ensure_ascii=False)
        tmp = f"{TRANSLATION_CACHE_FILE}.tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            f.write(payload)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, TRANSLATION_CACHE_FILE)
    except Exception as e:
        print(f"⚠️ [MarketEventsTranslator] Cache save failed: {_scrub(e)}")


def _extract_json_object(text: str) -> Optional[Dict[str, Any]]:
    if not text:
        return None
    cleaned = text.strip()
    # Strip optional markdown code fences (```json ... ```)
    fence_match = re.search(r"```(?:json)?\s*(\{.*\})\s*```", cleaned, flags=re.DOTALL)
    if fence_match:
        cleaned = fence_match.group(1).strip()
    try:
        parsed = json.loads(cleaned)
        return parsed if isinstance(parsed, dict) else None
    except Exception:
        start = cleaned.find("{")
        end = cleaned.rfind("}")
        if start != -1 and end > start:
            try:
                parsed = json.loads(cleaned[start:end + 1])
                return parsed if isinstance(parsed, dict) else None
            except Exception:
                return None
    return None


async def _call_deepseek_batch(
    items: List[Dict[str, str]],
    target_lang_code: str,
    client: Optional[httpx.AsyncClient] = None,
) -> Dict[str, Dict[str, str]]:
    api_key = config.DEEPSEEK_API_KEY
    if not api_key or not items:
        return {}

    target_lang_name = (
        "English" if target_lang_code == "en" else SUPPORTED_LANG_NAMES.get(target_lang_code)
    )
    if not target_lang_name:
        return {}

    system_prompt = (
        f"You are a strict financial calendar translator translating into {target_lang_name}. "
        "Translate ONLY the provided `title`, `summary`, and `market` fields accurately and concisely. "
        "STRICT RULES:\n"
        "1. Literal, accurate financial translation ONLY — do NOT add commentary, analysis, forecasts, opinions, or extra sentences.\n"
        "2. Keep all ticker symbols, currency codes, abbreviations (FOMC, CPI, NFP, GDP, PPI, PCE, EIA, OPEC+, ETF, SEC, AMC, BMO, WTI, USD, EUR, NVDA, AAPL, BTC, ETH, SOL, TSE, CBI), numbers, and percentages exact and unaltered.\n"
        "3. Return ONLY a valid JSON object where each key is the exact item `id` and each value is an object with string keys `title`, `summary`, and `market`."
    )

    user_payload = json.dumps(items, ensure_ascii=False)
    url = f"{config.DEEPSEEK_BASE_URL}/chat/completions"
    body = {
        "model": config.DEEPSEEK_MODEL,
        "temperature": 0.0,
        "response_format": {"type": "json_object"},
        "messages": [
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": user_payload},
        ],
    }
    headers = {
        "Authorization": f"Bearer {api_key}",
        "Content-Type": "application/json",
    }

    owns_client = client is None
    c = client or httpx.AsyncClient(timeout=20.0)
    try:
        resp = await c.post(url, json=body, headers=headers, timeout=20.0)
        if resp.status_code != 200:
            print(f"⚠️ [MarketEventsTranslator] HTTP {resp.status_code} for lang={target_lang_code}")
            return {}
        data = resp.json()
        content = (
            ((data.get("choices") or [{}])[0].get("message") or {}).get("content")
            if isinstance(data, dict)
            else None
        )
        parsed = _extract_json_object(str(content or ""))
        if not parsed:
            return {}

        validated: Dict[str, Dict[str, str]] = {}
        for item_id, vals in parsed.items():
            if not isinstance(vals, dict):
                continue
            t = str(vals.get("title") or "").strip()
            s = str(vals.get("summary") or "").strip()
            m = str(vals.get("market") or "").strip()
            if t and s:
                validated[str(item_id)] = {
                    "title": t,
                    "summary": s,
                    "market": m,
                }
        return validated
    except Exception as e:
        print(f"⚠️ [MarketEventsTranslator] DeepSeek request failed: {_scrub(e)}")
        return {}
    finally:
        if owns_client:
            await c.aclose()


def _skip_ai_translation(ev: Dict[str, Any]) -> bool:
    """Iran economic calendar events are never sent to AI translation APIs."""
    return str(ev.get("category") or "").strip().lower() == "iran"


async def translate_events_for_language(
    events: List[Dict[str, Any]],
    lang: Optional[str],
    client: Optional[httpx.AsyncClient] = None,
) -> List[Dict[str, Any]]:
    """
    Returns copies of `events` with `title`, `summary`, and `market` translated into `lang`
    via DeepSeek + persistent disk cache. Never mutates input events.

    Iran economic calendar events (`category == 'iran'`) are ALWAYS returned verbatim
    in their original source text with zero AI/translation API calls regardless of `lang`.
    """
    norm_lang = (lang or "en").strip().lower()
    if not events or (norm_lang != "en" and norm_lang not in SUPPORTED_LANG_NAMES):
        return [dict(e) for e in events]

    def _source_lang(ev: Dict[str, Any]) -> str:
        return str(ev.get("source_lang") or "en").strip().lower()

    needs_translation = [
        ev for ev in events
        if not _skip_ai_translation(ev) and _source_lang(ev) != norm_lang
    ]
    if not needs_translation:
        out: List[Dict[str, Any]] = []
        for ev in events:
            copy = dict(ev)
            copy["lang"] = _source_lang(ev)
            out.append(copy)
        return out

    _load_translation_cache()

    # Fast path: check if every event requiring translation is already cached
    missing: List[Dict[str, Any]] = [
        ev for ev in needs_translation
        if _cache_key(ev, norm_lang) not in _TRANSLATION_CACHE
    ]

    if missing and config.DEEPSEEK_API_KEY:
        lock = _get_lang_lock(norm_lang)
        async with lock:
            # Re-check after acquiring lock (singleflight deduplication)
            still_missing = [
                ev for ev in needs_translation
                if _cache_key(ev, norm_lang) not in _TRANSLATION_CACHE
            ]
            if still_missing:
                batch_input = [
                    {
                        "id": str(ev.get("id") or ""),
                        "title": str(ev.get("title") or ""),
                        "summary": str(ev.get("summary") or ""),
                        "market": str(ev.get("market") or ""),
                    }
                    for ev in still_missing
                ]
                translated_map = await _call_deepseek_batch(batch_input, norm_lang, client=client)
                if translated_map:
                    now_ts = time.time()
                    for ev in still_missing:
                        ev_id = str(ev.get("id") or "")
                        tr = translated_map.get(ev_id)
                        if tr:
                            _TRANSLATION_CACHE[_cache_key(ev, norm_lang)] = {
                                "title": tr["title"],
                                "summary": tr["summary"],
                                "market": tr["market"] or str(ev.get("market") or ""),
                                "ts": now_ts,
                            }
                    _save_translation_cache()

    output: List[Dict[str, Any]] = []
    for ev in events:
        copy = dict(ev)
        src_lang = _source_lang(ev)
        if _skip_ai_translation(ev) or src_lang == norm_lang:
            copy["lang"] = src_lang
        else:
            cached = _TRANSLATION_CACHE.get(_cache_key(ev, norm_lang))
            if cached:
                copy["title"] = cached["title"]
                copy["summary"] = cached["summary"]
                if cached.get("market"):
                    copy["market"] = cached["market"]
                copy["lang"] = norm_lang
            else:
                copy["lang"] = src_lang
        output.append(copy)
    return output
