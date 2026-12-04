# AlertG — Pre-Release Master Plan: Final Summary

- **UTC date:** 2026-12-04
- **Plan executed:** `docs/PRE_RELEASE_MASTER_PLAN.md` (Groups **A → B → C → D → E → F → G**, Checkpoints **CP1 → CP5**)
- **Group H (iOS / Phase 44):** **NOT STARTED / LOCKED** per Section 3 ("DO NOT START until the owner says `start iOS`").
- **Final Verification Status:** Owner reported `RESULT : GREEN` at **CHECKPOINT 5** (no product code modified after **CHECKPOINT 4** commit `7edda00`, where PC `check.ps1` passed `analyze: No issues found` / `test: +675 passed, 0 skipped, 0 failed` and `server360` passed `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests`; Groups F–G were documentation/verification phases only). Exact numeric CP5 summary lines beyond CP4 were not pasted separately by the owner (`unknown` beyond `RESULT : GREEN`).

---

## 1. Table of All Phases & Statuses

| Phase | Title | Status | Commit / Verification | Notes |
|---|---|---|---|---|
| **A1** | Real disk-quota alert (phase 32c) | **DONE** | CP1 (`20fc523`), Server `1041/1/0` | `app/ops/disk_quota.py` + `server.py` lifespan hook + `tests/test_disk_quota.py` |
| **A2** | Report on `venv_verify` and `.trash` (phase 32d) | **NEEDS_USER** | Report only (`A2.md`) | Zero repo references; awaits owner's `du`/`ls`/`ps`/`crontab` check on `server360` |
| **A3** | Recent-feature safety audit | **DONE** | Report only (`A3.md`) | Found `SubscriptionPlansPage` reachable via Settings & widget deep link |
| **A4** | Hide subscription surface behind flag | **DONE** | CP1 (`20fc523`), Flutter `646/0/0` | Gated behind `ENFORCE_SUBSCRIPTION` (`false` default); owner may veto |
| **B1** | Scheduled quiet hours — model & pure logic | **DONE** | CP1 (`20fc523`), Flutter `646/0/0` | `quiet_hours.dart`, `AppSettings`, `SettingsService` |
| **B2** | Scheduled quiet hours — important alert (`breakThroughQuiet`) | **DONE** | CP1 (`20fc523`), Flutter `646/0/0` | `AlertRule.breakThroughQuiet`, `NotificationService` gate, `raw_rule` round-trip verified |
| **B3** | Scheduled quiet hours & Important Alert UI (10 locales) | **DONE** | CP1 (`20fc523`), Flutter `646/0/0` | `AlarmSoundSettingsPage`, `create_alert_flow.dart`, Bourse alert form, atomic `settings.json` write fix |
| **CP1** | **Checkpoint 1** | **GREEN** | `20fc523` — Server `1041/1/0`, PC `646/0/0` | Confirmed by owner |
| **C1** | Server: Transfer code (`create` & `redeem`) | **DONE (PR)** | CP2 — Server `1058/1/0` | **PR-only** (`app/routes/transfer.py`, `app/storage_transfer.py`, `server.py`) |
| **C2** | Server: 409 anti-ping-pong guard | **DONE (PR)** | CP2 — Server `1058/1/0` | **PR-only** (touches `app/routes/alerts.py`) |
| **C3** | App: Device transfer UI, guest restore & 409 cleanup (10 locales) | **DONE** | CP2 — PC `656/0/0` | Needs owner 2-phone real-device smoke test after server PR deploy |
| **CP2** | **Checkpoint 2** | **GREEN** | Server `1058/1/0`, PC `656/0/0` | Confirmed by owner |
| **D1** | "About" section & `AppConfig` link constants | **DONE** | CP3 (`55e6318`), PC `665/0/0` | **`NEEDS_USER`** for `PRIVACY_POLICY_URL`, `TERMS_URL`, `SUPPORT_EMAIL` |
| **D2** | "Delete all my data" (`POST /api/device/erase` + app wipe) | **DONE** | CP3 (`55e6318`), Server `1061/1/0`, PC `665/0/0` | Token-scoped only; preserves other `user_default` guests |
| **D3** | Store Data Safety sheet (`docs/STORE_DATA_SAFETY.md`) | **DONE** | Report only | Built from full codebase audit |
| **D4** | Android permissions audit (`docs/PLAY_PERMISSIONS.md`) | **DONE** | Report only | Manifest untouched; flagged 4 Play-restricted permissions |
| **CP3** | **Checkpoint 3** | **GREEN** | `55e6318` — Server `1061/1/0`, PC `665/0/0` | Confirmed by owner |
| **E1** | Server: `market_next_open_utc` & `server_now_utc` | **DONE (PR)** | CP4 (`7edda00`), Server GREEN | **PR-only** (touches `app/models.py` & `app/routes/alerts.py`) |
| **E2** | App model + sync + in-memory `clockOffset` | **DONE** | CP4 (`7edda00`), PC `675/0/0` | `AlertRule`, `ServerAlertService`, `BourseAlertDraft` |
| **E3** | Pure `formatCountdown(Duration)` + 10 locales | **DONE** | CP4 (`7edda00`), PC `675/0/0` | `countdown_formatter.dart` + Persian-digit support |
| **E4** | Watchlist card & "Check now" countdown display | **DONE** | CP4 (`7edda00`), PC `675/0/0` | Device local for global markets; Tehran time for `tsetmc` |
| **E5** | Market events unified countdown | **DONE** | CP4 (`7edda00`), PC `675/0/0` | `EventScheduleFormatter` delegates to E3 formatter |
| **CP4** | **Checkpoint 4** | **GREEN** | `7edda00` — Server GREEN, PC `675/0/0` | Confirmed by owner |
| **F1** | Share Studio end-to-end verification report | **DONE** | Report only (`F1.md`) | End-to-end Android `toImage` + `FileProvider` + `ACTION_SEND` verified; 0 PII leaks |
| **F2** | Conditional Share Studio fix | **DONE (SKIPPED)** | Skipped (`F2.md`) | Not triggered because F1 confirmed real-device path works |
| **G1** | Key rotation runbook (`docs/KEY_ROTATION_RUNBOOK.md`) | **NEEDS_USER** | Runbook only | Owner must rotate live keys (`server360`, `aegkala.com`, etc.) & protect `main` |
| **G2** | `IB-17b` server-only decision (`docs/IB17B_DECISION.md`) | **DONE** | Report only | Documented Option A vs B; kept Option A (server-only) |
| **G3** | TSETMC technical usage notes (`docs/TSETMC_USAGE_NOTES.md`) | **NEEDS_USER** | Report only | Factual endpoints/rates/caches sheet for owner licensing review |
| **G4** | Crypto soak evidence & cleanup candidates | **NEEDS_USER** | Report only (`G4.md`) | No `.git` / live `server360` logs in container; owner checks `T_cutover + 14d/28d` |
| **G5** | Release checklist (`docs/RELEASE_CHECKLIST.md`) | **DONE** | Checklist only | Found `signingConfigs.debug` blocker, empty `API_KEY` default, `applicationId` |
| **CP5** | **Checkpoint 5** | **GREEN** | Owner reported `RESULT : GREEN` | No code modified since CP4 (`7edda00`) |
| **H / 44** | iOS preparation (`44a-0` etc.) | **LOCKED (NOT STARTED)** | — | Do not start unless owner says `"start iOS"` |

---

## 2. Every Decision Taken on the Owner's Behalf

1. **A1 (Disk Quota Monitor):** Hooked `start_disk_quota_monitor()` in `server.py` *outside* `if IRAN_BOURSE_ENABLED` so host quota monitoring runs even when Bourse is disabled; implemented non-blocking pure-Python `os.scandir` in `asyncio.to_thread` (avoiding `du` subprocess calls); set warning throttle to 6h (`85%–94.9%`), critical repeat to 1h (`>=95%`), plus a `5.0s` startup delay so short-lived FastAPI lifespan tests exit cleanly.
2. **A4 (Hide Subscription Surface):** Applied the Master Plan default decision and tied all visibility (`SettingsPage` navigation card, account-header tier chip, and `AppShell` widget `openSubscriptionPlans` deep link) to `ENFORCE_SUBSCRIPTION` (`SubscriptionPolicy.isSubscriptionUiEnabled`). Owner retains veto right.
3. **B1 / B2 / B3 (Scheduled Quiet Hours):**
   - Used Dart weekday bitmask `Monday = bit 0` .. `Sunday = bit 6` (`0x7F`) and evaluated DST purely via local wall clock.
   - Resolved `AlertRule.breakThroughQuiet` directly from local `<docsDir>/alerts.json` inside `NotificationService` so FCM background isolates work without changing server code; notifications without a matching rule/alert ID (e.g., market events) default to `breakThroughQuiet = false` (silent).
   - Enforced strict precedence: `breakThroughQuiet` NEVER overrides manual Silent Mode.
   - Placed Quiet Hours UI inside `AlarmSoundSettingsPage` (ordered Sat→Fri for `fa/ar/ckb`, Mon→Sun for LTR languages).
   - Added the `breakThroughQuiet` switch not only to `create_alert_flow.dart`, but also to the Iranian Bourse alert form (`bourse_notification_options_card.dart`, `bourse_alert_form_page.dart`, `bourse_alert_draft.dart`).
   - Replaced overlapping async file writes in `SettingsService.update` with `File.writeAsStringSync(..., flush: true)` after discovering rapid sequential UI taps could corrupt `settings.json`.
4. **C1 / C2 / C3 (Device Transfer):**
   - Held active 8-character transfer codes strictly in memory (10-minute TTL; server restart invalidates active codes) and trusted `X-Forwarded-For` for rate limiting only when the direct peer is loopback (`127.0.0.1` / `::1`).
   - On duplicate alert `id` during redeem, retained the `new_token` record (inheriting `telegram_chat_id` if missing) and dropped the `old_token` duplicate.
   - Implemented the 409 anti-ping-pong check via `JSONResponse(409, {"status": "transferred"})` before lock acquisition, DNS checks, or DB writes.
   - Kept the transfer code strictly Latin uppercase (`XXXX-XXXX`, LTR) even in Persian-digit mode while honoring `persianPriceDigits` on the countdown and moved count. Reused existing `clearLocalOnly` and `restoreUserAlertsFromCloud(userEmail: 'user_default')`.
5. **D1 / D2 (Store Compliance):**
   - Reused Android's existing native `MethodChannel` (`openExternalUrl` → `Intent.ACTION_VIEW`) in `MainActivity.kt` and `AlarmerNativePlugin.kt` rather than adding `url_launcher` to `pubspec.yaml`.
   - Scoped `POST /api/device/erase` strictly to `fcm_token` across `alerts_db.json`, `fcm_outbox.json`, `delivery_journal.json`, `transferred_tokens.json`, and in-memory `_ACTIVE_CODES`, deliberately leaving `user_profiles.json` and `device_health.json` untouched so other guest devices under shared `user_default` are protected.
6. **E1–E5 (Next Open & Countdown):**
   - Exposed `get_symbol_next_open_utc` as a separate helper in `app/engine/calendar.py` rather than adding keys to `get_symbol_market_detail` (preserving exact-dict equality tests).
   - Kept `clockOffset = serverNow - deviceNow` in memory only (not persisted across reboots).
   - Used `'d'`, `'h'`, `'m'` short units with `'در {countdown} دیگر'` in `fa.dart` to match the exact Master Plan format (`"در ۲d ۵h دیگر · دوشنبه ۰۹:۳۰"`).
   - Extended `CheckOutcome.serverManaged` SnackBar feedback to append the Tehran Bourse countdown when a Bourse rule is closed, and updated `test/market_events_live_calendar_test.dart`'s 3h 30m Persian assertion from `'تا ۳ ساعت و ۳۰ دقیقه دیگر'` to `'در ۳h ۳۰m دیگر'`.
7. **F1 / F2 (Share Image):** Accepted the existing native `MethodChannel` + `FileProvider` pipeline without adding `share_plus`, and skipped F2.
8. **G1 / G2 / G4 / G5 (Release Gates):** Kept `app/security.py` single-key validation untouched in G1; kept `IB-17b` server-only (Option A) in G2; separated zero-risk server fallbacks from test-coupled/`iran_market` adapters in G4; recommended zero extra crash-reporting SDK for v1 release in G5 (preserving Data Safety "Crash logs: Not collected" and avoiding Iranian-ISP telemetry blocks).

---

## 3. Consolidated `NEEDS_USER` Items (Owner Action Required)

### Technical & Release Blockers
1. **G5 — Release Signing & Build Configuration (`docs/RELEASE_CHECKLIST.md`):**
   - Replace `signingConfigs.debug` on `buildTypes.release` in `android/app/build.gradle:56` with a real upload `.jks` keystore (+ 2 offline backups + `android/key.properties` + release SHA-1/SHA-256 added to Firebase Console / `google-services.json`).
   - Decide final `applicationId` (`com.example.bitcoin_checker` in `android/app/build.gradle:31,46` vs custom reverse-domain ID) **before** first Google Play / Bazaar upload.
   - Always pass `--dart-define=API_KEY=...` when running `flutter build appbundle --release` (or APK), because `ServerAlertService._apiKey` defaults to `''`.
   - Address `docs/PLAY_PERMISSIONS.md` flags before Play Console upload (`USE_EXACT_ALARM`, `FOREGROUND_SERVICE_DATA_SYNC`, `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, `CAMERA`, `usesCleartextTraffic="true"`).
2. **G1 — Secret & Key Rotation (`docs/KEY_ROTATION_RUNBOOK.md`):**
   - Execute rotation on `server360`, `aegkala.com`, Firebase, Telegram (if ever exposed in dev/test), GitHub, and SSH before building public release artifacts; enable GitHub branch protection on `main`.
3. **D1 — Legal & Support Links (`lib/core/config.dart`):**
   - Supply production `PRIVACY_POLICY_URL`, `TERMS_URL`, and `SUPPORT_EMAIL` (either via `--dart-define` or `config.dart` constants) and fill Google Play Data Safety using `docs/STORE_DATA_SAFETY.md`.
4. **PR Merges & GitHub Hygiene (Rule 0.2 & Master Plan §5):**
   - Open/merge **separate PRs** (never direct push to `main`) for changes touching PR-gated files:
     - **C1+C2:** `app/routes/alerts.py` (+ `app/routes/transfer.py`, `app/storage_transfer.py`, `server.py`, `tests/test_transfer.py`)
     - **E1:** `app/models.py` & `app/routes/alerts.py` (+ `app/engine/calendar.py`, `tests/test_market_next_open_utc.py`)
   - Deploy server PRs to `server360` before testing/releasing C3 and E4 mobile builds.
   - Handle PR #30 / PRs #21–#22 / stale branches per §5.

### Server Checks & Legal / Device Verifications
5. **A2 (`docs/phase_reports/A2.md`):** Run read-only `du -sh ~/venv_verify ~/.trash`, `ls -la`, `ps aux`, and `crontab -l` on `server360` to confirm nothing uses `~/venv_verify` before deleting (~148 MB).
6. **G4 (`docs/phase_reports/G4.md`):** Run the read-only `git log`, `grep '^CRYPTO_' .env`, `zgrep server.log*`, and `/api/status` commands on `server360` to determine actual `T_cutover`, whether live V2 flags are enabled in `.env`, and whether `T_cutover + 14d` / `28d` has passed before deleting any legacy crypto fallbacks.
7. **G3 (`docs/TSETMC_USAGE_NOTES.md`):** Resolve TSETMC / TSE data licensing or permission requirements using the factual technical summary before wide public promotion.
8. **Optional Owner Confirmations / Veto:**
   - **A4:** Confirm keeping `ENFORCE_SUBSCRIPTION=false` (hidden subscription UI) or veto.
   - **F1:** Optional brand polish — decide whether Share Studio cards should unify `"Alarmer"` vs `"AlertG"`, `@aegkalair_bot` vs `@Profi_car_bot`, and manifest label `BitcoinChecker`.
9. **Real-Device & Live Tests (§5):**
   - **Group C:** 2-phone real-device transfer + 409 ping-pong smoke test against updated `server360`.
   - **Saturday Market-Hours Test:** §5 checklist B (status dots, last-checked line, countdowns, Check now, duplicate notification count phone vs Telegram, 10 palettes, dot turning closed after 12:30 Tehran).

---

## 4. Deviations from `docs/PRE_RELEASE_MASTER_PLAN.md`

1. **Workspace Tooling / Environment:** The build container had no `.git` metadata, no Flutter SDK, no `pytest`/`fastapi`, and no network/SSH access to `server360`. Therefore container-side commits were omitted and full `check.ps1` / `pytest` runs were executed by the owner at CP1–CP5. At CP5, the owner confirmed `RESULT : GREEN` without pasting full line counts, so exact CP5 numeric counts beyond CP4 (`7edda00`, PC `675/0/0`) are recorded honestly as `unknown` / owner-confirmed `RESULT : GREEN`.
2. **A1 (`app/ops/disk_quota.py` & `server.py`):** Added package marker `app/ops/__init__.py` and `stop_disk_quota_monitor()` on lifespan shutdown in `server.py`; hooked startup outside `IRAN_BOURSE_ENABLED` guard so quota alerts work even in `IRAN_BOURSE_ENABLED=0` environments; added a 6h warning interval (`85%–94.9%`) alongside the plan's hourly `>=95%` repeat.
3. **B2 (`NotificationService`):** Also gated `NotificationService.showCriticalAlert` in addition to `enqueueCriticalAlert` so both notification paths share one guard.
4. **B3 (Quiet Hours UI):**
   - Extended "هشدار مهم" (`breakThroughQuiet`) to the dedicated Iranian Bourse alert form (`bourse_notification_options_card.dart`, `bourse_alert_form_page.dart`, `bourse_alert_draft.dart`) in addition to `create_alert_flow.dart` (the two Bourse switch strings sit directly in Persian inside `bourse_notification_options_card.dart` matching that module's convention rather than 10-locale keys).
   - Fixed a pre-existing race condition in `SettingsService.update` (switched to atomic `writeAsStringSync`) discovered while writing B3 widget tests.
5. **C1/C2 (`app/routes/transfer.py`):**
   - Reused `app.state._db_lock` with in-place `storage.ALERTS_DB` mutation (rather than a separate `_transfer_lock`) and added `/transfer/create` & `/transfer/redeem` root aliases alongside `/api/transfer/*` (consistent with `alerts.py` routing). Note: `tests/test_device_erase.py` and `test_transfer.py` were aligned to `_db_lock`.
   - C1 and C2 were verified together in one test run at CP2 before splitting out PR-gated server files (`alerts.py`).
6. **C3 (`ServerAlertService.createAlertOnServer`):** Removed a pre-existing `debugPrint` statement that logged raw payloads containing `fcm_token`, and wired `httpClientForTesting` so C3 widget/sync tests could mock alert creation.
7. **D1 (URL Launching):** Avoided adding `url_launcher` to `pubspec.yaml`; instead implemented `"openExternalUrl"` (`Intent.ACTION_VIEW`) on the existing Android `MethodChannel` bridge (`MainActivity.kt` and `AlarmerNativePlugin.kt`).
8. **D2 (`/api/device/erase`):** Added `erase_transfer_records_for_token` inside `app/storage_transfer.py`, added `SettingsService.resetToFactoryDefaults()` and `FCMNotificationService.resetToken()`, and mounted `device_erase_router` in `server.py`.
9. **E2/E4/E5 (Countdowns):** Preserved `serverMarketNextOpenUtc`/`serverNowUtc` in `BourseAlertDraft.toAlertRule`; appended the Tehran Bourse countdown to `CheckOutcome.serverManaged` when closed (`scheduler_service.dart`); updated `test/market_events_live_calendar_test.dart`'s 3h 30m Persian string expectation to match the new compact E3 formatter.
10. **F2:** Marked `DONE / SKIPPED` per F1 findings with zero code changes.

---

## 5. Files Outside the Plan That Were Changed

*(Files modified or created beyond the modules explicitly named in §3 of `docs/PRE_RELEASE_MASTER_PLAN.md`, excluding files inherently implied by "10 locales", "Settings UI", and unit/widget test files.)*

### Server & Tests
- `app/ops/__init__.py` — new package marker for A1.
- `server.py` — lifespan start/stop hooks for `disk_quota` (A1), router registration for `transfer_router` (C1) and `device_erase_router` (D2).
- `app/storage_transfer.py` — created in C1, also extended in D2 (`erase_transfer_records_for_token`).

### Flutter / Android Code
- `lib/features/settings/services/settings_service.dart` — B1 quiet-hours mutators, B3 atomic `writeAsStringSync` concurrency fix, D2 `resetToFactoryDefaults()`.
- `lib/core/services/fcm_notification_service.dart` — D2 `resetToken()` for full local data wipe.
- `lib/core/utils/app_lifecycle_helper.dart`, `android/app/src/main/kotlin/com/example/bitcoin_checker/MainActivity.kt`, `plugins/alarmer_native/android/src/main/kotlin/com/example/alarmer_native/AlarmerNativePlugin.kt` — D1 native `openExternalUrl` bridge instead of adding a pub dependency.
- `lib/core/config.dart` — D1 added `appVersionBuild = '3.7.0+35'` alongside `privacyPolicyUrl`/`termsUrl`/`supportEmail`.
- `lib/features/settings/widgets/settings_group_widgets.dart` — B3 optional `switchKey` parameter on `SettingsSwitchRow`.
- `lib/features/iran_bourse/alerts/bourse_alert_draft.dart`, `bourse_notification_options_card.dart`, `bourse_alert_form_page.dart` — B3 (`breakThroughQuiet` toggle on Bourse alerts) & E2 (preserving `serverMarketNextOpenUtc`/`serverNowUtc` on edit).
- `lib/features/alert_engine/repositories/json_alert_rule_repository.dart` & `lib/app/navigation/app_shell.dart` — A4 widget deep-link guard (`AppShell`), C3 `clearLocalOnly` registration & one-time transferred dialog (`AppShell`).
- `lib/features/alert_engine/scheduler/scheduler_service.dart` & `lib/features/watchlist/pages/watchlist_page.dart` — E4 countdown forwarding on `CheckOutcome.serverManaged` and Watchlist clock/Persian-digit forwarding.
- `test/subscription_tiers_test.dart` (A4 updated into dual pin test) and `test/market_events_live_calendar_test.dart` (E5 updated 3h 30m Persian countdown assertion).

### Documentation & Reports Created
- `docs/STORE_DATA_SAFETY.md` (D3), `docs/PLAY_PERMISSIONS.md` (D4), `docs/KEY_ROTATION_RUNBOOK.md` (G1), `docs/IB17B_DECISION.md` (G2), `docs/TSETMC_USAGE_NOTES.md` (G3), `docs/RELEASE_CHECKLIST.md` (G5)
- `docs/phase_reports/A1.md` .. `G5.md`, `INDEX.md`, `QUESTIONS.md`, `FINAL_SUMMARY.md`

---

## 6. Things Still Risky Before Public Release (Honest Assessment)

1. **CRITICAL — Release APK/AAB Currently Signed with Debug Key (`android/app/build.gradle:56`):** `release { signingConfig = signingConfigs.debug }` will be rejected by Google Play / Cafe Bazaar / Myket or lock the app to debug signatures permanently.
2. **CRITICAL — Empty `API_KEY` Default (`lib/core/services/server_alert_service.dart:77`):** Building without `--dart-define=API_KEY=...` compiles an empty key `''`, causing every sync/transfer/erase/status request to fail with `401`.
3. **CRITICAL — Unfinalized Package ID (`android/app/build.gradle:31,46`):** `com.example.bitcoin_checker` is a placeholder and cannot be changed on Google Play after the first public upload.
4. **HIGH — Live Secrets & GitHub `main` Protection (`G1`):** Any secrets used in `.env`, scripts, dev builds, or chats must be rotated before launch, and `require_api_key` in `app/security.py` currently accepts only a single `API_KEY` (meaning *future* zero-downtime key rotation after users install v1 will require a PR supporting comma-separated dual keys).
5. **HIGH — Server PRs Not Yet Merged & Deployed (`C1+C2`, `E1`):** `DeviceTransferPage` (C3) and `market_next_open_utc` countdowns (E4) rely on C1+C2 and E1 running on `server360`.
6. **HIGH — Google Play Permission Restrictions (`docs/PLAY_PERMISSIONS.md`):** `USE_EXACT_ALARM`, `FOREGROUND_SERVICE_DATA_SYNC`, `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, `CAMERA`, and `android:usesCleartextTraffic="true"` risk Play rejection unless cleaned up or declared with justification videos.
7. **MEDIUM — TSETMC Redistribution / Licensing (`G3`):** Upstream data comes from `old.tsetmc.com` and `cdn.tsetmc.com` via `aegkala.com`; legal/permission clearance is still unconfirmed.
8. **MEDIUM — Unverified Crypto V2 Production Soak & Default-False Env Flags (`G4`):** `CRYPTO_STRICT_V2`, `CRYPTO_ENGINE_V2`, `CRYPTO_STAGE_B_ENABLED`, and `CRYPTO_STREAM_ENABLED` still default to `false` in `app/config.py:111-142`; actual production `T_cutover` date and 14d/28d stability on `server360` are `unknown` until live logs are inspected.
9. **MEDIUM — Empty Legal/Support URLs (`D1`):** Privacy Policy, Terms of Use, and Support Email are `''` (hidden) until supplied; store listings require a live Privacy Policy URL matching `docs/STORE_DATA_SAFETY.md`.
10. **MEDIUM — Iranian Device Distribution (No GMS):** Cafe Bazaar / Myket devices lacking Google Play Services may not receive FCM wakes reliably; foreground polling + Telegram bot fallback must be documented/tested on such devices (`docs/RELEASE_CHECKLIST.md`).
11. **LOW — Known Non-Blocking Polish / Edge Items Logged in Audits:**
    - **F1 Brand Strings:** `SocialAlertCard` shows `"Alarmer"` + `@aegkalair_bot`, `SocialEventCard1x1` shows `"AlertG"` + `@aegkalair_bot`, `AppLifecycleHelper` references `@Profi_car_bot`, `AndroidManifest.xml` label is `BitcoinChecker`.
    - **A3 Daily Interval Mismatch:** `BourseAlertFormPage` lets users pick up to 30 days while server `app/security.py::_clamp_interval` silently clamps to 7 days (`86400 * 7`).
    - **G2 Check Now Offline UX (`tsetmc`):** Manual "Check now" on a Bourse rule while `server360` is unreachable returns `CheckOutcome.serverManaged` instead of `CheckOutcome.offline`.
    - **D2 Shared Guest Tables:** `user_profiles.json` and `device_health.json` are keyed by `user_id` (`user_default`), not full FCM token, so `/api/device/erase` leaves those two guest-shared tables untouched.
    - **A1 Host Disk Quota:** `~/venv_verify` & `~/.trash` status on `server360` (`A2`) not yet verified live.
    - **Group H (iOS):** `ios/` folder does not exist; iOS release readiness has not been scoped or started.
