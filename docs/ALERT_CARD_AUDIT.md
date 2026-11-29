# Alert Card Audit (Phase 29a)

> **Scope**: Audit-only report for Phase 29 (`AlertRow` trust status dot and "last checked" line). Zero production code changes.
> **Date**: 2026-11-29

---

## 1. Exact JSON Fields Returned by `GET /api/alerts/{user_id}`

### Server contract
- **Endpoint**: `GET /api/alerts/{user_id}` (alias `GET /alerts/{user_id}`) in `app/routes/alerts.py:547-591`.
- **Response model**: `List[AlertPublic]` (`app/models.py:80-132`, **51 fields total**).
- **Serialization helper**: `_to_alert_public(alert)` (`app/routes/alerts.py:87-96`):
  - Copies `Alert` fields via `model_dump()` / `dict()`.
  - Always strips `fcm_token` (`data.pop("fcm_token", None)`).
  - Dynamically populates `current_volume` via `current_volume_for_alert(alert)` when `alert.exchange == "tsetmc"`; sets `current_volume = None` for all other exchanges.
- **Guest filter (`user_default`)**: `app/routes/alerts.py:562-564` requires query param `?fcm_token=...` for `user_default`; without it, the endpoint returns `[]`.

### Complete `AlertPublic` field reference (51 fields)

| Field | Type | Default | Relevant to Phase 29 |
|---|---|---|---|
| `id` | `str` | required | Alert UUID |
| `ack_supported` | `bool` | `false` | |
| `user_id` | `str` | required | |
| `exchange` | `str` | required | e.g. `binance`, `global_stocks`, `tsetmc` |
| `symbol` | `str` | required | e.g. `BTCUSDT`, `AAPL`, numeric InsCode for `tsetmc` |
| `target_price` | `float` | `0.0` | |
| `condition` | `str` | `"ABOVE"` | |
| `condition_type` | `str \| null` | `"priceThreshold"` | |
| `direction` | `str \| null` | `"above"` | |
| `both_way_behavior` | `str \| null` | `"oco"` | |
| `percent` | `float \| null` | `null` | |
| `upper_target_price` | `float \| null` | `null` | |
| `upper_note` | `str \| null` | `null` | |
| `lower_target_price` | `float \| null` | `null` | |
| `lower_note` | `str \| null` | `null` | |
| `delta_absolute` | `float \| null` | `null` | |
| `volume_percent` | `float \| null` | `null` | |
| `base_price` | `float \| null` | `null` | |
| `base_volume` | `float \| null` | `null` | |
| `base_currency` | `str \| null` | `null` | |
| `counter_currency` | `str \| null` | `null` | |
| `market_symbol` | `str \| null` | `null` | |
| `language` | `str \| null` | `"fa"` | |
| `prefer_server_proxy` | `bool` | `false` | |
| `raw_rule` | `object \| null` | `null` | Embedded Flutter `AlertRule` JSON snapshot |
| `check_interval_seconds` | `int` | `180` | |
| `note` | `str \| null` | `null` | |
| `trigger_mode` | `str \| null` | `"oneShot"` | |
| `alert_nature` | `str \| null` | `"price"` | |
| `sound_enabled` | `bool` | `true` | |
| `vibration_enabled` | `bool` | `true` | |
| `flash_enabled` | `bool` | `false` | |
| `tts_enabled` | `bool` | `true` | |
| `sound` | `str \| null` | `"alarm_siren"` | |
| `telegram_chat_id` | `str \| null` | `null` | |
| `webhook_url` | `str \| null` | `null` | |
| `is_active` | `bool` | `true` | Used by `statusFor` (`paused` when `false`) |
| `created_at` | `str` | required | ISO-8601 UTC string |
| `last_checked_at` | `float` | `0.0` | **Phase 29c/29d/29e**: Unix epoch seconds; `0.0` = never checked |
| `last_triggered_at` | `float` | `0.0` | Unix epoch seconds; `0.0` = never triggered |
| `last_eval_asof` | `int \| null` | `null` | Server quote timestamp (`asof`) |
| `last_eval_price` | `float \| null` | `null` | Last evaluated price on server |
| `last_eval_volume` | `float \| null` | `null` | Last evaluated volume on server |
| `current_volume` | `float \| null` | `null` | Live volume overlay for `tsetmc` only |
| `waiting_for_cross` | `bool` | `false` | |
| `last_macro_release_date` | `str \| null` | `null` | |
| `last_macro_value` | `float \| null` | `null` | |
| `warning` | `str \| null` | `null` | |
| `needs_attention` | `bool \| null` | `null` | **Phase 29c/29d**: `true` when symbol/rule needs owner action |
| `needs_attention_reason` | `str \| null` | `null` | **Phase 29c/29d**: Human-readable reason shown on dot tap |
| `attention_notified_at` | `float \| null` | `null` | Unix epoch seconds when attention alert was sent |

### Sample Payloads (All IDs, Tokens, and Chat IDs Redacted)

#### 1.1 Bourse (`tsetmc`) — Observed Live Structure from `server360` (Redacted)
> Derived from the real `alerts_data.json` record on `server360` (matured/delisted bond `اخزا2104`), passed through `_to_alert_public` semantics (`fcm_token` stripped, `current_volume` attached). Real UUID, `telegram_chat_id`, and `symbol` InsCode are redacted.

```json
{
  "id": "<REDACTED_UUID>",
  "ack_supported": true,
  "user_id": "<REDACTED_USER_ID>",
  "exchange": "tsetmc",
  "symbol": "<REDACTED_INSCODE>",
  "target_price": 11000000.0,
  "condition": "ABOVE",
  "condition_type": "priceThreshold",
  "direction": "above",
  "both_way_behavior": "oco",
  "percent": null,
  "upper_target_price": null,
  "upper_note": null,
  "lower_target_price": null,
  "lower_note": null,
  "delta_absolute": null,
  "volume_percent": null,
  "base_price": null,
  "base_volume": null,
  "base_currency": "اخزا2104",
  "counter_currency": "IRR",
  "market_symbol": "<REDACTED_INSCODE>",
  "language": "fa",
  "prefer_server_proxy": true,
  "raw_rule": {
    "uuid": "<REDACTED_UUID>",
    "exchangeId": "tsetmc",
    "baseCurrency": "اخزا2104",
    "counterCurrency": "IRR",
    "marketSymbol": "<REDACTED_INSCODE>",
    "conditionType": "priceThreshold",
    "targetPrice": 11000000.0,
    "isActive": true
  },
  "check_interval_seconds": 180,
  "note": null,
  "trigger_mode": "oneShot",
  "alert_nature": "price",
  "sound_enabled": true,
  "vibration_enabled": true,
  "flash_enabled": false,
  "tts_enabled": true,
  "sound": "alarm_siren",
  "telegram_chat_id": "<REDACTED_CHAT_ID>",
  "webhook_url": null,
  "is_active": true,
  "created_at": "2026-11-28T07:15:00+00:00",
  "last_checked_at": 1795948470.0,
  "last_triggered_at": 0.0,
  "last_eval_asof": null,
  "last_eval_price": null,
  "last_eval_volume": null,
  "current_volume": null,
  "waiting_for_cross": false,
  "last_macro_release_date": null,
  "last_macro_value": null,
  "warning": null,
  "needs_attention": true,
  "needs_attention_reason": "unknown_symbol",
  "attention_notified_at": 1795940000.0
}
```

#### 1.2 Crypto (`binance`) — Schema-Exact Sample
> **Environment note**: This audit workspace does not have direct network access to `server360` to capture a live crypto record; the payload below is exact to `AlertPublic` (`app/models.py:80-132`) and `_to_alert_public` (`app/routes/alerts.py:87-96`). To replace with a live redacted dump from `server360`, run the snippet in Section 1.4.

```json
{
  "id": "<REDACTED_UUID>",
  "ack_supported": true,
  "user_id": "<REDACTED_USER_ID>",
  "exchange": "binance",
  "symbol": "BTCUSDT",
  "target_price": 100000.0,
  "condition": "ABOVE",
  "condition_type": "priceThreshold",
  "direction": "above",
  "both_way_behavior": "oco",
  "percent": null,
  "upper_target_price": null,
  "upper_note": null,
  "lower_target_price": null,
  "lower_note": null,
  "delta_absolute": null,
  "volume_percent": null,
  "base_price": 95000.0,
  "base_volume": null,
  "base_currency": "BTC",
  "counter_currency": "USDT",
  "market_symbol": "BTCUSDT",
  "language": "fa",
  "prefer_server_proxy": false,
  "raw_rule": {
    "uuid": "<REDACTED_UUID>",
    "exchangeId": "binance",
    "baseCurrency": "BTC",
    "counterCurrency": "USDT",
    "marketSymbol": "BTCUSDT",
    "conditionType": "priceThreshold",
    "targetPrice": 100000.0,
    "isActive": true
  },
  "check_interval_seconds": 180,
  "note": null,
  "trigger_mode": "oneShot",
  "alert_nature": "price",
  "sound_enabled": true,
  "vibration_enabled": true,
  "flash_enabled": false,
  "tts_enabled": true,
  "sound": "alarm_siren",
  "telegram_chat_id": null,
  "webhook_url": null,
  "is_active": true,
  "created_at": "2026-11-29T06:00:00+00:00",
  "last_checked_at": 1795948465.2,
  "last_triggered_at": 0.0,
  "last_eval_asof": 1795948465,
  "last_eval_price": 96420.5,
  "last_eval_volume": null,
  "current_volume": null,
  "waiting_for_cross": false,
  "last_macro_release_date": null,
  "last_macro_value": null,
  "warning": null,
  "needs_attention": null,
  "needs_attention_reason": null,
  "attention_notified_at": null
}
```

#### 1.3 Stock (`global_stocks`) — Schema-Exact Sample
> **Environment note**: Schema-exact to `AlertPublic` (`app/models.py:80-132`) and `_to_alert_public` (`app/routes/alerts.py:87-96`), as live `server360` stock rows are not reachable from this container.

```json
{
  "id": "<REDACTED_UUID>",
  "ack_supported": true,
  "user_id": "<REDACTED_USER_ID>",
  "exchange": "global_stocks",
  "symbol": "AAPL",
  "target_price": 240.0,
  "condition": "ABOVE",
  "condition_type": "priceThreshold",
  "direction": "above",
  "both_way_behavior": "oco",
  "percent": null,
  "upper_target_price": null,
  "upper_note": null,
  "lower_target_price": null,
  "lower_note": null,
  "delta_absolute": null,
  "volume_percent": null,
  "base_price": 228.5,
  "base_volume": null,
  "base_currency": "AAPL",
  "counter_currency": "USD",
  "market_symbol": "AAPL",
  "language": "fa",
  "prefer_server_proxy": false,
  "raw_rule": {
    "uuid": "<REDACTED_UUID>",
    "exchangeId": "global_stocks",
    "baseCurrency": "AAPL",
    "counterCurrency": "USD",
    "marketSymbol": "AAPL",
    "conditionType": "priceThreshold",
    "targetPrice": 240.0,
    "isActive": true
  },
  "check_interval_seconds": 180,
  "note": null,
  "trigger_mode": "oneShot",
  "alert_nature": "price",
  "sound_enabled": true,
  "vibration_enabled": true,
  "flash_enabled": false,
  "tts_enabled": true,
  "sound": "alarm_siren",
  "telegram_chat_id": null,
  "webhook_url": null,
  "is_active": true,
  "created_at": "2026-11-29T06:00:00+00:00",
  "last_checked_at": 1795948460.0,
  "last_triggered_at": 0.0,
  "last_eval_asof": 1795948458,
  "last_eval_price": 231.15,
  "last_eval_volume": null,
  "current_volume": null,
  "waiting_for_cross": false,
  "last_macro_release_date": null,
  "last_macro_value": null,
  "warning": null,
  "needs_attention": null,
  "needs_attention_reason": null,
  "attention_notified_at": null
}
```

#### 1.4 Optional Owner Command to Capture Redacted Live Samples on `server360`
```bash
K=$(grep '^API_KEY=' ~/AlertG1/AlertG/.env | cut -d= -f2-)
curl -s -H "X-API-Key: $K" "http://127.0.0.1:8000/api/alerts/<USER_ID>" | python3 -c "
import sys, json
rows = json.load(sys.stdin)
picked = {}
for r in rows:
    ex = (r.get('exchange') or '').lower()
    bucket = 'bourse' if ex == 'tsetmc' else ('stock' if 'stock' in ex else 'crypto')
    if bucket not in picked:
        c = dict(r)
        for k in ('id', 'user_id', 'telegram_chat_id', 'webhook_url'):
            if c.get(k) is not None: c[k] = '<REDACTED>'
        if isinstance(c.get('raw_rule'), dict):
            c['raw_rule'] = {rk: ('<REDACTED>' if rk in ('uuid', 'telegramChatId', 'webhookUrl') else rv) for rk, rv in c['raw_rule'].items()}
        picked[bucket] = c
print(json.dumps(picked, indent=2, ensure_ascii=False))
"
unset K
```

---

## 2. Where `server_alert_service.dart` Merges Server Responses into `AlertRule`

There are **three** `GET /api/alerts/{user_id}` call sites in `lib/core/services/server_alert_service.dart`:

### 2.1 `restoreUserAlertsFromCloud()` (`lines 639-835`, HTTP GET at `line 648`)
- **Callers**: App startup in `lib/main.dart:50` and `lib/main.dart:67`.
- **Merge behavior**:
  1. **When `item['raw_rule']` is present (`lines 679-691`)**:
     - Deserializes `AlertRule.fromJson(rawMap)`.
     - **Only** overlays `currentVolume` (`lines 685-687`) from the top-level server JSON.
     - **Does NOT read** top-level `needs_attention`, `needs_attention_reason`, or `last_checked_at`.
  2. **Fallback when `raw_rule` is absent (`lines 693-788`)**:
     - Manually constructs `AlertRule(...)` from flat fields (`id`, `exchange`, `symbol`, `target_price`, `condition_type`, etc.).
     - Also **does NOT read** `needs_attention`, `needs_attention_reason`, or `last_checked_at`.
  3. **Merge with local storage (`lines 791-824`)**:
     - Deduplicates by `uuid` into local `AlertRule` list and persists via `AlertStorageService`.
     - Existing local rules that already match a cloud `uuid` are **not** updated with fresh server metadata on restore when local copy takes precedence — Phase 29c must ensure server metadata (`serverNeedsAttention`, `serverNeedsAttentionReason`, `serverLastCheckedAt`) is applied consistently.

### 2.2 `fetchUserAlerts()` (`lines 969-984`, HTTP GET at `line 971`)
- **Callers**: **0 callers** anywhere in `lib/`.
- **Behavior**: Returns raw `List<Map<String, dynamic>>`. Does **not** append `?fcm_token=...` (so it would return `[]` for `user_default`) and does **not** merge into `AlertRule`.

### 2.3 `refreshBourseAlertVolumes()` (`lines 988-1036`, HTTP GET at `line 996`) — **Critical Finding for Phase 29c**
- **Callers**: Pull-to-refresh / manual refresh in `lib/features/watchlist/pages/watchlist_page.dart:344`.
- **Current behavior**:
  - Fetches `GET /api/alerts/$uid?fcm_token=...` (`line 996`).
  - Builds `volumeById` map (`lines 1006-1015`) reading **only** `current_volume`.
  - Updates **only** rules where `rule.exchangeId.toLowerCase() == 'tsetmc'` (`line 1020`) and **only** overwrites `currentVolume` (`lines 1022-1028`).
- **Implication for Phase 29c & 29e**:
  - Because `restoreUserAlertsFromCloud` only runs at app launch, **pull-to-refresh will never refresh `serverNeedsAttention`, `serverNeedsAttentionReason`, or `serverLastCheckedAt` on crypto, stock, or Bourse cards unless `refreshBourseAlertVolumes` (or a generalized server-status refresh called from `watchlist_page.dart:344`) also overlays those three fields across all exchanges**.
  - Note also that server `sync_user_alerts` (`app/routes/alerts.py:363-437`) currently preserves `last_checked_at` on signature match, **but does not carry over `needs_attention` / `needs_attention_reason` / `attention_notified_at`** when recreating the `Alert` object — worth keeping in mind for Phase 30b/server follow-up so a phone sync does not wipe `needs_attention` until the next poller cycle.

---

## 3. Where Market Open/Closed Is Known Inside the Flutter App

### Summary verdict
**Market open/closed state is NOT globally available inside the Flutter app** (neither `WatchlistPage` nor `AlertRow` has access to a live or cached market open/closed service).

### Detailed inventory of every market-status reference in `lib/`

| Location | Source | Current Callers | Available to `WatchlistPage` / `AlertRow`? |
|---|---|---|---|
| `ServerAlertService.fetchMarketsStatus()` (`lib/core/services/server_alert_service.dart:1229`) | `GET /api/markets/status` | **0 callers** (dead/unused method) | No |
| `ServerAlertService.fetchMarketsOverview()` (`lib/core/services/server_alert_service.dart:1245`) | `GET /api/markets/status` | **Only** `lib/features/watchlist/pages/create_alert_flow.dart:531` (Iran Domestic asset picker modal) | No |
| `BourseCatalogCache.session` (`lib/features/iran_bourse/services/bourse_catalog_cache.dart:27, 43`) | Disk cache of `BourseSession` (`open`, `preOpen`, `closed`, `stale`, `unknown`) populated from gateway response | **Only** written/read when user visits `BourseBrowsePage` | No — not loaded on startup, not reactive, Bourse-only (no stock/forex/gold market status) |
| `WatchlistPage` & `AlertRow` (`lib/features/alert_engine/widgets/alert_row.dart`) | None | N/A | **No market-status awareness at all** |

### Direct implication for Phase 29d
Per the Phase 29d rule in `docs/IRAN_BOURSE_HANDOFF.md`:
> *"If 29a shows market open/closed is not available inside the app, ship only `attention`, `paused` and `live` and write the gap in the PR."*

Therefore, in Phase 29d:
- `statusFor(AlertRule rule, DateTime now, {bool? marketOpen})` should still implement the full pure state machine (including `closed` and `stale` when `marketOpen` is explicitly supplied in unit tests).
- In `AlertRow`, `marketOpen` is not passed (remains `null`), so the live UI ships **`attention`**, **`paused`**, and **`live`**, and explicitly documents the missing app-wide market-status service in the 29d PR.

---

## 4. Current `AlertRow` Widget Structure, Keys, and Baseline Screenshots

### Existing keys in `lib/features/alert_engine/widgets/alert_row.dart` (to pin in Phase 29b)
- `Key(rule.uuid)` (`line 60`) — outer `Dismissible` / row root.
- `Key('alert_row_volume_ratio')` (`line 324`) — Bourse volume ratio badge (`tsetmc` volume rules).
- `Key('alert_row_volume_progress')` (`line 340`) — Bourse volume progress indicator (`tsetmc` volume rules).

### Baseline screenshots (Light & Dark — Crypto, Stock, Bourse)
> **Environment gap (honest status)**: This audit workspace does not have the Flutter SDK, Dart toolchain, or an Android emulator installed, so baseline screenshots could not be captured here. Please capture these 6 baseline screenshots on the Redmi Note 8 Pro (before merging 29d/29e) and attach them to the 29a PR or `docs/images/phase29a/`:

| Market | Light Theme | Dark Theme |
|---|---|---|
| Crypto (e.g. `BTC/USDT` on Binance) | _Pending phone capture (Redmi Note 8 Pro)_ | _Pending phone capture (Redmi Note 8 Pro)_ |
| Stock (e.g. `AAPL` on Global Stocks) | _Pending phone capture (Redmi Note 8 Pro)_ | _Pending phone capture (Redmi Note 8 Pro)_ |
| Bourse (`tsetmc`, e.g. active + `needs_attention` card) | _Pending phone capture (Redmi Note 8 Pro)_ | _Pending phone capture (Redmi Note 8 Pro)_ |
