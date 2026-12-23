# Phase G2 — Architecture Decision Record: `IB-17b` (Server-Only Evaluation for Iranian Bourse `tsetmc`)

- **Date:** 2026-12-04
- **Status:** DECIDED — Keep Server-Only (`Option A`) for v1 release
- **Scope:** Report & architectural record only (no code edits).

---

## 1. Current State Verified in Code

All `tsetmc` (Iranian Bourse) alert rules are evaluated **exclusively on the ANI PriceAlert backend**, never locally inside the Flutter app (`IB-17b`):

1. **Background scheduler (`lib/features/alert_engine/scheduler/scheduler_service.dart`):**
   - Line `72` (`_runTick`): `if (rule.exchangeId.toLowerCase() == 'tsetmc') continue;`
   - Line `195` (`_evaluateSingleRule`): `if (rule.exchangeId.toLowerCase() == 'tsetmc') return false;`
2. **Manual "Check Now" button (`scheduler_service.dart:431-437` & `lib/features/watchlist/utils/check_now_feedback_helper.dart:160-175`):**
   - `checkRuleNow()` does **not** fetch prices or evaluate conditions locally for `tsetmc`. Instead it calls `ServerAlertService.refreshServerAlertStatuses(...)` and returns `CheckOutcome.serverManaged`.
   - `CheckNowFeedbackHelper.buildMessage()` shows the localized `check_now_server_managed` toast (plus the Phase E4 Tehran next-open countdown when `rule.serverMarketOpen == false`).
3. **App ↔ TSETMC boundary (`lib/features/iran_bourse/services/iran_bourse_service.dart`):**
   - The mobile app **never** connects directly to `tsetmc.com`, `old.tsetmc.com`, `cdn.tsetmc.com`, `tsetmc-gateway`, or `aegkala.com`. Every Bourse search, board browse, catalog refresh, classification, and quote lookup goes through ANI PriceAlert's `/api/iran-bourse/*` endpoints.
4. **Server evaluation capabilities (`app/markets/iran_bourse/`):**
   - **Feed & Session Integrity (`session.py`, `price.py`):** Prices are Rial (`IRR`). Evaluation fires **only** when `state == 'LIVE'` (`alert_eligible == True`: market open `Sat–Wed 08:30–12:30` Tehran / holiday check, `poller.store.is_stale() == False`, `seq_age <= 180s`, `traded_today == True`).
   - **Domain Semantics (`alert_rules.py`):** Supports `price_field: 'last' | 'close'`, daily base = `yesterday` (`prev_close`), daily price-band `[lower_limit, upper_limit]` outlier bypass, cumulative `volumeAbove`, and top-of-book order-book lock detection (`queueBuy` / `queueSell` with optional `min_queue_volume`).
   - **Demand-Driven Poller (`poller.py`):** Single-leader `fcntl.flock` poller pulls incremental `/v1/changes?since=<seq>` from `tsetmc-gateway` (`127.0.0.1:8099` on `server360`) → `aegkala.com/tse-forward.php` → `old.tsetmc.com`.

---

## 2. Options Considered

### Option A — Keep Server-Only (`IB-17b` as implemented today)
- **Pros:**
  - **Zero duplicate alerts:** Only the server evaluates `tsetmc` rules and dispatches via WS / FCM / Telegram with shared cooldown, `waiting_for_cross`, and delivery journal (`delivery_id` dedupe).
  - **Consistent market-state & special-rule accuracy:** Uses real `seq` freshness, `traded_today`, `yesterday` base, `[lower_limit, upper_limit]` validation, `close` vs `last`, and order-book `queueBuy` / `queueSell` / `volumeAbove` rules (impossible cleanly in `ConditionEvaluator.evaluate`, which returns `notTriggered` for `queueBuy`, `queueSell`, and `volumeAbove` on lines `52-55`).
  - **Network resilience for diaspora / VPN users:** Phones behind non-Iranian VPNs or mobile networks do not directly hit `tsetmc.com` (which often blocks/throttles foreign IPs) or expose the private `tse-forward.php` bridge token inside the APK.
  - **Battery & quota safety:** Single shared poll on `server360` serves all users instead of thousands of phones polling TSETMC independently.
- **Cons:**
  - Bourse alert evaluation pauses whenever `server360`, `tsetmc-gateway`, or `aegkala/tse-forward.php` is down.

### Option B — Add Client-Side Fallback Evaluator in Flutter
- Would require either:
  1. Shipping direct `old.tsetmc.com` / `cdn.tsetmc.com` HTTP parsing inside the Flutter app (and bundling bridge secrets if needed — severe security breach + broken on VPNs + high rate-limit ban risk + misses `queueBuy`/`queueSell`/`volumeAbove`/session-calendar state), OR
  2. Polling `/api/iran-bourse/quote/{id}` from `SchedulerService` when FCM fails — which creates redundant server load (every phone polling the same server that is already down if ANI PriceAlert itself is unreachable!) and causes split-brain / double alerts if both server and device trigger across transient FCM delays.

---

## 3. Exact User-Visible Behavior During Outages

| Failure Scenario | Browsing / Search / Detail UI | Alert Evaluation & Notifications | Watchlist "Check Now" |
|---|---|---|---|
| **ANI PriceAlert server unreachable or offline** (`server360` down or user offline) | `IranBourseService` returns `BourseFailure.network` (`'اتصال به اینترنت یا سرور برقرار نشد.'`). `BourseBrowsePage` still displays previously cached `BourseCatalogCache` if warm; detail/live refresh fails cleanly without crash. | New/edited `tsetmc` rules remain queued/pending locally until sync succeeds; existing server alerts cannot fire while server is down. Wait/outbox resumes once connectivity returns. | `refreshServerAlertStatuses` fails silently (preserving last cached badge/next-open), then displays `check_now_server_managed` info snackbar. |
| **`tsetmc-gateway` or `aegkala` bridge / TSETMC down** (ANI PriceAlert server UP) | `/api/iran-bourse/*` returns HTTP `503` → `BourseFailure.unavailable` (`'منبع داده بورس موقتاً در دسترس نیست؛ کمی بعد دوباره تلاش کنید.'`) or stale banner when board cache ages (`bannerStale`). | `session.classify()` marks quotes `STALE` (`alert_eligible = False`): **no false triggers** occur on stale prices. During Sat–Wed `08:30–19:00` Tehran hours, `BourseHealthMonitor` sends a **Telegram admin outage alert** after `10m` (`IRAN_BOURSE_OUTAGE_ALERT_SECONDS=600`) and a recovery notice once restored. | Refreshes latest status; if market is marked closed/stale, reflects cached status + server-managed snackbar. |

---

## 4. Decision & Recommendation

- **Recommendation:** **Keep Option A (Server-Only Evaluation for `tsetmc`)** for the v1 public release.
- **Rationale:** Every TSETMC-specific capability (`queueBuy`, `queueSell`, `volumeAbove`, `close` vs `last`, `yesterday` base, `traded_today`, `seq`-age staleness guard, and private Iranian bridge authentication) depends on server-side state, and Option B adds battery drain, double-notification hazards, and impossible offline evaluation when ANI PriceAlert itself is the single safe relay to TSETMC.
- **Future UX polish (post-v1 / out of scope for G2):** Add an explicit server-feed health indicator (`poller.stale` / `feed_stale`) on Watchlist `tsetmc` cards or `CheckOutcome` so users see when the Bourse feed itself is temporarily degraded rather than receiving a generic "server-managed" toast.
