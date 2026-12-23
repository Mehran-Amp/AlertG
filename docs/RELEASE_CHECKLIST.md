# ANI PriceAlert — Android Release Build & Store Submission Checklist (Phase G5 / 28)

Audit-verified against `android/app/build.gradle`, `android/settings.gradle`, `android/gradle.properties`, `pubspec.yaml`, `lib/core/config.dart`, `lib/core/services/server_alert_service.dart`, `lib/features/subscription/services/subscription_policy.dart`, and `docs/STORE_DATA_SAFETY.md`.

> **Rule 0.4:** Never hardcode or commit real keys. Examples below use `000000` as placeholder for `API_KEY`.

---

## 1. Release Signing & Keystore (CRITICAL BLOCKER TODAY)

**Current finding (`android/app/build.gradle:54-58`):**
```groovy
    buildTypes {
        release {
            signingConfig = signingConfigs.debug
        }
    }
```
Today `release` builds are signed with the **debug keystore** — Google Play, Cafe Bazaar, and Myket reject debug-signed APKs/AABs.

### Steps before first release build:
1. **Generate an upload/release keystore (outside the git repo, e.g. `%USERPROFILE%\keys\anipricealert-upload.jks`):**
   ```powershell
   keytool -genkey -v -keystore "$env:USERPROFILE\keys\anipricealert-upload.jks" `
     -keyalg RSA -keysize 2048 -validity 10000 -alias anipricealert_release
   ```
2. **Back up the keystore + passwords immediately in at least 2 offline/encrypted locations** (password manager + offline USB). Losing this key prevents future updates on Cafe Bazaar/Myket (and requires Play App Signing upload-key reset on Google Play).
3. **Create git-ignored `android/key.properties`:**
   ```properties
   storePassword=<KEYSTORE_PASSWORD>
   keyPassword=<KEY_PASSWORD>
   keyAlias=anipricealert_release
   storeFile=C:/Users/<YOU>/keys/anipricealert-upload.jks
   ```
4. **Confirm `.gitignore` ignores `*.jks`, `*.keystore`, and `android/key.properties`**, then wire `signingConfigs.release` in `android/app/build.gradle` before building the store bundle.
5. **Firebase SHA fingerprints:** Once generated, run `keytool -list -v -keystore ...` and add the **release** SHA-1 / SHA-256 (plus Google Play App Signing SHA-1 if enrolled in Play App Signing) in Firebase Console → Project Settings → Android App, then re-download `android/app/google-services.json`.

---

## 2. Version Bump & Compile-Time Constants

1. **Bump version consistently in BOTH files:**
   - `pubspec.yaml:4`: `version: 3.7.0+35` → increment versionName & build number (e.g. `3.7.0+36` or `3.8.0+36`).
   - `lib/core/config.dart:34`: `static const String appVersionBuild = '3.7.0+35';` → **must match `pubspec.yaml`** (shown in Settings → About).
   - **Important (applicationId check):** `android/app/build.gradle:31,46` currently uses `com.example.bitcoin_checker`. Confirm whether you intend to publish under `com.example.bitcoin_checker` (which Google Play allows as long as unique, though Cafe Bazaar/Play prefer your own domain like `com.faridamp.anipricealert`) — changing `applicationId` requires updating Firebase `google-services.json` + AndroidManifest/FileProvider/MethodChannel references. Decide **before** the very first store upload (cannot be changed after publishing!).
2. **Subscription Paywall Flag (`ENFORCE_SUBSCRIPTION`):**
   - `lib/features/subscription/services/subscription_policy.dart:10-11` defaults to **`false`** (`kSubscriptionPaywallEnforced = false`).
   - **Keep `ENFORCE_SUBSCRIPTION=false`** (do not pass `true`) for v1 release so pricing/buy UI stays hidden per Phase A4 and Master Plan §2.
3. **API Key & About Section Defines (MUST be supplied via `--dart-define`):**
   - `SERVER_URL`: defaults to `'https://aisocialfeed.com'` (`lib/core/services/server_alert_service.dart:76`).
   - `API_KEY`: defaults to **empty string `''`** (`server_alert_service.dart:77`) — omitting `--dart-define=API_KEY=...` breaks all server API calls with `HTTP 401`!
   - `PRIVACY_POLICY_URL`, `TERMS_URL`, `SUPPORT_EMAIL`: empty by default (`lib/core/config.dart:20-31`) — pass your live URLs & email for store compliance (`NEEDS_USER` from Phase D1).
   - `STORE_CHANNEL`: optional store tag (`defaultValue: 'direct'`, `lib/features/subscription/models/subscription_tier.dart:95`) — pass `play`, `bazaar`, `myket`, or `direct`.
4. **`google-services.json` Guard:**
   - Ensure the real `android/app/google-services.json` (git-ignored) is present; `android/app/build.gradle:16-20` aborts release/bundle builds if missing.

---

## 3. Release Build Commands (`appbundle` & store APKs)

**Google Play (AAB — required by Play Console):**
```powershell
flutter clean
flutter pub get
flutter build appbundle --release `
  --dart-define=SERVER_URL=https://aisocialfeed.com `
  --dart-define=API_KEY=000000 `
  --dart-define=ENFORCE_SUBSCRIPTION=false `
  --dart-define=STORE_CHANNEL=play `
  --dart-define=PRIVACY_POLICY_URL=https://YOUR_DOMAIN/privacy `
  --dart-define=TERMS_URL=https://YOUR_DOMAIN/terms `
  --dart-define=SUPPORT_EMAIL=support@YOUR_DOMAIN
```
*(Replace `000000` with your rotated production `API_KEY` from Phase G1, and your real URLs/email.)*

**Cafe Bazaar / Myket / Direct distribution (split APKs or universal APK — note Bazaar also accepts APK; use `--dart-define=STORE_CHANNEL=bazaar` or `myket`):**
```powershell
flutter build apk --release --split-per-abi `
  --dart-define=SERVER_URL=https://aisocialfeed.com `
  --dart-define=API_KEY=000000 `
  --dart-define=ENFORCE_SUBSCRIPTION=false `
  --dart-define=STORE_CHANNEL=bazaar `
  --dart-define=PRIVACY_POLICY_URL=https://YOUR_DOMAIN/privacy `
  --dart-define=TERMS_URL=https://YOUR_DOMAIN/terms `
  --dart-define=SUPPORT_EMAIL=support@YOUR_DOMAIN
```

---

## 4. Minify / Shrink (R8) & Firebase Keep-Rule Check

**Current state (`android/app/build.gradle`):**
- Neither `minifyEnabled true` nor `shrinkResources true` is configured in `buildTypes.release` (both default to `false`), and `android/app/proguard-rules.pro` does not exist yet.
- AGP version is `8.11.1` with Kotlin `2.2.20` (`android/settings.gradle:24-25`).

**If enabling R8 (`minifyEnabled true` + `shrinkResources true`) before release:**
1. Create `android/app/proguard-rules.pro` and reference it via `proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'`.
2. Verify consumer ProGuard rules shipped inside `firebase-messaging`, `firebase-common`, `flutter_local_notifications`, `flutter_background_service`, and `audioplayers` are preserved, and add explicit `-keep` rules for:
   - `com.example.bitcoin_checker.**` (`MainActivity`, `AlarmerBentoWidgetProvider`, receivers/services declared in `AndroidManifest.xml`)
   - `com.example.alarmer_native.**` (`plugins/alarmer_native`)
   - `com.google.firebase.**` / `com.google.android.gms.**` (`@Keep` / messaging callbacks)
   - Keep raw audio notification resources if referenced dynamically by `flutter_local_notifications` (`res/raw/*` via `res/raw/keep.xml` `<resources xmlns:tools="http://schemas.android.com/tools" tools:keep="@raw/*" />` so `shrinkResources true` does NOT strip notification ringtones!).
3. **Mandatory test after enabling R8:** Install the **minified release APK** (`flutter install --release`) on Android 14 + Android 15 and test FCM push arrival, custom alarm ringtones, background isolate execution, Bento home widget tap, and Share Studio `FileProvider` intent — never upload an R8 build without real-device release testing!

---

## 5. Crash Reporting Options & Data Safety Impact

**Current codebase (`pubspec.yaml` + `docs/STORE_DATA_SAFETY.md`):**
- **Zero** crash-reporting or analytics SDKs (`firebase_crashlytics`, `sentry_flutter`) are currently installed. Diagnostic logs stay strictly on-device (`service_log.txt`, capped at 200 KB).

| Option | Pros | Cons / Data Safety Impact | Recommendation |
|---|---|---|---|
| **A. Keep no crash SDK in v1 (status quo)** | Zero extra third-party SDKs, smallest APK, **Google Play Console Crash vitals** already provides native ANR/crash stack traces when installed from Play, and `docs/STORE_DATA_SAFETY.md` stays accurate ("Crash logs: Not collected by SDK"). | Limited Dart stack symbolication for crashes outside Play (Cafe Bazaar/Myket/sideloaded). | **Recommended for initial v1 release** (fast, minimal privacy footprint). |
| **B. Add `firebase_crashlytics`** | Automatic Dart + native crash grouping across Play, Bazaar, and Myket. | Increases Play Data Safety disclosures (must update *App info and performance → Crash logs & Diagnostics* + upload mapping/symbols; requires `google-services` Crashlytics Gradle plugin and Firebase console setup). Plus blocked/throttled on some Iranian ISPs without VPN. | Consider in v1.1 if field crashes occur. |
| **C. Add `sentry_flutter`** | Works reliably across Iranian networks (can self-host/relay) without Play Services dependency. | Paid/quota service + must update Privacy Policy and Play Data Safety (*Crash logs / Device IDs*). | Alternative to B for Iranian stores. |

---

## 6. Iranian Store Distribution Notes (Cafe Bazaar & Myket)

1. **Devices Without Google Play Services (GMS):**
   - Many Iranian/Huawei users run devices without GMS or with outdated/firewalled Google Play Services.
   - Because push notifications use `firebase_messaging` (`FCM`), on non-GMS devices FCM token generation returns empty/fails (`FCM` unavailable) or Doze/Sanctions block Google FCM sockets.
2. **Reliability Mitigations Already in ANI PriceAlert:**
   - **Foreground Service (`dataSync` / permanent notification ID `777`):** Keeps app-side polling / WebSocket (`WS_ENABLED` when enabled) alive for non-Bourse alerts while online.
   - **Telegram Channel Fallback (`app/notifier/outbox.py` + `app/routes/telegram.py`):** Server outbox tracks delivery ACK (`ACK_WAITS=45,90,180`s) and automatically falls back to **Telegram** (`TELEGRAM_FALLBACK_COOLDOWN_SECONDS=900`) when a device fails to ACK FCM! Highlight Telegram linking in Settings clearly for Bazaar/Myket users without reliable FCM.
3. **Store Review Notes:**
   - Keep `ENFORCE_SUBSCRIPTION=false` unless Cafe Bazaar (`poolakey`) / Myket (`myket_iap`) billing SDKs are integrated later.
   - Declare `USE_EXACT_ALARM` / `SCHEDULE_EXACT_ALARM`, `USE_FULL_SCREEN_INTENT`, `FOREGROUND_SERVICE_DATA_SYNC`, and `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` accurately in store forms per `docs/PLAY_PERMISSIONS.md` (Phase D4) — or remove unused restricted permissions if Play review requests scope reduction.

---

## 7. Final Pre-Release Smoke Test List

1. **Automated Test Gates (MUST BE 100% GREEN):**
   - **PC (`check.ps1`):** `powershell -ExecutionPolicy Bypass -File .\check.ps1` (`flutter analyze --no-pub lib test` + `flutter test --no-pub`, all 675+ tests GREEN, 0 analyzer issues).
   - **Server (`server360`):** `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests` (and Bourse suite with `tests/test_iran_bourse*.py`), 0 failures.
   - **Live Health:** `curl -H "X-API-Key: $K" https://aisocialfeed.com/health/deep` → `HTTP 200 {"status":"ok"}`.
2. **Manual Device Matrix (`docs/release_gate.md` + Master Plan Groups B–F):**
   - Signed **release** APK/AAB installed cleanly on Android 14 and Android 15+:
     - Create crypto alert + non-crypto global alert + Iranian Bourse (`tsetmc`) alert.
     - Verify closed-market countdown & Check Now (`Group E`: compact `5h 20m`, local clock for global, Tehran time for Bourse).
     - Verify Scheduled Quiet Hours (`Group B`: quiet window suppresses sound/vibration/flash/TTS while still showing silent notification & history; `breakThroughQuiet` overrides quiet hours only, not manual silent mode; Telegram unaffected).
     - Verify Transfer Code on **2 real phones** (`Group C`: create code on Phone A → redeem on Phone B → alerts move, Phone A clears rules & shows one-time transferred dialog without re-pushing).
     - Verify Share Studio (`Group F`: 1:1 & 9:16 alert card and 1:1 event card export crisp PNG via Android Share Sheet).
     - Verify About links & **Delete All My Data** (`Group D`: Privacy/Terms/Support open cleanly; 2-step erase removes server alerts/transfer records and resets app to onboarding).
     - Saturday Bourse market-hours checklist (`Master Plan §5`: live price dots, `Last checked`, Check Now, duplicate count check, 10 themes, dot closed after 12:30 Tehran).
     - Verify Telegram fallback when phone notifications are disabled or offline (`docs/release_gate.md` row 2.10).
