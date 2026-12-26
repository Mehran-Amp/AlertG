# ANI PriceAlert — Android Manifest Permissions & Services Audit (`PLAY_PERMISSIONS.md`)

**Phase:** D4 (Group D — App Store Requirements, Phase 42)  
**Source:** Read-only audit of `android/app/src/main/AndroidManifest.xml` (lines 1–166) and `plugins/alarmer_native/android/src/main/AndroidManifest.xml`.  
**Constraint:** Report only — `AndroidManifest.xml` was **not** modified.

---

## 1. All `<uses-permission>` Declarations in `AndroidManifest.xml`

| # | Permission (`android:name`) | Manifest Line | Feature & Code Using It | Google Play Policy Status | Action / Declaration Needed? |
|---|---|---|---|---|---|
| 1 | `android.permission.INTERNET` | Line 5 | All market price APIs, server alert sync (`/api/alerts/sync`), WebSocket live push (`/ws/alerts`), FCM, Telegram link verification | Normal (Unrestricted) | None |
| 2 | `android.permission.ACCESS_NETWORK_STATE` | Line 6 | Checking connectivity before background sync and WebSocket reconnect | Normal (Unrestricted) | None |
| 3 | `android.permission.POST_NOTIFICATIONS` | Line 7 | Runtime notification permission on Android 13+ (API 33+) for price alerts, market events, and persistent 24/7 foreground service notification (`NotificationService`, `Permission.notification`) | Runtime permission (Unrestricted by Play policy, required on Android 13+) | None (standard runtime prompt) |
| 4 | `android.permission.WAKE_LOCK` | Line 8 | Keeping CPU awake briefly while playing alarm sound / TTS or processing a background FCM wake-up (`flutter_background_service`, `firebase_messaging`) | Normal (Unrestricted) | None |
| 5 | `android.permission.VIBRATE` | Line 9 | Vibration pattern when an alert triggers (`AlertRule.vibrationEnabled`, `NotificationService`) | Normal (Unrestricted) | None |
| 6 | `android.permission.RECEIVE_BOOT_COMPLETED` | Line 10 | Restarting scheduled notifications and background monitoring after device reboot (`ScheduledNotificationBootReceiver`) | Normal (Unrestricted) | None |
| 7 | `android.permission.SCHEDULE_EXACT_ALARM` | Line 11 | `flutter_local_notifications` scheduled notifications on Android 12+ (API 31+) | **Restricted / Special App Access** (User-revocable in system settings; Play restricts `USE_EXACT_ALARM`, while `SCHEDULE_EXACT_ALARM` is allowed when justified or user-granted) | **Review before Play submission:** See Section 4.1 below |
| 8 | `android.permission.USE_EXACT_ALARM` | Line 12 | Auto-granted exact alarm permission introduced in Android 13 (API 33) | **HIGH RESTRICTION on Google Play** — Google Play policy restricts `USE_EXACT_ALARM` strictly to apps whose core functionality is an **alarm clock** or **calendar/timer** app | **ACTION REQUIRED before Google Play submission:** Needs Play Console Exact Alarm declaration form OR removal of `USE_EXACT_ALARM` (keeping only `SCHEDULE_EXACT_ALARM` or removing both if exact scheduled local alarms are not used). See Section 4.1 |
| 9 | `android.permission.CAMERA` (with `android.hardware.camera` & `android.hardware.camera.flash` `android:required="false"`, lines 14–15) | Line 13 | LED Flashlight strobe when an alert triggers (`AlertRule.flashEnabled`, `AniPriceAlertNativePlugin.kt` using `CameraManager.setTorchMode`) | Runtime Sensitive Permission (Requires Privacy Policy disclosure) | **Note:** On Android 6.0+ (API 23+), `CameraManager.setTorchMode(cameraId, true)` does **not** require `android.permission.CAMERA`. See Section 4.4 for optional cleanup or Privacy Policy disclosure |
| 10 | `android.permission.FOREGROUND_SERVICE` | Line 18 | Base permission for running `id.flutter.flutter_background_service.BackgroundService` (24/7 monitoring & persistent status-bar clock/status notification) | Normal (paired with typed FGS permission on Android 14+) | Covered by FGS declaration (see #11) |
| 11 | `android.permission.FOREGROUND_SERVICE_DATA_SYNC` | Line 19 | Android 14+ (API 34+) typed foreground service permission for `BackgroundService` (`android:foregroundServiceType="dataSync"`) | **Requires Google Play Console Declaration Form** (Foreground Service permissions policy for targetSdk 34+) | **Declaration form + video required** in Google Play Console explaining user-initiated data sync / background alert engine (or see Section 4.3 notes) |
| 12 | `android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | Line 22 | 1-tap "Disable Battery Optimization" (`ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`) in `FirstLaunchOnboardingWizard` and `ReliabilitySettingsPage` (`AniPriceAlertNativePlugin.kt` / `MainActivity.kt`) | **Restricted by Google Play** (Acceptable Use Policy for `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`) | **High scrutiny in Play review:** See Section 4.2 below |

### Check for `USE_FULL_SCREEN_INTENT`
- **Status in `AndroidManifest.xml`:** `android.permission.USE_FULL_SCREEN_INTENT` is **NOT declared** in `android/app/src/main/AndroidManifest.xml` (nor in `plugins/alarmer_native/android/src/main/AndroidManifest.xml`).
- **Verification Needed on Release AAB:** Check the merged manifest (`build/app/intermediates/merged_manifests/release/AndroidManifest.xml`) after running `flutter build appbundle --release` to ensure `flutter_local_notifications` does not inject `USE_FULL_SCREEN_INTENT` via manifest merger; if it does, add `tools:node="remove"` unless a Play Console full-screen intent declaration is filed.

---

## 2. All `<service>`, `<receiver>`, and `<provider>` Declarations

| Component Type | `android:name` | Manifest Lines | Attributes / Service Type | Purpose & Feature | Play Restriction / Notes |
|---|---|---|---|---|---|
| `<service>` | `id.flutter.flutter_background_service.BackgroundService` | 51–55 | `android:enabled="true"`, `android:exported="true"`, `android:foregroundServiceType="dataSync"` | Runs the 24/7 background alert engine, WebSocket client, and persistent Jalali/Gregorian/Hijri status notification | Requires **Foreground Service (`dataSync`) declaration** in Google Play Console (targetSdk 34+) |
| `<service>` | `.AniPriceAlertWidgetService` | 115–118 | `android:permission="android.permission.BIND_REMOTEVIEWS"`, `android:exported="false"` | Populates the scrollable `ListView` inside the classic home-screen `AppWidget` (`AniPriceAlertAppWidgetProvider`) | Unrestricted |
| `<receiver>` | `com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver` | 58–60 | `android:exported="false"` | Fires scheduled local notifications (`flutter_local_notifications`) | Unrestricted |
| `<receiver>` | `com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver` | 61–80 | `android:exported="true"`, `android:directBootAware="true"`, priority `999` (`BOOT_COMPLETED`, `LOCKED_BOOT_COMPLETED`, `MY_PACKAGE_REPLACED`, `QUICKBOOT_POWERON`, `REBOOT`, `USER_PRESENT`) | Restores scheduled notifications after reboot / app update across standard Android and OEM (MIUI/Samsung/HTC) ROMs | Unrestricted (uses `RECEIVE_BOOT_COMPLETED`) |
| `<receiver>` | `.AniPriceAlertAppWidgetProvider` | 83–95 | `android:exported="true"`, `@xml/anipricealert_widget_info` | Classic scrollable Android home-screen widget displaying live alert cards | Unrestricted |
| `<receiver>` | `.AniPriceAlertBentoWidgetProvider` | 98–112 | `android:exported="true"`, `@xml/anipricealert_bento_widget_info` | Modern 4x2 Bento Grid (2x2 tiles) home-screen widget with paging & refresh actions | Unrestricted |
| `<provider>` | `androidx.core.content.FileProvider` | 129–137 | `android:authorities="${applicationId}.fileprovider"`, `android:exported="false"`, `android:grantUriPermissions="true"`, `@xml/file_paths` | Securely shares rendered 1:1 / 9:16 PNG alert & market-event cards from cache to external apps (`MainActivity.kt` → `shareFile`) | Unrestricted (standard Android best practice) |

---

## 3. Application Attributes & `<queries>` (Package Visibility)

1. **`android:usesCleartextTraffic="true"` (Line 28):**
   - Currently enabled on `<application>`. While production endpoints use `https://api.12345678.ir` and `wss://api.12345678.ir`, Play Store security scanners (and Android Network Security Config best practices) recommend setting `usesCleartextTraffic="false"` in production release builds unless a specific cleartext local bridge is required.
2. **`package="com.faridamp.anipricealert"` (Line 2):**
   - Google Play rejects packages starting with `com.example.*`. Before uploading the first AAB to Google Play Console, the application ID in `android/app/build.gradle` / `AndroidManifest.xml` must be changed from `com.faridamp.anipricealert` to the final production reverse-domain identifier (and matched in `google-services.json`).
3. **`<queries>` (Lines 145–164):**
   - `android.intent.action.PROCESS_TEXT` (Flutter text selection action).
   - `android.intent.action.TTS_SERVICE` (Android 11+ package visibility for system Text-To-Speech engines used by spoken alerts in `AniPriceAlertNativePlugin.kt`).
   - 10 OEM security/battery manager package names (`com.miui.securitycenter`, `com.samsung.android.lool`, `com.samsung.android.sm`, `com.huawei.systemmanager`, `com.coloros.safecenter`, `com.oppo.safe`, `com.vivo.permissionmanager`, `com.iqoo.secure`, `com.oneplus.security`, `com.asus.mobilemanager`) so the onboarding/reliability helper can check if an OEM autostart settings activity exists before launching it.
   - **Play Policy Status:** Explicit `<package>` and `<intent>` entries in `<queries>` are fully compliant with Google Play's Package Visibility policy (unlike `QUERY_ALL_PACKAGES`, which is **not** used).

---

## 4. Google Play Restricted Permissions — Detailed Action Matrix

### 4.1. `USE_EXACT_ALARM` (Line 12) & `SCHEDULE_EXACT_ALARM` (Line 11) — **HIGH PRIORITY**
- **Why Google Play restricts it:** Starting with Android 13/14 targetSdk requirements, Google Play Console blocks AAB uploads declaring `android.permission.USE_EXACT_ALARM` unless the developer submits an **Exact Alarm Declaration Form** AND Google Play reviewers agree the app's primary purpose is an alarm clock or calendar/reminder app.
- **How ANI PriceAlert triggers alerts today:** Price alerts and market-event notifications are triggered in real time by the **server (`server360` via FCM + WebSocket)** and the **foreground/background polling loop**, calling `flutterLocalNotificationsPlugin.show(...)` immediately (not `zonedSchedule` exact calendar alarms).
- **Recommendation for Owner:**
  - Before uploading to Google Play, **remove `android.permission.USE_EXACT_ALARM`** (Line 12) — and optionally `SCHEDULE_EXACT_ALARM` (Line 11) if `zonedSchedule` is not used — so the AAB is not rejected by Google Play's automated `USE_EXACT_ALARM` policy gate. (No change is needed for Cafe Bazaar / Myket or direct APK distribution.)

### 4.2. `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` (Line 22) — **DECLARATION / REVIEW ATTENTION**
- **Why Google Play restricts it:** Google Play requires a core-functionality justification for firing `Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` directly.
- **Options for Google Play submission:**
  1. **Submit Declaration:** In Google Play Console → *App content → Permissions declaration*, declare that real-time financial price/liquidation alarms require timely background wake-up when FCM is delayed/throttled by OEM Doze rules.
  2. **Fallback if Play rejects the direct dialog:** Keep the reliability guide routing users to the standard `Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS` list screen (which does **not** require `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` in the manifest).

### 4.3. `FOREGROUND_SERVICE` & `FOREGROUND_SERVICE_DATA_SYNC` (Lines 18–19, 51–55) — **PLAY CONSOLE FORM REQUIRED**
- **Requirement:** For apps targeting Android 14+ (API 34+), Google Play Console requires completing the **Foreground Service (`dataSync`) declaration** under *App content* and providing a short screen-recording link showing the persistent notification and explaining how the user controls/toggles the service in Settings.

### 4.4. `CAMERA` Permission (Line 13) — **PRIVACY POLICY / OPTIONAL REMOVAL**
- **Why it is in the manifest:** Used for the optional LED Flash Strobe (`flashEnabled`) when an alert triggers (`AniPriceAlertNativePlugin.kt` → `CameraManager.setTorchMode`).
- **Technical fact:** `CameraManager.setTorchMode(cameraId, enabled)` (API 23+) works **without** `android.permission.CAMERA`. Because declaring `android.permission.CAMERA` causes Google Play Store to list "Camera / take pictures and videos" in the app's permission prompt and requires a camera disclosure in the Privacy Policy, you can either:
  1. Disclose in the Privacy Policy that the camera hardware flag is used strictly to toggle the rear LED flashlight (`setTorchMode`) for visual alert strobes and never captures photos or video, **or**
  2. Remove `<uses-permission android:name="android.permission.CAMERA" />` (keeping `<uses-feature android:name="android.hardware.camera.flash" android:required="false" />`) after verifying on a physical test phone that `setTorchMode` still blinks the LED.
