# ANI PriceAlert — Store Data Safety & Privacy Audit (`STORE_DATA_SAFETY.md`)

**Phases:** D3 (`STORE_DATA_SAFETY` baseline) + **AC7a** (Updated for Account System v1)  
**Source:** Direct code audit of `lib/`, `app/`, `server.py`, `pubspec.yaml`, and `android/app/src/main/AndroidManifest.xml` (no assumptions or memory).

This document maps every user-related datum handled by the ANI PriceAlert Android client and FastAPI server to feed:
1. The **Google Play Console "Data safety" form** (including Account Deletion disclosure), and
2. The public **Privacy Policy**, **Terms of Use**, and **Delete Account** pages (`docs/privacy_policy.html`, `docs/terms.html`, `docs/delete_account.html`).

---

## 1. Executive Summary for Google Play "Data Safety" Questionnaire

| Google Play Question | Answer for Current Release (Optional Guest Mode + Account System v1, `ENFORCE_SUBSCRIPTION = false`) |
|---|---|
| **Does your app allow users to create an account or sign in?** | **Yes — Optional sign-in** via **Google Sign-In** (if `GOOGLE_SERVER_CLIENT_ID` is configured) or **Telegram Bot Login** (`@ANIPriceAlert_bot`). Users may also use all core alerting features in **Guest mode** without signing in. |
| **Does your app collect or share any of the required user data types?** | **Yes** — Device or other IDs (`fcm_token`), App activity / user-generated financial alert rules, optional Telegram ID / chat ID, and (only if user signs in) Google email / `sub` or Telegram numeric user ID + `@username`. |
| **Is all of the user data collected by your app encrypted in transit?** | **Yes** (`https://` REST API & `wss://` WebSocket over TLS) |
| **Do you provide a way for users to request that their data / account is deleted?** | **Yes** — Both **in-app** (**Settings → Account → Delete Account** calling `DELETE /api/account`, and guest **Settings → Delete all my data** calling `POST /api/device/erase`) and **web/email fallback** (`docs/delete_account.html` / `mehran.aminpoor@gmail.com`). |
| **Is any data shared with third parties for advertising or marketing?** | **No** (Zero ad SDKs, zero analytics/crash-tracking SDKs) |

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
    - `transferred_tokens.json` (irreversible `sha256(token)` hash only, on guest transfer or account single-device takeover).
    - `device_health.json` (last 6 characters `fcm_token_tail` only).
- **Retention:** Retained while the device or account has active alerts; wiped immediately on account deletion (`DELETE /api/account`) or guest erase (`POST /api/device/erase`).

---

### 2.2. Alert Rules & User Settings ("App activity / User-generated content")
- **What is collected:**
  - Market symbol (`BTCUSDT`, `USD_IRT`, `FOLD`, etc.), exchange/source, condition type, direction, trigger mode (`oneShot` / `recurring`), target price/percentage, optional custom note (`customNote`), and per-rule notification preferences (`soundEnabled`, `vibrationEnabled`, `flashEnabled`, `ttsEnabled`, `breakThroughQuiet`, etc., inside `raw_rule`).
  - App preferences (`settings.json`): UI language, theme palette, quiet-hours schedule, alarm sound preset, calendar preference, subscription tier snapshot.
- **Code references:**
  - Client: `lib/features/alert_engine/models/alert_rule.dart`, `lib/features/alert_engine/repositories/json_alert_rule_repository.dart`, `lib/features/settings/models/app_settings.dart`, `lib/features/settings/services/settings_service.dart`.
  - Server: `app/routes/alerts.py` (`POST /api/alerts/sync`, `POST /api/alerts`, `GET /api/alerts/{user_id}`, `POST /api/alerts/claim`), `app/storage.py`.
- **Where stored:**
  - **Device:** `<ApplicationDocumentsDirectory>/alerts.json` (plus `.bak` backup), `sync_baseline.json`, `settings.json`.
  - **Server:** `alerts_db.json` bound either to `user_default` + device `fcm_token` (guest mode) or `acct_<id>` (signed-in account).
- **Retention:** Until the user deletes the alert, signs out/deletes account (`DELETE /api/account`), or runs guest erase (`POST /api/device/erase`).

---

### 2.3. Telegram Login Identity & Bot Notification Chat ID ("User identifiers")
- **What is collected:**
  - **Optional Telegram Login (`AC3a`/`AC3b`/`AC5d`):** Verified numeric Telegram user ID (`tg_uid`) and optional Telegram username (`@username`) confirmed after the user taps Start in `@ANIPriceAlert_bot` using a single-use deep-link nonce (`https://t.me/<bot>?start=login_<nonce>`).
  - **Telegram Bot Alert Chat ID:** Numeric `telegram_chat_id` auto-bound when signing in or linking with Telegram (if permitted by subscription entitlements and not opted out) or manually connected in Settings → Telegram Notifications (`USER_PROFILES_DB[acct_id]`).
- **Code references:**
  - Client: `lib/core/services/auth_service.dart`, `lib/core/utils/app_lifecycle_helper.dart`, `lib/features/settings/pages/subpages/telegram_settings_page.dart`, `lib/features/settings/services/settings_service.dart`.
  - Server: `app/auth_telegram_state.py`, `app/routes/auth.py` (`/api/auth/telegram/start`, `/api/auth/telegram/poll`), `app/routes/user.py` (`/api/user/{user_id}/telegram`), `app/notifier/telegram.py`, `app/storage.py` (`user_profiles.json`, `alerts_db.json`).
- **Where stored & TTL:**
  - `telegram_login_nonces.json`: temporary login nonces with **SHA-256 hashed** `poll_secret` only (never raw `poll_secret`); **600s (10-minute) TTL**, single-use consumed on poll.
  - `accounts.json`: linked `telegram` provider record (`subject = tg_uid`, optional `username`).
  - `user_profiles.json` & `settings.json`: `telegram_chat_id`, connection/opt-out flag (`telegram_alerts_opted_out`), and `last_telegram_chat.txt`.
- **Retention:** Cleared when the user disconnects Telegram alerts, deletes account (`DELETE /api/account`), or runs guest erase (`POST /api/device/erase`).

---

### 2.4. Optional Google Account & Session Tokens ("Personal info" & Auth Identifiers)
- **What is collected if the user signs in with Google (`AC2a` / `AC5c`):**
  - Google OAuth verified `sub` (immutable provider subject ID) and verified email address (`email` verified server-side via `google-auth` signature/audience validation in `app/routes/auth.py`).
  - Note: In the UI (`AuthService.maskEmail` & `account_page.dart`), emails are shown masked (`f***@domain.com`).
  - Internal account ID (`acct_<id>`) & linked providers list stored in `accounts.json`.
  - **Session Token Handling (`AC1`/`AC2b`/`AC5a`):** The server issues a cryptographically random bearer session token whose raw value is stored **only on the client inside Android EncryptedSharedPreferences** (`flutter_secure_storage`, keys `alertg_auth_session_token` / `alertg_auth_acct_id`) and **never stored raw on the server** — the server stores only its **SHA-256 hex digest** in `accounts.json` with a **180-day sliding/issue TTL** and revokes prior tokens on logout (`POST /api/auth/logout`) or single-device login takeover.
- **Code references:** `app/accounts.py`, `app/routes/auth.py`, `app/security.py`, `lib/core/services/auth_service.dart`, `lib/features/settings/pages/subpages/account_page.dart`.
- **Google Play Data Safety Note:** Because sign-in is optional and supports Google OAuth, declare **Email address** and **User IDs (`acct_id` / external auth `sub` & Telegram ID)** as **Collected (Optional — Account management & App functionality)**.

---

### 2.5. Notification History & Delivery Journal ("App activity")
- **Device:** `<ApplicationDocumentsDirectory>/notifications.json` (max 200 records) and `pending_acks.json`.
- **Server:** `delivery_journal.json` (automatically pruned after **24 hours**, `JOURNAL_TTL_SEC = 86400`) and `fcm_outbox.json` (expires after **1 hour**, `MAX_TTL_SEC = 3600`, or on ACK).
- **Retention:** Wiped immediately upon `DELETE /api/account` or `POST /api/device/erase`.

---

### 2.6. Device Health Heartbeat & Local Service Logs ("App info and performance → Diagnostics")
- **Server Heartbeat (`POST /api/device/heartbeat`):** `user_id` (authenticated `acct_id` or guest `user_default`), last 6 characters of FCM token (`fcm_token_tail`), `app_version`, boolean health flags (`notifications_enabled`, `battery_unrestricted`, `fgs_running`), and `ts_ms` stored in `device_health.json` (overwritten per account/device).
- **On-Device Service Log (`service_log.txt`):** Local rolling diagnostic text file capped at **200 KB**. Never automatically uploaded to the server.

---

### 2.7. Crash Reporting & Third-Party Analytics SDKs
- **Code audit result:** **None collected.**
  - Checked `pubspec.yaml`, `android/build.gradle`, and `android/app/build.gradle`:
  - **No** Firebase Crashlytics, **no** Firebase Analytics, **no** Sentry, **no** Bugsnag, **no** Facebook/Meta SDK, **no** Google Mobile Ads / AdMob.
  - Only `firebase_core` and `firebase_messaging` are included solely for FCM push delivery.

---

## 3. Who Can Access the Data & Security Controls

1. **In Transit:** All client-to-server traffic uses HTTPS and WSS over TLS.
2. **API & Session Authorization (`app/security.py`):**
   - Client API endpoints require `X-API-Key` verified in constant time (`hmac.compare_digest`).
   - Non-guest operations (`user_id` starting with `acct_` or non-`user_default` when `AUTH_ENFORCE=true`) strictly require `Authorization: Bearer <session_token>` verified against the SHA-256 session hash in `accounts.json` and matching the authenticated `acct_id`.
   - Guest operations (`user_default`) are strictly scoped to the caller's `fcm_token`.
3. **Single-Device Session Enforcement:** Signing in on a second device revokes the prior device's session hash (`accounts.create_session` + `transferred_tokens`), rebinds account alerts to the new device's FCM token, and returns `409` on the old device so local guest-state cleanup runs immediately without duplicate alerts.

---

## 4. Third-Party Data Sharing

| Third Party | Data Sent | Why It Is Sent | User Identifiers Shared? |
|---|---|---|---|
| **Google Firebase Cloud Messaging (FCM)** | `fcm_token` + alert notification payload (symbol, triggered price, alert title/body) | Delivering push notifications to the user's Android device via `app/notifier/fcm.py` | Only the device's FCM registration token and alert text |
| **Telegram Bot API (`api.telegram.org`)** | `telegram_chat_id` + login confirmation / alert text | Completing Telegram login and delivering alert notifications via `app/notifier/telegram.py` | Only the user's Telegram `chat_id` and message text |
| **Google OAuth (`accounts.google.com`)** | Google ID token verified via `google-auth` | Authenticating optional "Continue with Google" login | Verified Google token only |
| **Market Price Providers** (Crypto, Global Stocks, Forex/Macro, Iran Bourse) | Public market ticker symbols only (e.g., `BTCUSDT`, `FOLD`) | Fetching live market prices on server & client | **Zero user data** (no tokens, emails, chat IDs, or user IDs) |

---

## 5. How Data & Account Deletion Works (End-to-End)

Users can permanently delete their account and/or device data in two ways:

1. **In-App Account Deletion (Signed-In Users):**
   - Open **Settings → Account → Delete Account** and complete the two-step confirmation dialog.
   - Calls `DELETE /api/account` (`app/routes/auth.py` + `app/accounts.py`) with `Authorization: Bearer <session_token>`.
   - Permanently deletes the `accounts.json` entry (all linked Google/Telegram identities + hashed session tokens), deletes all alerts owned by `acct_id`, clears `USER_PROFILES_DB[acct_id]`, cleans FCM outbox/journal entries, clears local files/settings/alerts + `flutter_secure_storage` keys, and rotates the device FCM token.
   - Offline Safety Guard: If offline/error, local state is preserved so the user can retry safely without leaving orphaned cloud data.
2. **In-App Guest Data Deletion (Guest Mode):**
   - Open **Settings → Data & Backup → Delete all my data** and complete the two-step confirmation dialog.
   - Calls `POST /api/device/erase` (`app/routes/device_erase.py`) scoped strictly to `fcm_token`, wiping server alerts/outbox/journal/transfer ledger entries, wiping local alerts/notifications/settings, rotating the FCM token, and returning to the onboarding wizard.
3. **Web / Email Request (`docs/delete_account.html`):**
   - Email `mehran.aminpoor@gmail.com` from the registered email or providing the linked Telegram username / numeric ID when device access is unavailable; completed within 7 business days.
