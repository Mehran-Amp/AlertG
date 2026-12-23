# ANI PriceAlert — Key & Secret Rotation Runbook (Phase G1 / 28a)

**Scope:** Runbook only (operational checklist for the project owner to execute on `server360`, `aegkala.com`, GitHub, and release build machine before public release).  
**Rule 0.4 Compliance:** This document contains **zero real secrets**. All examples use Master Plan placeholders:
- `000000` = `API_KEY`
- `111111` = `ADMIN_KEY`
- `222222` = `IRAN_BOURSE_GATEWAY_KEY`
- `333333` = `TSETMC_API_KEY`
- `444444` = `SIGNALALERT_BRIDGE_TOKEN` / `tse-forward` token

---

## 1. Complete System Secret Inventory (Names Only)

| # | Secret / Credential Name | Where It Lives (File / Env / Host) | Used By | What Breaks When Rotated |
|---|---|---|---|---|
| 1 | `API_KEY` | `server360`: `~/AlertG1/AlertG/.env` (`API_KEY`); Flutter release build: `--dart-define=API_KEY=...` (`lib/core/services/server_alert_service.dart`); Ops scripts: `scripts/{release_gate,health_check,make_baseline,verify_live_crypto_alert}.py` | All mobile REST calls (`X-API-Key`), `/ws` WebSocket auth, `/health/deep` cron check | Mobile app sync/restore/status/Bourse/price proxy/transfer/erase (`HTTP 401`). **Note:** `app/security.py::require_api_key` currently compares a single string with `hmac.compare_digest` — see §2 for zero-downtime constraint! |
| 2 | `ADMIN_KEY` | `server360`: `~/AlertG1/AlertG/.env` (`ADMIN_KEY`) | `/status`, `/api/status`, `/api/admin/*`, `/api/outbox`, `/api/test/push`, `/api/iran-bourse/status`, `/ws` fallback, `scripts/{verify_crypto_rollout,verify_live_crypto_alert}.py` | Admin monitoring dashboard, probe/selftest/rollback endpoints, operational scripts (`HTTP 401`). |
| 3 | `IRAN_BOURSE_GATEWAY_KEY` & `TSETMC_API_KEY` (paired) | `server360`: `~/AlertG1/AlertG/.env` (`IRAN_BOURSE_GATEWAY_KEY`) ↔ `~/tsetmc-gateway/gateway.env` (`TSETMC_API_KEY`) | `BourseClient` (`app/markets/iran_bourse/client.py`) → `tsetmc-gateway` (`127.0.0.1:8099`) `X-API-Key` | Bourse poller, board, symbol search, quotes, `/api/iran-bourse/status?probe=true` (`401 BourseUnauthorized`). Non-Bourse markets unaffected. |
| 4 | `tse-forward` Bridge Token (`token` in config + `TSETMC_BASE_URL`) | `aegkala.com`: `tse-forward.config.php` (`'token'`, >=24 chars, `'allow_ips'`) ↔ `server360`: `~/tsetmc-gateway/gateway.env` (`TSETMC_BASE_URL=https://aegkala.com/tse-forward.php/<TOKEN>`) | `tsetmc-gateway` fetching `MarketWatchInit.aspx` / `MarketWatchPlus.aspx` through Iranian host | `tsetmc-gateway` receives `HTTP 401` from `tse-forward.php`; Bourse market becomes `STALE`; after `600s` during market hours Telegram admin outage alert fires. |
| 5 | `SIGNALALERT_BRIDGE_TOKEN` (`IRAN_BRIDGE_TOKEN`) | `server360`: `~/AlertG1/AlertG/.env` (`SIGNALALERT_BRIDGE_TOKEN`) ↔ `aegkala.com`: `market-bridge.config.php` (`'token'`) or host env `SIGNALALERT_BRIDGE_TOKEN` | `app/routes/prices.py` + `app/markets/iran.py` → `https://aegkala.com/market-bridge.php` (`Authorization: Bearer ...`) | Legacy/unified Iran bridge (`/api/prices` & `iran_market` endpoints) returns `401`. |
| 6 | `TELEGRAM_BOT_TOKEN` & `TELEGRAM_ADMIN_CHAT_ID` | `server360`: `~/AlertG1/AlertG/.env` | `app/notifier/telegram.py`, `app/routes/telegram.py`, `app/notifier/outbox.py` fallback, `BourseHealthMonitor`, `disk_quota.py` | User Telegram alert notifications, outbox FCM-timeout Telegram fallback, `/api/user/{id}/telegram`, admin outage/disk alerts. Does not break app FCM push or price engine. |
| 7 | Firebase Service Account (`serviceAccountKey.json` / `FIREBASE_SERVICE_ACCOUNT`) + `android/app/google-services.json` | `server360`: `~/AlertG1/AlertG/serviceAccountKey.json` (git-ignored) or env `FIREBASE_SERVICE_ACCOUNT`; Android build: `android/app/google-services.json` (git-ignored) | `app/firebase_setup.py`, `app/notifier/fcm.py` (Firebase Admin SDK v1 push); Android FCM SDK registration | If `serviceAccountKey.json` is invalid/revoked: all server FCM pushes fail (`FIREBASE_UNAVAILABLE`), outbox retries until Telegram fallback. Revoking old private key inside GCP/Firebase Console immediately invalidates old `serviceAccountKey.json` without breaking `google-services.json` (provided it stays in the same Firebase project). |
| 8 | `DEEPSEEK_API_KEY` | `server360`: `~/AlertG1/AlertG/.env` | `app/engine/market_events_translator.py` (disk-cached Persian translation of Market Events) | Graceful degradation only: cached translations continue working; new uncached events fall back to English strings until new key is active. |
| 9 | Global Market API Keys (`FINNHUB_API_KEY`, `TWELVE_DATA_API_KEY`, `FRED_API_KEY`) | `server360`: `~/AlertG1/AlertG/.env` | `app/markets/global_stocks.py`, `app/engine/market_events_sources.py`, `scripts/probe_catalog.py` | Rate-limit/auth failures on those specific stock/macro/earnings adapters (`401`/`429`), falling back to remaining adapters (`Yahoo` / other chain entries) or demo keys. |
| 10 | Probe / CI Tokens (`PROBE_*` / CI test env) | Repository `.github/workflows/ci.yml` uses dummy `API_KEY=test-key` and `ADMIN_KEY=test-admin`; production `/api/admin/probe` & `/api/iran-bourse/status?probe=true` use `ADMIN_KEY` | CI test runner; admin probe endpoints in `app/routes/admin.py` | Only admin probe/CI endpoints if misconfigured. No separate `PROBE_TOKEN` exists in codebase. |
| 11 | Infrastructure & Release Credentials: GitHub PAT / Deploy Key, SSH Password/Key (`aisocial@server360`, `aegkala.com`), Android Release Keystore (`.jks` + `key.properties`) | Owner password manager, local SSH config, GitHub Settings → Secrets / Deploy Keys, offline encrypted USB/backup (keystore **never** committed) | `git pull`/`push`, server maintenance, Play Store / Cafe Bazaar / Myket AAB/APK signing | **WARNING:** Rotating/losing the Android release keystore after first Play Store upload permanently blocks app updates unless Google Play App Signing upload-key reset is used. |

---

## 2. Critical Finding on Zero-Downtime `API_KEY` Rotation

By code inspection of `app/security.py` (lines 16–25):
- `require_api_key` currently calls `_key_matches(x_api_key, api_k)` against **a single string** (`config.API_KEY`). It does **not** currently parse a comma-separated dual-key list.
- Therefore:
  - **Before public release (NOW — no public store users yet):** Rotating `API_KEY` is clean and immediate: update `.env` on `server360` + restart server + pass the new key in the release build `--dart-define=API_KEY=...` (old debug/test APKs will simply get `401`, which is desirable if a test key ever leaked).
  - **After public release (existing users on Play / Bazaar):** Never swap a single `API_KEY` abruptly, or every un-updated installed phone stops receiving sync/restore/check-now responses (`401`). Either:
    1. Open a dedicated **PR** (per Master Plan §0.2) to allow comma-separated active keys in `app/security.py` (e.g., `API_KEYS=new_key,old_key`), OR
    2. Use the standard 4-step dual-key grace window below before removing `old_key` once adoption telemetry shows legacy versions have migrated.

---

## 3. Safe Rotation Order (Per Secret Group)

### A. `ADMIN_KEY` (Zero-Impact Server Operator Rotation)
1. Generate a 32+ byte random secret locally or on `server360`: `python3 -c "import secrets; print(secrets.token_urlsafe(32))"`.
2. Update `ADMIN_KEY=` in `~/AlertG1/AlertG/.env` on `server360`.
3. Restart ANI PriceAlert: `cd ~/AlertG1/AlertG && ./run_server.sh restart`.
4. Update any operator scripts/bookmarks/env invoking `/api/status` or `/api/admin/*`.
5. **Verify** (placeholder `111111` shown; on server read from `.env`):
   ```bash
   A=$(grep '^ADMIN_KEY=' ~/AlertG1/AlertG/.env | cut -d= -f2-)
   curl -s -o /dev/null -w "%{http_code}\n" -H "X-Admin-Key: $A" http://127.0.0.1:8000/api/status?format=json
   # Expected: 200
   curl -s -o /dev/null -w "%{http_code}\n" -H "X-Admin-Key: 111111" http://127.0.0.1:8000/api/status?format=json
   # Expected: 401 (old/dummy key rejected)
   ```

### B. `API_KEY` (Pre-Release Clean Swap vs Post-Release Dual-Key Window)
**Pre-release (before uploading the first public store build):**
1. Generate new random `API_KEY` (32+ hex/urlsafe chars).
2. On `server360`, replace `API_KEY=` in `~/AlertG1/AlertG/.env`. (`scripts/health_check.py` reads `app.config.API_KEY` from `.env` automatically on its next 5-min cron run.)
3. Restart ANI PriceAlert: `cd ~/AlertG1/AlertG && ./run_server.sh restart`.
4. Build the release Android bundle/APK passing the new key via `--dart-define=API_KEY=<new_key>` (see `docs/RELEASE_CHECKLIST.md`) and test on device.
5. **Verify:**
   ```bash
   K=$(grep '^API_KEY=' ~/AlertG1/AlertG/.env | cut -d= -f2-)
   curl -s -H "X-API-Key: $K" http://127.0.0.1:8000/health/deep
   # Expected: HTTP 200 {"status":"ok", ...}
   curl -s -o /dev/null -w "%{http_code}\n" -H "X-API-Key: 000000" http://127.0.0.1:8000/health/deep
   # Expected: 401
   ```
**Post-release (future rotations after users have older APKs installed):**
1. Deploy a PR on `app/security.py` accepting both `new` and `old` keys simultaneously (`add new`).
2. Ship updated APK/AAB with `new` key (`switch clients`).
3. Wait until old app versions stop calling `/api/alerts/sync`.
4. Remove `old` key from `.env` and restart server (`remove old`).

### C. Paired Gateway Key (`IRAN_BOURSE_GATEWAY_KEY` ↔ `TSETMC_API_KEY`)
1. Generate a new 32+ char key.
2. Update `TSETMC_API_KEY=` in `~/tsetmc-gateway/gateway.env` AND `IRAN_BOURSE_GATEWAY_KEY=` in `~/AlertG1/AlertG/.env` (`chmod 600` on both).
3. Restart gateway first, then ANI PriceAlert:
   ```bash
   ~/AlertG1/AlertG/scripts/bourse/run_gateway.sh restart
   cd ~/AlertG1/AlertG && ./run_server.sh restart
   ```
4. **Verify:**
   ```bash
   G=$(grep '^IRAN_BOURSE_GATEWAY_KEY=' ~/AlertG1/AlertG/.env | cut -d= -f2-)
   curl -s -o /dev/null -w "%{http_code}\n" -H "X-API-Key: $G" http://127.0.0.1:8099/health
   # Expected: 200 (once gateway finishes init; 503 during initial 1-2 min warm-up)
   curl -s -o /dev/null -w "%{http_code}\n" -H "X-API-Key: 222222" http://127.0.0.1:8099/health
   # Expected: 401 (or 333333 dummy check)
   A=$(grep '^ADMIN_KEY=' ~/AlertG1/AlertG/.env | cut -d= -f2-)
   curl -s -H "X-Admin-Key: $A" "http://127.0.0.1:8000/api/iran-bourse/status?probe=true" | python3 -m json.tool
   ```

### D. Iranian Host Bridge Tokens (`tse-forward.php` & `market-bridge.php`)
1. **For `tse-forward.php` on `aegkala.com`:**
   - Generate new token (`>= 24` alphanumeric chars; URL-safe because it sits in the URL path `/tse-forward.php/<TOKEN>/...`).
   - (Zero-downtime tip): if rotating on a live market day, temporarily accept `[new, old]` in `tse-forward.config.php` or update outside Sat–Wed `08:30–12:30` Tehran hours, update `TSETMC_BASE_URL` in `~/tsetmc-gateway/gateway.env`, run `~/AlertG1/AlertG/scripts/bourse/run_gateway.sh restart`, then remove `old` from `tse-forward.config.php`.
   - Confirm `'allow_ips'` contains `server360`'s outbound IP.
   - **Verify (with placeholder `444444` vs real `.env` value):**
     ```bash
     # From server360 (read TSETMC_BASE_URL from gateway.env without printing it):
     URL=$(grep '^TSETMC_BASE_URL=' ~/tsetmc-gateway/gateway.env | cut -d= -f2-)
     curl -s -o /dev/null -w "%{http_code}\n" "${URL}/MarketWatchPlus.aspx?h=0&r=0"
     # Expected: 200
     curl -s -o /dev/null -w "%{http_code}\n" "https://aegkala.com/tse-forward.php/444444/MarketWatchPlus.aspx?h=0&r=0"
     # Expected: 401
     ```
2. **For `market-bridge.php` (`SIGNALALERT_BRIDGE_TOKEN`):**
   - Update `'token'` in `market-bridge.config.php` (or host env) on `aegkala.com` and `SIGNALALERT_BRIDGE_TOKEN=` in `~/AlertG1/AlertG/.env` on `server360`, then `./run_server.sh restart`.
   - **Verify:**
     ```bash
     B=$(grep '^SIGNALALERT_BRIDGE_TOKEN=' ~/AlertG1/AlertG/.env | cut -d= -f2-)
     curl -s -o /dev/null -w "%{http_code}\n" -H "Authorization: Bearer $B" "https://aegkala.com/market-bridge.php"
     # Expected: 200
     curl -s -o /dev/null -w "%{http_code}\n" -H "Authorization: Bearer 444444" "https://aegkala.com/market-bridge.php"
     # Expected: 401
     ```

### E. Firebase Service Account (`serviceAccountKey.json`)
Zero-downtime order (Firebase supports multiple active private keys per Service Account simultaneously):
1. Open Firebase Console → Project Settings → Service accounts → **Generate new private key** (same Firebase project as `android/app/google-services.json`).
2. Copy the downloaded JSON to `~/AlertG1/AlertG/serviceAccountKey.json.new` on `server360` (`chmod 600`), verify JSON parses cleanly (`python3 -m json.tool serviceAccountKey.json.new >/dev/null`).
3. Atomically replace `mv serviceAccountKey.json.new serviceAccountKey.json` and run `./run_server.sh restart`.
4. Confirm startup log shows `✅ [Firebase] Connected successfully` and test `/health/deep` (`200`) + `POST /api/test/push` with `X-Admin-Key`.
5. Only **after** verification succeeds, go to Google Cloud Console → IAM → Service Accounts → Keys and delete/revoke the **old** private key ID.

### F. Telegram Bot Token (`TELEGRAM_BOT_TOKEN`)
1. Open `@BotFather` in Telegram → `/mybots` → select bot (`@aisocialfeedbot`) → **API Token** → **Revoke current token** (note: `@BotFather` revocation immediately invalidates the old token for the same bot).
2. Immediately update `TELEGRAM_BOT_TOKEN=` in `~/AlertG1/AlertG/.env` on `server360` and run `./run_server.sh restart`.
3. **Verify:**
   ```bash
   A=$(grep '^ADMIN_KEY=' ~/AlertG1/AlertG/.env | cut -d= -f2-)
   curl -s -H "X-Admin-Key: $A" http://127.0.0.1:8000/api/status?format=json | python3 -m json.tool | grep -A5 telegram
   ```
   (Confirm `bot_token_configured: true` and `is_connected: true` via `/api/telegram/status`.)

### G. DeepSeek & Global Stock/Macro Provider Keys (`DEEPSEEK_API_KEY`, `FINNHUB_API_KEY`, `TWELVE_DATA_API_KEY`, `FRED_API_KEY`)
1. Generate a new key in each provider's dashboard while leaving the old key temporarily active if the provider allows multiple keys.
2. Update the variable in `~/AlertG1/AlertG/.env` on `server360`.
3. Run `./run_server.sh restart`.
4. Test `/api/admin/probe` (`X-Admin-Key`) and revoke the old key in the provider dashboard.

### H. GitHub Tokens, SSH Passwords/Keys, & Host Logins (`server360` / `aegkala`)
1. **GitHub:** Add new fine-grained PAT / SSH deploy key (read-only on `server360` if only pulling) → test `git pull origin main` → revoke old PAT/key in GitHub Settings. Also enable **branch protection on `main`** (Master Plan §5: disallow force-push & deletion).
2. **SSH (`server360` & `aegkala`):** Open a **second** SSH session before changing anything; add new SSH public key to `~/.ssh/authorized_keys` (or update password) → verify login from the second terminal → remove old public key → keep first session until verified.

---

## 4. Quick Pre-Release Hygiene Verification Checklist
- [ ] Confirm `.env`, `gateway.env`, `serviceAccountKey.json`, `android/app/google-services.json`, `tse-forward.config.php`, and `market-bridge.config.php` all have permissions `600` and are **not** tracked in git (`git ls-files` check).
- [ ] Confirm no real secret appears in `server.log`, `gateway.log`, `docs/`, `test/`, or Flutter source defaults (`server_alert_service.dart` default `_apiKey` is empty `''`).
- [ ] Confirm all placeholders (`000000`–`444444`) fail with `401` against live endpoints after rotation.
