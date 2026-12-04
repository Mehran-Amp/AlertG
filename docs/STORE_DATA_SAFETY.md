# AlertG — Store Data Safety & Privacy Audit (`STORE_DATA_SAFETY.md`)

**Phase:** D3 (Group D — App Store Requirements, Phase 42)  
**Source:** Direct code audit of `lib/`, `app/`, `server.py`, `pubspec.yaml`, and `android/app/src/main/AndroidManifest.xml` (no assumptions or memory).

This document maps every user-related datum handled by the AlertG Android client and FastAPI server to feed:
1. The **Google Play Console "Data safety" form**, and
2. The public **Privacy Policy** (`AppConfig.privacyPolicyUrl`).

---

## 1. Executive Summary for Google Play "Data Safety" Questionnaire

| Google Play Question | Answer for v1 Release (`kCloudAccountEnabled = false`, `ENFORCE_SUBSCRIPTION = false`) | Answer if Cloud Sign-In is enabled later (`kCloudAccountEnabled = true`) |
|---|---|---|
| **Does your app collect or share any of the required user data types?** | **Yes** (Device or other IDs: FCM registration token; Optional app-activity/user-defined financial alert rules & optional Telegram numeric chat ID) | **Yes** (+ Personal info: Email address, Name) |
| **Is all of the user data collected by your app encrypted in transit?** | **Yes** (`https://api.12345678.ir` & `wss://api.12345678.ir/ws/alerts` over TLS) | **Yes** |
| **Do you provide a way for users to request that their data is deleted?** | **Yes** — In-app **Settings → "حذف همه‌ی داده‌های من" ("Delete all my data")** calls `POST /api/device/erase`, wipes all server & local records, and rotates the FCM token | **Yes** |
| **Is any data shared with third parties for advertising or marketing?** | **No** (Zero ad SDKs, zero analytics/tracking SDKs) | **No** |

---

## 2. Complete Inventory of Data Collected & Stored (Code Audit)

### 2.1. FCM Device Push Token ("Device or other IDs")
- **What is collected:** Firebase Cloud Messaging registration token (`fcm_token`), or a random local fallback ID (`dev_<uuid>`) on devices without Google Play Services.
- **Code references:**
  - Client: `lib/core/services/fcm_notification_service.dart` (`getFCMToken`, `resetToken`), `lib/core/services/server_alert_service.dart`.
  - Server: `app/models.py` (`Alert.fcm_token`), `app/storage.py` (`alerts_db.json`), `app/notifier/outbox.py` (`fcm_outbox.json`, `DEAD_TOKENS`), `app/storage_transfer.py` (`transferred_tokens.json` — stores **only SHA-256 hex hashes**, never raw tokens), `app/routes/devices.py` (`device_health.json` — stores **only the last 6 characters** `fcm_token_tail`).
- **Where stored:**
  - **Device:** `<ApplicationDocumentsDirectory>/device_token.txt`.
  - **Server:**
    - `alerts_db.json` (on each active alert rule bound to that device).
    - `fcm_outbox.json` (transiently while a push notification is queued/retrying, or in `dead_tokens` if FCM reports `UNREGISTERED`).
    - `transferred_tokens.json` (irreversible `sha256(token)` hash only, when the user runs device transfer).
    - `device_health.json` (last 6 characters `fcm_token_tail` only).
    - `user_profiles.json` (only for non-`user_default` signed-in profiles; never stored on `user_default`).
- **Purpose:** App functionality — delivering real-time price and market-event push notifications to the user's phone and preventing duplicate/ghost notifications after device transfer.
- **Retention:** Retained while the device has active alerts on the server; erased immediately upon in-app **"Delete all my data"** (`POST /api/device/erase`).

---

### 2.2. Alert Rules & User Settings ("App activity / User-generated content")
- **What is collected:**
  - Market symbol (`marketSymbol`, e.g., `BTCUSDT`, `USD_IRT`, `FOLD`), exchange/source (`exchangeId`), condition type, direction, trigger mode (`oneShot` / `repeating`), target price/percentage, optional custom note (`customNote`), and per-rule notification preferences (`soundEnabled`, `ttsEnabled`, `breakThroughQuiet`, etc., inside `raw_rule`).
  - App preferences (`settings.json`): UI language, theme palette, quiet-hours schedule, alarm sound preset, calendar preference.
- **Code references:**
  - Client: `lib/features/alert_engine/models/alert_rule.dart`, `lib/features/alert_engine/repositories/json_alert_rule_repository.dart`, `lib/features/settings/models/app_settings.dart`, `lib/features/settings/services/settings_service.dart`.
  - Server: `app/routes/alerts.py` (`POST /api/alerts/sync`, `POST /api/alerts`, `GET /api/alerts/restore`), `app/storage.py`.
- **Where stored:**
  - **Device:** `<ApplicationDocumentsDirectory>/alerts.json` (plus `.bak` backup), `sync_baseline.json`, `settings.json`.
  - **Server:** `alerts_db.json` (alert rules and `raw_rule` JSON so rules can be restored after reinstall or device transfer). General UI settings (`themePalette`, `quietHoursEnabled`, etc.) remain **on-device only** except market-event subscription flags if synced via profile.
- **Purpose:** Core app functionality — 24/7 server-side and client-side price monitoring and alert triggering.
- **Retention:** Until the user deletes the individual rule or triggers **"Delete all my data"** (`POST /api/device/erase`).

---

### 2.3. Telegram Chat ID (Optional — "Other user-provided identifiers")
- **What is collected:** Numeric Telegram `chat_id` (e.g., `123456789`) when the user voluntarily links the AlertG Telegram bot (`@AlertG_Bot` / configured bot) using a 10-minute one-time verification code (`A-XXXXXX`).
- **Code references:**
  - Client: `lib/features/settings/pages/subpages/telegram_settings_page.dart`, `lib/core/services/server_alert_service.dart` (`syncTelegramChatIdToServer`, `verifyTelegramCodeOnServer`).
  - Server: `app/routes/users.py` (`TELEGRAM_VERIFY_CODES` in-memory with 600s TTL), `app/routes/telegram.py`, `app/storage.py` (`alerts_db.json` and `user_profiles.json`).
- **Where stored:**
  - **Device:** `settings.json` (`telegramChatId`) and `<ApplicationDocumentsDirectory>/last_telegram_chat.txt`.
  - **Server:** `alerts_db.json` (`alert.telegram_chat_id` on each alert for that token) and `user_profiles.json` (`telegram_chat_id`). One-time link codes live in server RAM (`TELEGRAM_VERIFY_CODES`) and expire after 10 minutes.
- **Purpose:** Optional secondary notification channel — sending triggered alert messages to the user's Telegram chat via the Telegram Bot API.
- **Retention:** Cleared when the user disconnects Telegram in Settings or runs **"Delete all my data"** (`POST /api/device/erase` removes all alerts carrying `telegram_chat_id` for that token and wipes local `settings.json` + `last_telegram_chat.txt`).

---

### 2.4. Optional Google Account Email, Display Name & Photo URL ("Personal info")
- **Status in v1 release:** **Disabled by default** (`AppConfig.kCloudAccountEnabled = false` in `lib/core/config.dart`). All users operate as guest devices (`user_id = "user_default"`).
- **What is collected if enabled (`--dart-define=CLOUD_ACCOUNT_ENABLED=true`):**
  - User email address (used as `user_id`), display name, and avatar URL stored locally in `settings.json` and `account_profile_<id>.json`; email used as profile key in `user_profiles.json` and `alerts_db.json` on the server.
- **Code references:** `lib/core/services/google_auth_service.dart`, `lib/features/settings/models/app_settings.dart`, `app/routes/users.py`.
- **Google Play Data Safety Note:** For builds shipped with default `kCloudAccountEnabled = false`, the app does **not** collect email addresses or names. If a future build enables `CLOUD_ACCOUNT_ENABLED=true`, declare *Email address* and *Name* as optional under *Personal info* (Account management / App functionality).

---

### 2.5. Notification History & Delivery Journal ("App activity")
- **What is collected:**
  - On device: triggered notification history (`NotificationLog`: title, message, symbol, triggered price, timestamp, `deliveryId`, `isSuppressed`), capped at the most recent **200 logs**.
  - On server: delivery deduplication journal (`delivery_journal.json`: `delivery_id`, `alert_id`, `channels_attempted`, `channels_succeeded`, `state`, timestamps) and pending outbox (`fcm_outbox.json`).
- **Code references:**
  - Client: `lib/features/notifications/repositories/notification_repository.dart`, `lib/core/services/delivery_ack_service.dart`.
  - Server: `app/notifier/journal.py` (`JOURNAL_TTL_SEC = 86400`), `app/notifier/outbox.py` (`MAX_TTL_SEC = 3600`).
- **Where stored:**
  - **Device:** `<ApplicationDocumentsDirectory>/notifications.json` (max 200 records) and `pending_acks.json`.
  - **Server:** `delivery_journal.json` and `fcm_outbox.json`.
- **Retention:**
  - Server `delivery_journal.json` entries are automatically pruned after **24 hours** (`JOURNAL_TTL_SEC = 86400`).
  - Server `fcm_outbox.json` entries expire after **1 hour** (`MAX_TTL_SEC = 3600`) or immediately upon delivery ACK.
  - Both server and device records are wiped immediately when the user runs **"Delete all my data"**.

---

### 2.6. Device Health Heartbeat & Local Service Logs ("App info and performance → Diagnostics")
- **What is collected:**
  - **Server Heartbeat (`POST /api/device/heartbeat`):** `user_id`, last 6 characters of FCM token (`fcm_token_tail`), `app_version`, boolean flags (`notifications_enabled`, `battery_unrestricted`, `fgs_running`), and timestamp (`ts_ms`).
  - **On-Device Service Log (`service_log.txt`):** Local rolling diagnostic text file capped at **200 KB** (trimmed to newest 100 KB on overflow) recording background service startup steps and isolate errors (`ui`, `service`, `fcm`). **Never uploaded automatically** to the server; only viewable/copyable by the user on the Debug Diagnostics screen.
- **Code references:**
  - Client: `lib/core/services/service_logger.dart`, `lib/features/settings/pages/debug_diagnostics_page.dart`.
  - Server: `app/routes/devices.py` (`device_health.json`).
- **Where stored:**
  - **Device:** `<ApplicationDocumentsDirectory>/service_log.txt` (max 200 KB).
  - **Server:** `device_health.json` (1 latest summary record per `user_id`, overwritten on each heartbeat).
- **Purpose:** Diagnosing 24/7 background alert reliability and adaptive FCM outbox retry timing.

---

### 2.7. Crash Reporting & Third-Party Analytics SDKs
- **Code audit result:** **None collected.**
  - Checked `pubspec.yaml`, `android/build.gradle`, and `android/app/build.gradle`:
  - **No** Firebase Crashlytics, **no** Firebase Analytics, **no** Sentry, **no** Bugsnag, **no** Facebook/Meta SDK, **no** Google Mobile Ads / AdMob.
  - Only `firebase_core` and `firebase_messaging` are included solely for FCM push transport.

---

## 3. Who Can Access the Data & Security Controls

1. **In Transit:** All client-to-server traffic uses HTTPS (`https://api.12345678.ir`) and WSS (`wss://api.12345678.ir/ws/alerts`).
2. **API Authentication:**
   - Client API endpoints require the `X-API-Key` header verified in constant time (`hmac.compare_digest` in `app/security.py`).
   - Administrative/diagnostic endpoints require a separate `X-Admin-Key` header (`ADMIN_DEP`).
   - All device operations (`/api/alerts/sync`, `/api/transfer/*`, `/api/device/erase`) are strictly scoped to the caller's `fcm_token` so one guest device in `user_default` can never read, modify, or delete another device's alerts.
3. **Server Storage:** JSON data files (`alerts_db.json`, `user_profiles.json`, `fcm_outbox.json`, `delivery_journal.json`, `transferred_tokens.json`, `device_health.json`) reside on the private backend host (`server360`) accessible only to the system administrator over SSH.

---

## 4. Third-Party Data Sharing

| Third Party | Data Sent | Why It Is Sent | User Identifiers Shared? |
|---|---|---|---|
| **Google Firebase Cloud Messaging (FCM)** | `fcm_token` + alert notification payload (symbol, triggered price, alert title/body) | Delivering push notifications to the user's Android device via `app/notifier/fcm.py` | Only the device's FCM registration token and alert text |
| **Telegram Bot API (`api.telegram.org`)** | `telegram_chat_id` + formatted alert text | Delivering notifications to the user's linked Telegram chat via `app/notifier/telegram.py` (only if user linked Telegram) | Only the user's Telegram `chat_id` and alert text |
| **Market Price Providers** (Binance, Bybit, OKX, KuCoin, Gate.io, Nobitex, Wallex, Ramzinex, Tabdeal, Bitpin, Abantether, Yahoo Finance, Navasan/Iran Bourse bridge) | Public market ticker symbols only (e.g., `BTCUSDT`, `FOLD`) | Fetching live market prices on the server (`app/engine/providers/`) and client (`lib/core/network/`) | **Zero user data** (no tokens, no chat IDs, no user IDs) |

---

## 5. How Data Deletion Works (End-to-End)

Users can delete all of their data at any time directly inside the app without contacting support:

1. **In-App Action:** Open **Settings → "حذف همه‌ی داده‌های من" ("Delete all my data")** and confirm the two-step dialog.
2. **Server Erasure (`POST /api/device/erase` with `{fcm_token}` in `app/routes/device_erase.py`):**
   - Deletes all alert rules bound to `fcm_token` from `ALERTS_DB` and persists `alerts_db.json` atomically.
   - Deletes all pending outbox items for `fcm_token` (or deleted alert IDs) from `OUTBOX`, removes `fcm_token` from `DEAD_TOKENS`, and persists `fcm_outbox.json`.
   - Deletes all delivery journal entries matching deleted alert IDs from `JOURNAL` and persists `delivery_journal.json`.
   - Invalidates any active in-memory 10-minute transfer codes (`_ACTIVE_CODES`) for `fcm_token` and removes any SHA-256 transfer ledger rows (`transferred_tokens.json`) where `sha256(fcm_token)` is source or destination.
   - Strictly token-scoped (`fcm_token` only; never deletes by `user_default`) and idempotent.
3. **Offline Safety Guard:** If the server is unreachable when the user taps confirm, the app aborts before wiping local files and prompts the user to retry when online so no orphaned server alerts are left behind.
4. **Local Erasure & Token Rotation (on 200 OK from server):**
   - Wipes `alerts.json`, `alerts.json.bak`, `notifications.json`, `sync_baseline.json`, `sync_pending.flag`, `pending_acks.json`, `last_telegram_chat.txt`, and any `account_profile_*.json`.
   - Calls `FCMNotificationService.resetToken()` which deletes `device_token.txt`, invokes `FirebaseMessaging.instance.deleteToken()`, and generates a fresh token.
   - Calls `SettingsService.resetToFactoryDefaults()` which deletes `settings.json`, resets in-memory settings (`hasCompletedLanguageSetup: false`), and returns the app immediately to `FirstLaunchOnboardingWizard`.
