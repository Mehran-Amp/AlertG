import re
import time
import asyncio
import html
import sys
import app.config as config
from datetime import datetime, timezone
from typing import Optional, Dict, Any, List, Tuple
import httpx

_PAREN_SUFFIX_RE = re.compile(r"\s*\([^)]*\)\s*$")


def _shorten_push_symbol(raw_name: str, ticker: str = "", category: str = "") -> str:
    """Keeps notification symbol names concise so triggered prices never clip."""
    if category == "iran_bourse" and ticker and ticker.strip():
        return ticker.strip()
    s = (raw_name or "").strip()
    if not s:
        return ticker.strip() if ticker else ""
    stripped = _PAREN_SUFFIX_RE.sub("", s).strip()
    if stripped:
        s = stripped
    s = (
        s.replace("سکه تمام بهار آزادی", "سکه بهار آزادی")
        .replace("آبشده نقدی بنکداری", "آبشده نقدی")
        .replace("دلار آزاد تهران", "دلار آمریکا")
        .strip()
    )
    return s

# Force UTF-8 stdout on Windows consoles (cp1252 crashes on emoji prints)
try:
    if sys.stdout and hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass


from app.state import (
    PRICE_CACHE, METRICS,
    OUTLIER_STREAK, _db_lock
)
from app.storage import ALERTS_DB, USER_PROFILES_DB, save_alerts_to_disk_async
from app.markets.common import normalize_symbol
from app.markets.base import fetch_price_with_trace
from app.engine.categories import (
    resolve_symbol_category, get_category_cache_ttl,
    get_category_outlier_threshold
)
from app.engine.calendar import is_market_open
from app.engine.formatter import format_exact_decimal, format_display_price, format_percent_display
from app.notifier import (
    get_exchange_display_name, enqueue_alert_push,
    send_telegram_alert, send_webhook_alert,
    format_telegram_history_card, format_telegram_macro_history_card
)
from app.notifier.outbox import _spawn
import app.state as state

# Maximum concurrent price fetches allowed across the engine
PRICE_FETCH_CONCURRENCY = 20
_SEMAPHORES: Dict[Any, asyncio.Semaphore] = {}

class _DynamicSemaphore:
    def __init__(self, value: int):
        self.value = value

    def _get_sem(self) -> asyncio.Semaphore:
        try:
            loop = asyncio.get_running_loop()
        except RuntimeError:
            loop = None
        if loop not in _SEMAPHORES:
            _SEMAPHORES[loop] = asyncio.Semaphore(self.value)
        return _SEMAPHORES[loop]

    async def __aenter__(self):
        return await self._get_sem().__aenter__()

    async def __aexit__(self, exc_type, exc_val, exc_tb):
        return await self._get_sem().__aexit__(exc_type, exc_val, exc_tb)

    async def acquire(self):
        return await self._get_sem().acquire()

    def release(self):
        return self._get_sem().release()

PRICE_FETCH_SEMAPHORE = _DynamicSemaphore(PRICE_FETCH_CONCURRENCY)

def is_data_stale(as_of: Optional[float], data_frequency: Optional[str] = None, current_time: Optional[float] = None) -> bool:
    """
    Stale data guard: validates data age against an appropriate threshold based on data_frequency:
    - annual: 400 days (34,560,000s)
    - quarterly: 120 days (10,368,000s)
    - monthly: several weeks to 2 months (60 days = 5,184,000s) so older monthly observations do not give false alerts
    - weekly: several weeks (21 days = 1,814,400s)
    - daily: several days (7 days = 604,800s)
    - non-FRED / live / default: 1 hour (3600s) unchanged
    """
    if as_of is None or not isinstance(as_of, (int, float)) or as_of <= 0:
        return False
    now = current_time if current_time is not None else time.time()
    freq = (data_frequency or '').lower().strip()
    if freq == 'annual':
        threshold = 400 * 86400.0  # 400 days
    elif freq == 'quarterly':
        threshold = 120 * 86400.0  # 120 days
    elif freq == 'monthly':
        threshold = 60 * 86400.0  # several weeks up to 2 months
    elif freq == 'weekly':
        threshold = 21 * 86400.0  # several weeks
    elif freq == 'daily':
        threshold = 7 * 86400.0   # several days
    else:
        threshold = 3600.0        # 1 hour for non-FRED / live symbols (unchanged)
    return (now - as_of) > threshold

async def get_cached_price(client: httpx.AsyncClient, exchange: str, symbol: str) -> Optional[float]:
    """
    Fetches price with category-based TTL caching and Outlier Protection filter:
    - Forex: 20s TTL, 5% outlier jump limit
    - Stock / Index / Commodity: 30s TTL, 10-25% outlier jump limit
    - Macro / Bonds: 60s TTL, 15-20% outlier jump limit
    - Crypto / Iran: 2-60s TTL, 50% outlier jump limit
    - Level-crossing '3 consecutive confirmations' required for outlier swings.
    """
    now = time.time()
    cache_key = f"{exchange.lower()}:{normalize_symbol(symbol)}"
    category = resolve_symbol_category(exchange, symbol)
    cache_ttl = get_category_cache_ttl(category)
    outlier_threshold = get_category_outlier_threshold(category)

    cached = PRICE_CACHE.get(cache_key)
    if cached and (now - cached[1]) < cache_ttl:
        METRICS["cache_hits"] += 1
        return cached[0]

    METRICS["cache_misses"] += 1

    # Protected by Semaphore to guarantee concurrency does not exceed ceiling
    async with PRICE_FETCH_SEMAPHORE:
        price, traces = await fetch_price_with_trace(client, exchange, symbol, collect_all_traces=False)

    if price is not None and price > 0:
        # Category-based Outlier Protection: jumps exceeding threshold must be confirmed 3 times consecutively
        if cached and cached[0] > 0 and (now - cached[1]) < 300:
            last_p = cached[0]
            dev = abs(price - last_p) / last_p
            floor = 1e-12 if category == 'crypto' and getattr(config, 'CRYPTO_ENGINE_V2', False) else 0.0001
            bourse_in_limits = False
            if category == 'iran_bourse':
                # IB-8: a price inside the instrument's own daily limits is never held back
                from app.markets.iran_bourse.alert_rules import within_limits
                bourse_in_limits = within_limits(price, traces)
            if dev > outlier_threshold and last_p > floor and not bourse_in_limits:
                streak = OUTLIER_STREAK.get(cache_key, 0) + 1
                if streak < 3:
                    OUTLIER_STREAK[cache_key] = streak
                    print(f"⚠️ [Outlier Filter ({category})] {cache_key}: {last_p} -> {price} ({dev*100:.1f}% > {outlier_threshold*100:.0f}%), confirm {streak}/3")
                    return cached[0]

        OUTLIER_STREAK.pop(cache_key, None)
        # Store price, timestamp, and rich trace metadata
        meta = {}
        for tr in traces:
            if (tr.get('success') or tr.get('status') == 'ok') and (tr.get('parsed_price') == price or tr.get('price') == price):
                meta = {
                    'source': tr.get('source'),
                    'asOf': tr.get('asOf'),
                    'state': tr.get('state'),
                    'currency': tr.get('currency'),
                    'category': category,
                }
                for k in ('unit', 'units', 'data_date', 'date', 'data_frequency', 'is_delayed'):
                    if k in tr:
                        meta[k] = tr[k]
                if category == 'iran_bourse':
                    from app.markets.iran_bourse.alert_rules import meta_extras
                    meta.update(meta_extras(tr))
                break
        PRICE_CACHE[cache_key] = (price, now, meta)
        return price

    for tr in traces:
        if tr.get('success') and tr.get('state') in ['no_data', 'no_trade_today', 'closed', 'unsupported_legacy']:
            meta = {
                'source': tr.get('source'),
                'asOf': tr.get('asOf'),
                'state': tr.get('state'),
                'currency': tr.get('currency', 'TMN'),
                'category': category,
                'alert_eligible': False,
            }
            PRICE_CACHE[cache_key] = (None, now, meta)
            break
    return None

def _resolve_telegram_chat_id_for_alert(alert, user_prof: dict) -> str:
    """Returns effective Telegram chat_id respecting plan max_telegram_alerts quota.

    Includes the currently firing alert even when One-Shot logic just flipped
    `alert.is_active` to `False` earlier in the trigger handler, or when a
    caller invokes `evaluate_ready_alerts` with alerts outside `ALERTS_DB`.
    """
    effective_chat_id = (getattr(alert, "telegram_chat_id", None) or "").strip()
    if not effective_chat_id:
        effective_chat_id = (user_prof.get("telegram_chat_id") or "").strip()
    if not effective_chat_id:
        return ""
    try:
        from app.billing_cafebazaar import get_entitlement
        from app.plans_config import get_plans_config

        raw_uid = (getattr(alert, "user_id", None) or "user_default").strip()
        tier = "free" if raw_uid.lower() == "user_default" else str(get_entitlement(raw_uid).get("tier") or "free").lower()
        plan = (get_plans_config().get("plans") or {}).get(tier) or {}
        if not plan.get("allow_telegram_alerts", True):
            return ""
        raw_limit = plan.get("max_telegram_alerts")
        if raw_limit is None:
            return effective_chat_id
        limit = max(0, int(raw_limit))
        if limit == 0:
            return ""
        owner_lower = raw_uid.lower()
        cur_id = str(getattr(alert, "id", "") or "")
        candidates = [
            a
            for a in ALERTS_DB
            if (
                a is alert
                or (cur_id and str(getattr(a, "id", "") or "") == cur_id)
                or getattr(a, "is_active", True)
            )
            and (getattr(a, "user_id", None) or "").strip().lower() == owner_lower
            and bool((getattr(a, "telegram_chat_id", None) or "").strip() or (user_prof.get("telegram_chat_id") or "").strip())
        ]
        if not any(a is alert or (cur_id and str(getattr(a, "id", "") or "") == cur_id) for a in candidates):
            candidates.append(alert)
        eligible = sorted(
            candidates,
            key=lambda a: (str(getattr(a, "created_at", "") or ""), str(getattr(a, "id", "") or "")),
        )
        allowed_objs = eligible[:limit]
        if not any(a is alert or (cur_id and str(getattr(a, "id", "") or "") == cur_id) for a in allowed_objs):
            return ""
    except Exception:
        return effective_chat_id
    return effective_chat_id


async def evaluate_ready_alerts(client, ready_alerts: List[Any], current_time: float, job_label: str = "Alert Job") -> None:
    if not ready_alerts:
        return

    # Update last_checked_at pre-fetch to prevent any concurrent overlap
    for a in ready_alerts:
        a.last_checked_at = current_time

    # Group unique pairs to batch fetch concurrently
    unique_pairs = list({(a.exchange, a.symbol) for a in ready_alerts})
    tasks = [get_cached_price(client, ex, sym) for ex, sym in unique_pairs]
    results = await asyncio.gather(*tasks, return_exceptions=True)

    prices: Dict[str, float] = {}
    for (ex, sym), price in zip(unique_pairs, results):
        if isinstance(price, (int, float)) and price > 0:
            prices[f"{ex.lower()}:{normalize_symbol(sym)}"] = float(price)

    updated = False

    async def _process(alert):
        nonlocal updated
        key = f"{alert.exchange.lower()}:{normalize_symbol(alert.symbol)}"
        current_price = prices.get(key)

        if current_price is None:
            # retry ~5s later instead of waiting a full interval
            alert.last_checked_at = current_time - max(0, alert.check_interval_seconds - 5)
            return

        cached_entry = PRICE_CACHE.get(key)
        cached_meta = cached_entry[2] if (cached_entry and len(cached_entry) > 2 and isinstance(cached_entry[2], dict)) else {}

        data_freq = cached_meta.get('data_frequency')
        if not data_freq:
            from app.markets.global_stocks import FredAdapter
            clean_s = alert.symbol.upper().strip()
            data_freq = FredAdapter.get_series_frequency(clean_s)
        if not data_freq and cached_meta.get('category') == 'macro':
            data_freq = 'weekly' if alert.symbol == 'WALCL' else ('monthly' if alert.symbol in ('UNRATE', 'CPIAUCSL', 'M2SL', 'FEDFUNDS') else 'daily')

        as_of = cached_meta.get('asOf')
        if as_of and isinstance(as_of, (int, float)) and is_data_stale(as_of, data_freq, current_time):
            cached_meta['is_stale'] = True

        # 0. Rule 5 Alert Guard: Never trigger alerts on stale, carried-over, closed, or untraded market data
        if (cached_meta.get('alert_eligible') is False or 
            cached_meta.get('carried_over') is True or 
            cached_meta.get('is_stale') is True or 
            cached_meta.get('state') in ['CARRIED_OVER', 'STALE', 'CLOSED', 'NO_TRADE_TODAY', 'closed', 'no_trade_today', 'no_data']):
            return

        # 1. Closed-Market Policy (Option B):
        if as_of is not None and isinstance(as_of, (int, float)):
            m_state = cached_meta.get('state')
            delay_thresh = 60 * 86400.0 if data_freq == 'monthly' else (21 * 86400.0 if data_freq == 'weekly' else (7 * 86400.0 if data_freq == 'daily' else 900.0))
            if m_state == 'REGULAR' and (time.time() - as_of) > delay_thresh:
                cached_meta['is_delayed'] = True

            last_asof = getattr(alert, 'last_eval_asof', None)
            if last_asof is not None and last_asof == as_of:
                return
            alert.last_eval_asof = as_of

        # Determine effective target parameters
        cond_type = getattr(alert, 'condition_type', 'priceThreshold') or 'priceThreshold'
        pct = getattr(alert, 'percent', None)
        delta_abs = getattr(alert, 'delta_absolute', None)
        base_p = getattr(alert, 'base_price', None)
        old_base_p = base_p
        old_eval_price = getattr(alert, 'last_eval_price', None)
        upper_t = getattr(alert, 'upper_target_price', None)
        lower_t = getattr(alert, 'lower_target_price', None)
        eff_cond = (alert.condition or 'ABOVE').upper()

        special_bourse_result = None
        if cached_meta.get('category') == 'iran_bourse':
            # IB-8 & Phase 21: price_field, daily base (yesterday), and queue/volume alerts
            from app.markets.iran_bourse.alert_rules import (
                evaluate_special_alert,
                is_bourse_special_alert,
                rule_inputs,
            )
            if is_bourse_special_alert(alert):
                special_bourse_result = evaluate_special_alert(alert, current_price, cached_meta)
            else:
                current_price, cond_type, pct, base_p = rule_inputs(alert, current_price, cached_meta, cond_type, pct, base_p)

        if special_bourse_result is not None:
            triggered, is_above, triggered_target = special_bourse_result
            triggered_note = alert.note
        else:
            eff_target = alert.target_price
            eff_upper = upper_t
            eff_lower = lower_t

            if cond_type == 'percentChange' and pct is not None and pct > 0 and base_p and base_p > 0:
                eff_upper = base_p * (1.0 + pct / 100.0)
                eff_lower = base_p * (1.0 - pct / 100.0)
                if eff_cond in ['BOTHSIDES', 'BOTH']:
                    eff_target = eff_upper if current_price >= base_p else eff_lower
                elif eff_cond == 'BELOW':
                    eff_target = eff_lower
                else:
                    eff_target = eff_upper
            elif cond_type == 'absolutePriceChange' and delta_abs is not None and delta_abs > 0 and base_p and base_p > 0:
                eff_upper = base_p + delta_abs
                eff_lower = base_p - delta_abs
                if eff_cond in ['BOTHSIDES', 'BOTH']:
                    eff_target = eff_upper if current_price >= base_p else eff_lower
                elif eff_cond == 'BELOW':
                    eff_target = eff_lower
                else:
                    eff_target = eff_upper
            elif eff_upper is not None and eff_lower is not None:
                eff_target = eff_upper if current_price >= ((eff_upper + eff_lower) / 2.0) else eff_lower

            # 2. Level-Crossing Guard (Edge-Trigger Hysteresis across ALL markets):
            is_fresh_alert = (getattr(alert, 'last_eval_price', None) is None)
            if is_fresh_alert:
                alert.last_eval_price = current_price
                is_initially_triggered = False
                if eff_upper is not None and eff_lower is not None and eff_cond in ['BOTHSIDES', 'BOTH']:
                    is_initially_triggered = (current_price >= eff_upper or current_price <= eff_lower)
                elif eff_cond == 'ABOVE' and current_price >= eff_target:
                    is_initially_triggered = True
                elif eff_cond == 'BELOW' and current_price <= eff_target:
                    is_initially_triggered = True

                if is_initially_triggered:
                    # Edge Guard: only arm for crossing if the alert was restored
                    # from a previous session (last_eval_price was not None) or
                    # explicitly synced with waiting_for_cross=True. For a freshly
                    # created alert (is_fresh_alert is True and waiting_for_cross
                    # is False), trigger immediately instead of waiting for a cross.
                    if is_fresh_alert and not getattr(alert, 'waiting_for_cross', False):
                        # Fresh alert: fall through to trigger below.
                        pass
                    else:
                        alert.waiting_for_cross = True
                        print(f"🛡️ [Edge Guard] {alert.symbol} ({alert.exchange}): initial price {current_price} already meets target {eff_target}. Armed for crossing.")
                        return

            # If waiting for price to cross to the non-triggered side first:
            if getattr(alert, 'waiting_for_cross', False):
                if eff_upper is not None and eff_lower is not None and eff_cond in ['BOTHSIDES', 'BOTH']:
                    if current_price < eff_upper and current_price > eff_lower:
                        alert.waiting_for_cross = False
                        print(f"🎯 [Edge Armed] {alert.symbol} entered corridor between {eff_lower} and {eff_upper} ({current_price}).")
                elif eff_cond == 'ABOVE' and current_price < eff_target:
                    alert.waiting_for_cross = False
                    print(f"🎯 [Edge Armed] {alert.symbol} dipped below {eff_target} ({current_price}). Ready to trigger on upward crossing.")
                elif eff_cond == 'BELOW' and current_price > eff_target:
                    alert.waiting_for_cross = False
                    print(f"🎯 [Edge Armed] {alert.symbol} rose above {eff_target} ({current_price}). Ready to trigger on downward crossing.")
                alert.last_eval_price = current_price
                return

            alert.last_eval_price = current_price

            triggered = False
            is_above = True
            triggered_target = eff_target
            triggered_note = alert.note

            if eff_upper is not None and eff_lower is not None and eff_cond in ['BOTHSIDES', 'BOTH']:
                if current_price >= eff_upper:
                    triggered = True
                    is_above = True
                    triggered_target = eff_upper
                    triggered_note = getattr(alert, 'upper_note', None) or alert.note
                elif current_price <= eff_lower:
                    triggered = True
                    is_above = False
                    triggered_target = eff_lower
                    triggered_note = getattr(alert, 'lower_note', None) or alert.note
            elif eff_cond == 'ABOVE' and current_price >= eff_target:
                triggered = True
                is_above = True
                triggered_target = eff_target
                triggered_note = getattr(alert, 'upper_note', None) or alert.note
            elif eff_cond == 'BELOW' and current_price <= eff_target:
                triggered = True
                is_above = False
                triggered_target = eff_target
                triggered_note = getattr(alert, 'lower_note', None) or alert.note

        if triggered:
            async with _db_lock:
                last_trig = getattr(alert, 'last_triggered_at', 0.0)
                is_one_shot = getattr(alert, 'trigger_mode', 'oneShot') == 'oneShot'
                min_cooldown = max(30.0, float(alert.check_interval_seconds))

                if is_one_shot:
                    if not alert.is_active or last_trig > 0:
                        return
                else:
                    if (current_time - last_trig) < min_cooldown:
                        return

                alert.last_triggered_at = current_time
                if is_one_shot:
                    alert.is_active = False
                elif (
                    cond_type == 'absolutePriceChange'
                    and delta_abs is not None
                    and delta_abs > 0
                    and cached_meta.get('category') != 'iran_bourse'
                ):
                    # Roll anchor to latest triggered price so next alert fires after another +/- delta_abs move
                    alert.base_price = current_price
                    if eff_cond == 'BELOW':
                        alert.target_price = max(0.0, current_price - delta_abs)
                    else:
                        alert.target_price = current_price + delta_abs
                    alert.waiting_for_cross = False
                updated = True

            METRICS["total_triggers"] += 1
            print(f"🔔 [TRIGGER] {alert.symbol} @ {current_price} (Target: {triggered_target})")

            emoji = '🟢' if is_above else '🔴'
            arrow = '▲' if is_above else '▼'
            sign = '+' if is_above else '-'

            # Compute the effective Telegram chat id & language once before formatting push + Telegram.
            user_prof = USER_PROFILES_DB.get(alert.user_id.lower(), {})
            effective_chat_id = _resolve_telegram_chat_id_for_alert(alert, user_prof)
            from app.i18n import resolve_user_lang, t as i18n_t
            user_lang = resolve_user_lang(alert=alert, user_profile=user_prof, default="en")

            display_symbol = alert.symbol
            bourse_display = None
            bourse_extra = {}
            is_bourse = cached_meta.get('category') == 'iran_bourse'
            if is_bourse:
                # IB-10: Persian name + Rial text; payload carries id, ticker, name
                from app.markets.iran_bourse.messages import trigger_display, trigger_payload, format_rial, format_shares
                bourse_display = trigger_display(alert, cached_meta, current_price)
                bourse_extra = trigger_payload(alert, cached_meta)
                display_symbol = bourse_display[0]
            pct_ref = (
                (base_p if (base_p and base_p > 0) else old_base_p)
                if cond_type in ('absolutePriceChange', 'percentChange')
                else triggered_target
            )
            if pct_ref and pct_ref > 0:
                diff_pct = abs(((current_price - pct_ref) / pct_ref) * 100.0)
                pct_str = format_percent_display(diff_pct, sign=sign)
            else:
                pct_str = ""

            counter = (getattr(alert, 'counter_currency', '') or '').strip().upper()
            sym_clean = (alert.symbol or '').strip().upper()
            is_tmn_market = counter in ('TMN', 'IRT', 'RLS') or sym_clean.endswith(('TMN', 'IRT', 'RLS')) or getattr(alert, 'exchange', '').lower() in ('tse', 'iran_market')
            price_formatted = bourse_display[1] if bourse_display else format_display_price(current_price, currency_prefix="$", is_tmn=is_tmn_market, tmn_label="تومان")
            if bourse_display is None and '/' not in display_symbol:
                for quote in ['USDT', 'USDC', 'BUSD', 'FDUSD', 'EUR', 'USD', 'TMN', 'IRT', 'BTC', 'ETH']:
                    if display_symbol.endswith(quote):
                        base = display_symbol[:-len(quote)]
                        display_symbol = f"{base}/{quote}"
                        break

            push_prev_price = (
                (base_p if (base_p and base_p > 0) else old_base_p)
                if cond_type in ('absolutePriceChange', 'percentChange')
                else (old_eval_price if (old_eval_price and old_eval_price > 0) else old_base_p)
            )

            short_symbol = _shorten_push_symbol(
                display_symbol,
                ticker=bourse_extra.get("ticker", "") if is_bourse else "",
                category="iran_bourse" if is_bourse else "",
            )

            if is_bourse and bourse_display is not None:
                if cond_type in ('queueBuy', 'queueSell'):
                    title = f"{emoji} {short_symbol} · {bourse_display[1]}"
                elif cond_type == 'volumeAbove':
                    title = f"📊 {short_symbol} · {bourse_display[1]}"
                elif cond_type == 'absolutePriceChange':
                    diff_val = (current_price - push_prev_price) if (push_prev_price and push_prev_price > 0) else ((delta_abs or 0.0) * (1.0 if is_above else -1.0))
                    d_sign = '+' if diff_val >= 0 else '-'
                    d_fmt = format_rial(abs(diff_val), lang="en" if user_lang == "en" else "fa")
                    title = f"{emoji} {short_symbol} {d_sign}{d_fmt} {price_formatted} {arrow}"
                elif cond_type == 'percentChange':
                    title = f"{emoji} {short_symbol} {pct_str} {price_formatted} {arrow}".replace('  ', ' ')
                else:
                    title = f"{emoji} {short_symbol} {price_formatted} {arrow}"
            elif cond_type == 'absolutePriceChange':
                diff_val = (current_price - push_prev_price) if (push_prev_price and push_prev_price > 0) else ((delta_abs or 0.0) * (1.0 if is_above else -1.0))
                d_sign = '+' if diff_val >= 0 else '-'
                d_fmt = format_display_price(abs(diff_val), currency_prefix="$", is_tmn=is_tmn_market, tmn_label="تومان")
                title = f"{emoji} {short_symbol} {d_sign}{d_fmt} {price_formatted} {arrow}"
            elif cond_type == 'percentChange':
                title = f"{emoji} {short_symbol} {pct_str} {price_formatted} {arrow}".replace('  ', ' ')
            elif cond_type == 'volumeChange':
                title = f"📊 {short_symbol} Vol {pct_str} {price_formatted}".replace('  ', ' ').strip()
            else:
                title = f"{emoji} {short_symbol} {price_formatted} {arrow}"

            exchange_name = get_exchange_display_name(alert.exchange)
            resolved_source = cached_meta.get('source')
            source_badge = f" [via {resolved_source}]" if (resolved_source and alert.exchange.lower() not in resolved_source.lower()) else ""

            body_lines: List[str] = []
            # Priority #1 at the start of line 2: user's custom note
            if triggered_note and triggered_note.strip():
                clean_note = triggered_note.strip()
                if not clean_note.startswith('📝'):
                    clean_note = f"📝 {clean_note}"
                body_lines.append(clean_note)

            # Concise, sentence-free condition specs
            spec_parts: List[str] = []
            t_lbl = i18n_t(user_lang, "push_target_label")
            p_lbl = i18n_t(user_lang, "push_prev_label")
            s_lbl = i18n_t(user_lang, "push_step_label")
            q_lbl = i18n_t(user_lang, "push_queue_label")

            def _fmt_price_chip(v: float) -> str:
                if is_bourse:
                    return format_rial(v, lang="en" if user_lang == "en" else "fa")
                return format_display_price(v, currency_prefix="$", is_tmn=is_tmn_market, tmn_label="تومان")

            if cond_type == 'absolutePriceChange':
                if delta_abs and delta_abs > 0:
                    spec_parts.append(f"📏 {s_lbl}: {_fmt_price_chip(delta_abs)}")
                if push_prev_price and push_prev_price > 0 and abs(push_prev_price - current_price) > 1e-8:
                    spec_parts.append(f"📊 {p_lbl}: {_fmt_price_chip(push_prev_price)}")
            elif cond_type == 'percentChange':
                if pct and pct > 0:
                    spec_parts.append(f"🎯 {t_lbl}: {pct:g}%")
                if push_prev_price and push_prev_price > 0 and abs(push_prev_price - current_price) > 1e-8:
                    spec_parts.append(f"📊 {p_lbl}: {_fmt_price_chip(push_prev_price)}")
            elif cond_type == 'volumeAbove' and is_bourse:
                if getattr(alert, 'target_price', None) and alert.target_price > 0:
                    spec_parts.append(f"🎯 {t_lbl}: {format_shares(alert.target_price, 'en' if user_lang == 'en' else 'fa')}")
            elif cond_type in ('queueBuy', 'queueSell') and is_bourse:
                q_key = 'best_bid' if cond_type == 'queueBuy' else 'best_ask'
                q_obj = cached_meta.get(q_key)
                if isinstance(q_obj, dict) and q_obj.get('volume'):
                    spec_parts.append(f"📦 {q_lbl}: {format_shares(q_obj['volume'], 'en' if user_lang == 'en' else 'fa')}")
            else:
                if triggered_target and triggered_target > 0:
                    spec_parts.append(f"🎯 {t_lbl}: {_fmt_price_chip(triggered_target)}")
                if push_prev_price and push_prev_price > 0 and abs(push_prev_price - current_price) > 1e-8:
                    spec_parts.append(f"📊 {p_lbl}: {_fmt_price_chip(push_prev_price)}")

            if spec_parts:
                body_lines.append(" · ".join(spec_parts))
            body_lines.append(f"🏛️ {exchange_name}{source_badge}")
            body = "\n".join(body_lines)

            # 1. Durable FCM push
            effective_sound = (
                (getattr(alert, 'upper_sound', None) if is_above else getattr(alert, 'lower_sound', None))
                or alert.sound
                or "alarm_siren"
            )
            push_payload = {
                "alert_id": alert.id,
                "exchange": str(getattr(alert, "exchange", "") or ""),
                "symbol": display_symbol,
                "market_symbol": str(getattr(alert, "market_symbol", None) or getattr(alert, "symbol", "") or ""),
                "condition_type": str(cond_type),
                "direction": "above" if is_above else "below",
                "counter_currency": "IRR" if is_bourse else ("TMN" if is_tmn_market else counter),
                "price": format_exact_decimal(current_price),
                "note": (triggered_note if triggered_note else alert.note) or "",
                "sound_enabled": "true" if alert.sound_enabled else "false",
                "vibration_enabled": "true" if alert.vibration_enabled else "false",
                "flash_enabled": "true" if alert.flash_enabled else "false",
                "tts_enabled": "true" if alert.tts_enabled else "false",
                "sound": effective_sound,
                **bourse_extra,
            }
            if triggered_target and triggered_target > 0:
                push_payload.setdefault('target_value', format_exact_decimal(triggered_target))
            if push_prev_price and push_prev_price > 0:
                push_payload.setdefault('previous_price', format_exact_decimal(push_prev_price))
            if old_base_p and old_base_p > 0:
                push_payload.setdefault('baseline_price', format_exact_decimal(old_base_p))
            if cond_type == 'absolutePriceChange' and delta_abs and delta_abs > 0:
                push_payload.setdefault('delta_absolute', format_exact_decimal(delta_abs))
            if cond_type == 'percentChange' and pct and pct > 0:
                push_payload.setdefault('percent', format_exact_decimal(pct))
            if is_bourse:
                if cond_type == 'queueBuy' and isinstance(cached_meta.get('best_bid'), dict) and cached_meta['best_bid'].get('volume'):
                    push_payload.setdefault('volume', str(int(round(float(cached_meta['best_bid']['volume'])))))
                elif cond_type == 'queueSell' and isinstance(cached_meta.get('best_ask'), dict) and cached_meta['best_ask'].get('volume'):
                    push_payload.setdefault('volume', str(int(round(float(cached_meta['best_ask']['volume'])))))
            await enqueue_alert_push(
                alert,
                title,
                body,
                push_payload,
                fallback_chat_id=effective_chat_id or None
            )

            # 2. Exact Telegram Notification (localized to user language)
            if effective_chat_id:
                tg_prev_price = push_prev_price
                tg_msg = format_telegram_history_card(
                    alert=alert,
                    current_price=current_price,
                    triggered_target=triggered_target,
                    previous_price=tg_prev_price,
                    cached_meta=cached_meta,
                    custom_note=triggered_note,
                    lang=user_lang,
                )
                _spawn(send_telegram_alert(client, effective_chat_id, tg_msg))

            # 3. Optional Webhook with SSRF Protection
            if alert.webhook_url:
                hook_data = {
                    "event": "price_alert_triggered",
                    "alert_id": alert.id,
                    "symbol": display_symbol,
                    "price": current_price,
                    "target_price": alert.target_price,
                    "condition": alert.condition,
                    "timestamp": datetime.now(timezone.utc).isoformat(),
                    **bourse_extra,
                }
                _spawn(send_webhook_alert(client, alert.webhook_url, hook_data))

    for alert in ready_alerts:
        try:
            await _process(alert)
        except Exception as e:
            print(f"❌ [{job_label}] {alert.id} {alert.symbol}: {e}")

    if updated:
        await save_alerts_to_disk_async(ALERTS_DB)


async def check_alerts_job(skip_crypto: Optional[bool] = None):
    """
    Main Price Alerts Evaluation Job (2s cadence).
    Evaluates active price alerts.
    Under Phase 7 (Stage B - CRYPTO_STAGE_B_ENABLED / CRYPTO_DEDICATED_JOB),
    the scheduler passes skip_crypto=True so crypto alerts are handled with sub-second
    accuracy by check_crypto_alerts_job, while direct calls and unit tests retain full compatibility.
    """
    client = state.http_client
    if client is None:
        return

    current_time = time.time()
    METRICS["last_check_ts"] = current_time
    METRICS["total_checks"] = METRICS.get("total_checks", 0) + 1

    active_alerts = [
        a for a in ALERTS_DB
        if a.is_active and getattr(a, 'alert_nature', 'price') == 'price' and (
            a.target_price > 0 or 
            (a.upper_target_price is not None and a.upper_target_price > 0) or 
            (a.lower_target_price is not None and a.lower_target_price > 0) or
            (a.percent is not None and a.percent > 0 and (a.base_price or 0) > 0) or
            (getattr(a, 'condition_type', '') == 'absolutePriceChange' and (getattr(a, 'delta_absolute', None) or 0) > 0 and (a.base_price or 0) > 0) or
            (a.exchange.lower() == 'tsetmc' and getattr(a, 'condition_type', '') in ('queueBuy', 'queueSell', 'volumeAbove'))
        ) and a.exchange.lower() not in ['timer', 'local', 'clock', 'none']
    ]

    # Phase 7 (Stage B): If explicitly instructed to skip crypto (as done by scheduler job),
    # skip crypto alerts in this evaluation cycle so they are handled exclusively by the 1s job.
    if skip_crypto is True:
        active_alerts = [
            a for a in active_alerts
            if resolve_symbol_category(a.exchange, a.symbol) != 'crypto'
        ]

    ready_alerts = [
        a for a in active_alerts
        if (current_time - a.last_checked_at) >= a.check_interval_seconds
        and is_market_open(a.exchange, a.symbol)
    ]

    await evaluate_ready_alerts(client, ready_alerts, current_time, job_label="Alert Job")


async def check_crypto_alerts_job():
    """
    Phase 7 (Stage B) Dedicated Real-Time Crypto Evaluation Job (1s cadence).
    Dedicated strictly to crypto alerts.
    Shares identical cooldowns, one-shot semantics, outbox, and notifications with zero copied logic.
    """
    client = state.http_client
    if client is None:
        return

    current_time = time.time()
    METRICS["last_crypto_check_ts"] = current_time
    METRICS["total_crypto_checks"] = METRICS.get("total_crypto_checks", 0) + 1

    crypto_active_alerts = [
        a for a in ALERTS_DB
        if a.is_active and getattr(a, 'alert_nature', 'price') == 'price' and (
            a.target_price > 0 or 
            (a.upper_target_price is not None and a.upper_target_price > 0) or 
            (a.lower_target_price is not None and a.lower_target_price > 0) or
            (a.percent is not None and a.percent > 0 and (a.base_price or 0) > 0) or
            (getattr(a, 'condition_type', '') == 'absolutePriceChange' and (getattr(a, 'delta_absolute', None) or 0) > 0 and (a.base_price or 0) > 0)
        ) and a.exchange.lower() not in ['timer', 'local', 'clock', 'none']
        and resolve_symbol_category(a.exchange, a.symbol) == 'crypto'
    ]

    ready_alerts = [
        a for a in crypto_active_alerts
        if (current_time - a.last_checked_at) >= a.check_interval_seconds
        and is_market_open(a.exchange, a.symbol)
    ]

    await evaluate_ready_alerts(client, ready_alerts, current_time, job_label="Crypto 1s Job")


async def check_macro_alerts_job():
    """
    Daily Macro Alerts Evaluation Job (Phase 6 / v2.9.1):
    Runs daily on scheduler (distinct from the 2s price alert job).
    Evaluates alerts where alert_nature == 'macro'.
    Supported conditions:
    1. «مقدار جدید منتشر شد» (NEW_RELEASE, NEW_VALUE, newRelease):
       Triggers when a new macro observation release date or value is published.
    2. «از آستانه رد شد» (THRESHOLD_CROSS, ABOVE, BELOW, thresholdCross):
       Triggers when published macro indicator crosses/meets the threshold.
    """
    client = state.http_client
    if client is None:
        return

    current_time = time.time()
    METRICS["total_macro_checks"] = METRICS.get("total_macro_checks", 0) + 1

    macro_alerts = [
        a for a in ALERTS_DB
        if a.is_active and getattr(a, 'alert_nature', 'price') == 'macro'
        and a.exchange.lower() not in ['timer', 'local', 'clock', 'none']
    ]

    if not macro_alerts:
        return

    for a in macro_alerts:
        a.last_checked_at = current_time

    unique_pairs = list({(a.exchange, a.symbol) for a in macro_alerts})
    macro_data: Dict[str, Tuple[Optional[float], List[Dict[str, Any]]]] = {}

    for ex, sym in unique_pairs:
        try:
            price, traces = await fetch_price_with_trace(client, ex, sym, collect_all_traces=False)
            macro_data[f"{ex.lower()}:{normalize_symbol(sym)}"] = (price, traces)
        except Exception as e:
            print(f"❌ [Macro Job Fetch Error] {ex}:{sym}: {e}")

    updated = False

    async def _process_macro(alert):
        nonlocal updated
        key = f"{alert.exchange.lower()}:{normalize_symbol(alert.symbol)}"
        data_entry = macro_data.get(key)
        if not data_entry:
            return
        price, traces = data_entry
        if price is None:
            return

        meta = traces[0] if (traces and isinstance(traces[0], dict)) else {}
        as_of = meta.get('asOf')
        release_date = meta.get('date') or (str(as_of) if as_of else None)
        source = meta.get('source') or 'Macro Provider'
        currency = meta.get('currency') or '%'

        cond = (alert.condition or 'NEW_RELEASE').strip().upper()
        cond_type = str(getattr(alert, 'condition_type', '') or '').strip()

        is_new_release = (
            cond in ('NEW_RELEASE', 'NEW_VALUE', 'NEW_RELEASE_PUBLISHED', 'RELEASE', 'مقدار جدید منتشر شد')
            or cond_type in ('newRelease', 'macroRelease', 'new_release')
        )

        triggered = False
        trigger_reason = ""

        if is_new_release:
            # Baseline initialization on first run:
            if getattr(alert, 'last_macro_release_date', None) is None and getattr(alert, 'last_macro_value', None) is None:
                alert.last_macro_value = price
                alert.last_macro_release_date = str(release_date) if release_date else None
                alert.last_eval_price = price
                alert.last_eval_asof = as_of
                print(f"🛡️ [Macro Armed] {alert.symbol} initialized with baseline {price} (date: {release_date}).")
                return

            # Check if a new release arrived:
            has_new_date = bool(release_date and alert.last_macro_release_date and str(release_date) != alert.last_macro_release_date)
            has_new_asof = bool(as_of and alert.last_eval_asof and as_of > alert.last_eval_asof)
            has_new_val = bool(alert.last_macro_value is not None and abs(price - alert.last_macro_value) > 1e-6)

            if has_new_date or has_new_asof or has_new_val:
                triggered = True
                trigger_reason = f"مقدار جدید منتشر شد: {price} {currency}"
                if release_date:
                    trigger_reason += f" (تاریخ: {release_date})"
        else:
            # Condition: «از آستانه رد شد» (THRESHOLD_CROSS / ABOVE / BELOW)
            target = alert.target_price
            if getattr(alert, 'last_eval_price', None) is None:
                alert.last_eval_price = price
                alert.last_macro_value = price
                alert.last_macro_release_date = str(release_date) if release_date else None
                alert.last_eval_asof = as_of
                is_initially_at_target = False
                if cond in ('BELOW',) and price <= target:
                    is_initially_at_target = True
                elif price >= target:
                    is_initially_at_target = True

                if is_initially_at_target:
                    alert.waiting_for_cross = True
                    print(f"🛡️ [Macro Edge Guard] {alert.symbol}: initial value {price} already at target {target}. Armed for crossing.")
                    return

            if getattr(alert, 'waiting_for_cross', False):
                if cond in ('BELOW',) and price > target:
                    alert.waiting_for_cross = False
                    print(f"🎯 [Macro Edge Armed] {alert.symbol} rose above target {target} ({price}). Ready to trigger on downward crossing.")
                elif price < target:
                    alert.waiting_for_cross = False
                    print(f"🎯 [Macro Edge Armed] {alert.symbol} dipped below target {target} ({price}). Ready to trigger on upward crossing.")
                alert.last_eval_price = price
                return

            if cond in ('BELOW',) and price <= target:
                triggered = True
                trigger_reason = f"نزول به زیر آستانه {target} (مقدار: {price} {currency})"
            elif price >= target:
                triggered = True
                trigger_reason = f"عبور از آستانه {target} (مقدار: {price} {currency})"

        if triggered:
            prev_macro_val = getattr(alert, 'last_macro_value', None)
            if prev_macro_val is None:
                prev_macro_val = getattr(alert, 'last_eval_price', None)
            if is_new_release:
                macro_is_upward = (prev_macro_val is None or price >= prev_macro_val)
            else:
                macro_is_upward = (cond not in ('BELOW',))
            effective_macro_sound = (
                (getattr(alert, 'upper_sound', None) if macro_is_upward else getattr(alert, 'lower_sound', None))
                or alert.sound
                or "alarm_siren"
            )
            async with _db_lock:
                is_one_shot = getattr(alert, 'trigger_mode', 'oneShot') == 'oneShot'
                alert.last_triggered_at = current_time
                alert.last_eval_price = price
                alert.last_macro_value = price
                alert.last_macro_release_date = str(release_date) if release_date else None
                alert.last_eval_asof = as_of
                if is_one_shot:
                    alert.is_active = False
                updated = True

            unit_str = str(currency or '').strip()
            val_fmt = f"{price}{unit_str}" if unit_str == '%' else f"{price} {unit_str}".strip()
            macro_arrow = '▲' if macro_is_upward else '▼'

            user_prof = USER_PROFILES_DB.get(alert.user_id.lower(), {})
            from app.i18n import resolve_user_lang, t as i18n_t
            user_lang = resolve_user_lang(alert=alert, user_profile=user_prof, default="en")

            t_lbl = i18n_t(user_lang, "push_target_label")
            p_lbl = i18n_t(user_lang, "push_prev_label")

            if is_new_release:
                prev_fmt = (
                    f"{prev_macro_val}{unit_str}" if unit_str == '%' else f"{prev_macro_val} {unit_str}".strip()
                ) if (prev_macro_val is not None) else ""
                reason_parts = [val_fmt]
                if prev_fmt:
                    reason_parts.append(f"{p_lbl}: {prev_fmt}")
                if release_date:
                    reason_parts.append(str(release_date))
                trigger_reason = " · ".join(reason_parts)
            else:
                tgt_fmt = f"{alert.target_price}{unit_str}" if unit_str == '%' else f"{alert.target_price} {unit_str}".strip()
                trigger_reason = f"{macro_arrow} {val_fmt} · 🎯 {t_lbl}: {tgt_fmt}"

            METRICS["total_macro_triggers"] = METRICS.get("total_macro_triggers", 0) + 1
            print(f"🔔 [MACRO TRIGGER] {alert.symbol}: {trigger_reason}")

            short_macro = _shorten_push_symbol(alert.symbol)
            title = f"📊 {short_macro} · {val_fmt} {macro_arrow}".strip()
            body_lines: List[str] = []
            # Priority #1 at the start of line 2: user's custom note
            if alert.note and alert.note.strip():
                clean_n = alert.note.strip()
                if not clean_n.startswith('📝'):
                    clean_n = f"📝 {clean_n}"
                body_lines.append(clean_n)

            macro_specs: List[str] = []
            if not is_new_release and alert.target_price is not None and alert.target_price > 0:
                tgt_fmt = f"{alert.target_price}{unit_str}" if unit_str == '%' else f"{alert.target_price} {unit_str}".strip()
                macro_specs.append(f"🎯 {t_lbl}: {tgt_fmt}")
            if prev_macro_val is not None and abs(price - prev_macro_val) > 1e-8:
                prev_fmt = f"{prev_macro_val}{unit_str}" if unit_str == '%' else f"{prev_macro_val} {unit_str}".strip()
                macro_specs.append(f"📊 {p_lbl}: {prev_fmt}")
            if release_date:
                macro_specs.append(f"📅 {release_date}")
            if macro_specs:
                body_lines.append(" · ".join(macro_specs))
            body_lines.append(f"🏛️ {source}")
            body = "\n".join(body_lines)

            # Compute the effective Telegram chat id once, before both the
            # FCM enqueue (for ack-failure fallback) and the Telegram send.
            effective_chat_id = _resolve_telegram_chat_id_for_alert(alert, user_prof)

            # 1. FCM Push
            macro_payload = {
                "alert_id": alert.id,
                "exchange": getattr(alert, "exchange", "macro") or "macro",
                "symbol": alert.symbol,
                "market_symbol": alert.symbol,
                "counter_currency": str(currency or ""),
                "condition_type": getattr(alert, "condition_type", "newRelease" if is_new_release else "priceThreshold") or "priceThreshold",
                "direction": "above" if macro_is_upward else "below",
                "price": format_exact_decimal(price),
                "previous_price": format_exact_decimal(prev_macro_val) if (prev_macro_val is not None and prev_macro_val > 0) else "",
                "note": alert.note or "",
                "sound_enabled": "true" if alert.sound_enabled else "false",
                "vibration_enabled": "true" if alert.vibration_enabled else "false",
                "tts_enabled": "true" if alert.tts_enabled else "false",
                "sound": effective_macro_sound,
                "nature": "macro"
            }
            if not is_new_release and getattr(alert, "target_price", None) and alert.target_price > 0:
                macro_payload["target_value"] = format_exact_decimal(alert.target_price)
            await enqueue_alert_push(
                alert,
                title,
                body,
                macro_payload,
                fallback_chat_id=effective_chat_id or None
            )

            # 2. Telegram (localized to user language)
            if effective_chat_id:
                tg_msg = format_telegram_macro_history_card(
                    symbol=alert.symbol,
                    price=price,
                    source=source,
                    trigger_reason=trigger_reason,
                    release_date=release_date,
                    note=alert.note,
                    lang=user_lang,
                )
                _spawn(send_telegram_alert(client, effective_chat_id, tg_msg))

            # 3. Webhook
            if alert.webhook_url:
                hook_data = {
                    "event": "macro_alert_triggered",
                    "alert_id": alert.id,
                    "symbol": alert.symbol,
                    "price": price,
                    "target_price": alert.target_price,
                    "condition": alert.condition,
                    "trigger_reason": trigger_reason,
                    "release_date": release_date,
                    "source": source,
                    "timestamp": datetime.now(timezone.utc).isoformat()
                }
                _spawn(send_webhook_alert(client, alert.webhook_url, hook_data))

    for alert in macro_alerts:
        try:
            await _process_macro(alert)
        except Exception as e:
            print(f"❌ [Macro Alert Job] {alert.id} {alert.symbol}: {e}")

    if updated:
        await save_alerts_to_disk_async(ALERTS_DB)

