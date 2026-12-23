# ANI PriceAlert — Technical Usage Notes for TSETMC Data Feeds (Phase G3)

**Purpose:** Factual technical inventory of how ANI PriceAlert accesses, caches, and redistributes Tehran Stock Exchange / Iran Fara Bourse (`TSETMC`) data, prepared from source-code inspection for the project owner to review licensing/permission requirements.  
*(Facts only — no legal conclusion is stated here.)*

---

## 1. Upstream TSETMC Sources Accessed

The repository contains two distinct server-side pathways that touch `tsetmc.com` (mobile clients **never** call TSETMC directly):

### Path 1 — Dedicated Iranian Bourse Subsystem (`tsetmc-gateway` + `scripts/aegkala/tse-forward.php` v1.1) *(Primary for `tsetmc` Watchlist & Bourse Alerts)*
- **Relay Host:** `https://aegkala.com/tse-forward.php/<TOKEN>/<File>.aspx` (hosted on an Iranian server IP, restricted via `allow_ips` to `server360` and constant-time path token, GET-only, max `8 MiB`, timeouts connect `8s` / total `25s`, Chrome User-Agent header).
- **Exact Upstream Endpoints Fetched (`scripts/aegkala/tse-forward.php:21-22`):**
  1. `https://old.tsetmc.com/tsev2/data/MarketWatchInit.aspx?h=<n>&r=<n>` (initial full-market snapshot)
  2. `https://old.tsetmc.com/tsev2/data/MarketWatchPlus.aspx?h=<n>&r=<n>` (incremental deltas)
- **Data Fields Extracted (`app/markets/iran_bourse/board.py:53-56` & `mapping.py`):**
  - Identifiers: TSETMC numeric `id` (`insCode`), `isin`, Persian `ticker`, company `name`.
  - Prices & session values (Rial / IRR): `last` (last trade), `close` (closing/final price), `yesterday` (`prev_close`), `last_change_pct`, `close_change_pct`, `high`, `low`, `upper_limit`, `lower_limit`, `nav` (for ETFs/funds), `update_time`.
  - Activity & order book: `volume`, `value`, `trades`, `traded` (`traded_today`), `queue` (`buy`/`sell`), `best_bid` (`price`/`volume`), `best_ask` (`price`/`volume`).
  - Classification metadata: `market_code`/`market`, `board_code`/`board`, `type_code`/`type`, `sector_code`/`sector`.

### Path 2 — Unified Iran Market Relay (`market-bridge.php` v2.5.0 on `aegkala.com`) *(Used by `/api/prices` & `iran_market` legacy curated summary)*
- **Exact Upstream Endpoints Fetched (`market-bridge.php:359-373, 560, 627`):**
  1. `https://cdn.tsetmc.com/api/ClosingPrice/GetMarketWatch?...` (filtered to **61 curated symbols**: 13 gold/equity funds, 6 leveraged funds, 6 equity/fixed-income funds, 36 leading stocks — `market-bridge.php:309-335`).
  2. `https://cdn.tsetmc.com/api/ClosingPrice/GetClosingPriceInfo/{code}` (fallback for 5 gold funds if MarketWatch returns empty: `AYAR`, `TALA`, `ZAR`, `KAHROBA`, `GOHAR`).
  3. `https://cdn.tsetmc.com/api/MarketData/GetMarketOverview/1` and `/2` (TSE & Fara Bourse overall indices `TEDPIX`, `TEDPIX_EQUAL`, `IFX`, plus `marketStateTitle` and `marketActivityDEven`/`HEven`).
  4. `https://cdn.tsetmc.com/api/Index/GetIndexB2History/{code}` (index history fallback for the 3 indices).
- **Concurrency & Timeouts (`market-bridge.php:18-23`):** `curl_multi` batch with `TSE_TIMEOUT = 8s` (5s overview/index).

---

## 2. Request Cadence, Throttling & Demand-Gating

| Component | Trigger Condition | Cadence / Rate Limit | Idle Behavior |
|---|---|---|---|
| `BoursePoller` (`app/markets/iran_bourse/poller.py`) | Active `tsetmc` alert exists OR app screen requested an instrument within last `60s` (`GRACE_SECONDS`) | Single `/v1/changes?since=<seq>` poll to local `tsetmc-gateway` every `IRAN_BOURSE_POLL_SECONDS` (`5s` default, floor `3s`); backoff `5/10/20/30s` on errors; singleton `fcntl.flock` lock ensures 1 poller process | **0 requests** when no active `tsetmc` alerts and no active viewer |
| `BourseBoard` (`app/markets/iran_bourse/board.py`) | Incoming `/api/iran-bourse/board` or `/api/iran-bourse/catalog` API call | Refreshes from gateway at most once every `15s` (`REFRESH_SECONDS=15.0`); `asyncio.Lock` prevents stampedes | **0 requests** when unrequested |
| On-demand `/quote` (`app/markets/iran_bourse/price.py`) | Cache miss/stale on single quote lookup | Serialized under `_ondemand_lock`, gated by `acquire_provider_slot("iran_bourse")` | **0 requests** when cached |
| `tse-forward.php` (`scripts/aegkala/tse-forward.php`) | Requests forwarded from `tsetmc-gateway` | **2-second** micro-cache (`CACHE_SECONDS=2`) collapses concurrent/duplicate calls; optional `gzip` | Only serves when `tsetmc-gateway` requests |
| `GET /api/iran-bourse/catalog` (`app/routes/iran_bourse.py`) | Mobile daily catalog sync | Per-client rate limit **`12` requests / `60s`** (`HTTP 429` + `Retry-After`) + `ETag`/`304 Not Modified` | Client uses on-device daily cache (`BourseCatalogCache`) |
| `market-bridge.php` (Path 2) | Server calls `https://aegkala.com/market-bridge.php` | Single `flock` refresher; `CACHE_TTL = 60s`; `?refresh=1` ignored if cache `< 10s` (`REFRESH_MIN_AGE=10`) | Serves cached JSON up to `60s` (`CACHE_TTL_IRAN=60s` on ANI PriceAlert) |

---

## 3. Where Data Is Cached & Retention

1. **Iranian Host (`aegkala.com`):**
   - `tse-forward.php`: `2s` raw response micro-cache in `sys_get_temp_dir()/tse_forward_<hash>` (overwritten on next upstream fetch).
   - `market-bridge.php`: `market_cache_v8.json` (`60s` fresh TTL) and `last_known_v2.json` (last known prices carried over for up to **14 days** = `1,209,600s` for closed-market/outage display).
2. **Backend Server (`server360` — `app/markets/iran_bourse/`):**
   - `BourseSnapshotStore` (`snapshot.py`): **in-memory only** (no TSETMC quote database written to disk); retains watched active-alert instruments + LRU of `500` recently viewed instruments; stale threshold `60s` (`IRAN_BOURSE_STALE_SECONDS`).
   - `BourseBoard` (`board.py`): **in-memory only** full projected market table (`_rows`), plus encoded JSON/gzip/`ETag` cache invalidated whenever `seq`/`session`/`stale` changes; stale after `3 * 15s + 30s = 75s`.
   - `Directory` (`directory.py`): **in-memory only** `_TTL` cache (`MAX_ENTRIES = 500`): symbol search `30s`, classification tables `6h`, instrument lookup `6h`, unknown IDs `60s`.
   - `ALERTS_DB` (`alerts_data.json`): persists only user alert rules and trigger state (`last_eval_price`, `last_eval_volume`, `symbol` numeric ID) — not raw market feeds.
3. **Mobile Client (`Android`):**
   - `BourseCatalogCache` (`lib/features/iran_bourse/services/bourse_catalog_cache.dart`): stores projected catalog summary (`id`, `ticker`, `name`, `price`, `change_pct`, `volume`, `value`, `group`, `sector`, etc.) on-device (`applicationDocumentsDirectory`) with `ETag` (`If-None-Match`) so opening the browse screen does not re-download ~2.5 MB repeatedly.
   - `notifications.json`: stores local alert trigger history (capped at `200` notifications, including triggered price/volume).

---

## 4. What Is Redistributed to End Users

ANI PriceAlert exposes and distributes derived/projected TSETMC market information strictly for personal price-alerting & watchlist display:
- **In-app API endpoints (`/api/iran-bourse/*`, `/api/prices`):**
  - Symbol directory/search results (`id`, `ticker`, `name`, `market`, `type`, `sector`).
  - Current/last/close/yesterday prices (in Rial `IRR`), daily limits, percentage change, volume/value, NAV, top-of-book bid/ask, queue indicator (`صف خرید` / `صف فروش`), and session state (`OPEN` / `CLOSED` / `STALE` / `NO_TRADE_TODAY`).
- **Push / Telegram / WebSocket Notifications:**
  - Alert notifications containing symbol name, triggered price (or queue/volume condition hit), % change, and timestamp via FCM, WebSocket, and user-linked `@aisocialfeedbot` Telegram messages.
- **What is NOT redistributed:** Raw `.aspx` payloads, historical multi-year OHLCV archives, full multi-level order books beyond best bid/ask, or automated trading/brokerage execution.
