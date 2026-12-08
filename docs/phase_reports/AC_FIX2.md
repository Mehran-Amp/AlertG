# گزارش فاز AC-FIX2 — مقداردهی `AuthService` در ایزولیت پس‌زمینه، حذف fallback ایمیل/دستگاه و پاک‌سازی `userEmail`

- **وضعیت:** `DONE` *(تغییرات کد و تست پیاده‌سازی شد؛ در محیط کانتینر `flutter`/`pwsh` و `.git` نصب نیست — اجرای نهایی `flutter analyze` / `flutter test` / `check.ps1 -SkipPull` باید روی PC مالک انجام شود)*
- **فایل‌های تغییریافته (بدون هیچ فایل PR-gated و بدون تغییر در فایل‌های سرور):**
  - `lib/features/notifications/background/background_service_manager.dart`
  - `lib/core/services/fcm_notification_service.dart`
  - `lib/core/services/server_alert_service.dart`
  - `lib/core/services/auth_service.dart`
  - `lib/features/settings/pages/subpages/account_page.dart`
  - `lib/features/settings/services/settings_service.dart`
  - `lib/features/settings/widgets/device_health_card.dart`
  - `lib/features/settings/pages/notification_health_page.dart`
  - `lib/features/settings/pages/debug_diagnostics_page.dart`
  - `lib/features/settings/pages/subpages/telegram_settings_page.dart`
  - `lib/main.dart`
  - `test/ac_fix2_auth_isolate_test.dart` (جدید)
  - `docs/phase_reports/AC_FIX2.md` (جدید)
  - `docs/phase_reports/INDEX.md`

---

## ۱. مشکل و تغییرات انجام‌شده

1. **مقداردهی `AuthService` در ایزولیت‌های مجزا پیش از هر `sync` یا `heartbeat`:**
   - در `onBackgroundServiceStart` (`lib/features/notifications/background/background_service_manager.dart`) پس از `setAsForegroundService()` و `settingsService.load()` و **پیش از** `ServerAlertService.initialize()`, `FCMNotificationService.onTokenChanged`, `FCMNotificationService.initialize`, تایمر `60s` sync، heartbeat آغازین، تایمر `15m` heartbeat و `WebSocketClientService.start`، متد `await initBackgroundAuth(settingsService)` صدا زده می‌شود (`AuthService.instance.bindSettingsService(settingsService)` + `await AuthService.instance.init()`).
   - در `onTokenChanged`، تایمر `60s` sync و تایمر `15m` heartbeat نیز پیش از استفاده `await AuthService.instance.init()` فراخوانی می‌شود تا ورود/خروج انجام‌شده در ایزولیت UI به ایزولیت سرویس منتقل شود.
   - در `applyIsolateDataReset` نیز `await AuthService.instance.clear()` اضافه شد.
   - در ورودی‌های دیگر ایزولیت جدا (`firebaseMessagingBackgroundHandler` در `lib/core/services/fcm_notification_service.dart` و `onIosBackground` در `background_service_manager.dart`) پیش از هندل پیام و ارسال ACK، `await AuthService.instance.init()` (درون `try/catch`) فراخوانی می‌شود.

2. **حذف ارسال `settings.userEmail` و استفاده از `ServerAlertService.getEffectiveUserId()`:**
   - در `background_service_manager.dart` هر دو محل `DeviceHealthService.sendHeartbeat` (آغاز سرویس و تایمر ۱۵ دقیقه‌ای)، به همراه `FCMNotificationService.onTokenChanged` و `WebSocketClientService.start` از `await ServerAlertService.getEffectiveUserId()` استفاده می‌کنند.
   - سایر فراخواننده‌های قدیمی `settings.userEmail` برای heartbeat، همگام‌سازی و وضعیت تلگرام (`main.dart`, `app_shell.dart`, `device_health_card.dart`, `notification_health_page.dart`, `debug_diagnostics_page.dart`, `settings_service.dart`, `telegram_settings_page.dart`) نیز به `ServerAlertService.getEffectiveUserId()` / `AuthService` به‌روزرسانی شدند تا نه در حالت مهمان ایمیل قدیمی بفرستند و نه در حالت واردشده ایمیل ماسک‌شده (`f***@gmail.com`) باعث خطای `403 auth_required` شود.

3. **مهمان ماندن قطعی در نبود session (`ServerAlertService.getEffectiveUserId` و مسیرهای sync/create):**
   - در `ServerAlertService.getEffectiveUserId()`، خواندن `settings.json` و بازگشت به `userEmail` و `deviceId` به‌طور کامل حذف شد. در صورت نبود `session` معتبر و `acct_id` غیرخالی، همیشه `'user_default'` برمی‌گردد.
   - در `_doSyncAllRulesToServer()` و `createAlertOnServer()` نیز fallback به `parsedSettings.userEmail` و `userId` فاقد نشست حذف شد و در نبود session همیشه `'user_default'` ارسال می‌شود.

4. **ممیزی و رفع باگ‌های پاک‌سازی `settings.userEmail` در خروج، حذف حساب و `401 session_invalid`:**
   - **خروج (`AuthService.logout` + `AccountPage._handleSignOut`):** `logout()` متد `clear()` را صدا می‌زند و از طریق `_syncDisplaySettings(null)` مقدار `userEmail = null` و `accountType = 'guest'` را در `settings.json` ذخیره می‌کند. در `AccountPage._handleSignOut` هم در صورت جدا بودن `SettingsService`، `settingsService.signOut()` تضمین شد.
   - **حذف حساب (`AuthService.deleteAccount`):** در پاسخ `200` متد `clear()` و سپس پاک‌سازی کامل D2 اجرا می‌شود. همچنین اگر `DELETE /api/account` پاسخ `401 session_invalid` برگرداند، اکنون `await clear()` فراخوانی می‌شود تا توکن منقضی و `settings.userEmail` پاک شوند.
   - **پاسخ `401 session_invalid` (`ServerAlertService._handleAuthResponse`):** این مسیر `_activeAuthService.clear()` را صدا می‌زند؛ پیش‌تر در ایزولیت پس‌زمینه به‌دلیل bind نشدن `SettingsService`، ایمیل نمایشی در `settings.json` باقی می‌ماند که با `initBackgroundAuth(settingsService)` در `onBackgroundServiceStart` این باگ برطرف شد.

---

## ۲. تست‌های اضافه‌شده (`test/ac_fix2_auth_isolate_test.dart`)

- **(الف)** `getEffectiveUserId()` بدون session حتی با پر بودن `userEmail` و `deviceId` در `settings.json` همیشه `'user_default'` برمی‌گرداند (و `syncAllRulesToServer` / `createAlertOnServer` بدون session حتی در صورت دریافت `userId` یا ایمیل روی دیسک، `'user_default'` بدون هدر `Authorization` می‌فرستند).
- **(ب)** با session معتبر (`setSession` و بازخوانی در ایزولیت جدید از طریق `BackgroundServiceManager.initBackgroundAuth`) مقدار `acct_id` برمی‌گردد.
- **(ج)** `DeviceHealthService.sendHeartbeat` و `ServerAlertService.syncAllRulesToServer` در حالت واردشده هدر `Authorization: Bearer <token>` و `user_id == acct_id` دارند و پس از `logout()`، `deleteAccount()` (`200` و `401 session_invalid`) و همچنین پاسخ `401 session_invalid` روی heartbeat/sync، به `'user_default'` (بدون هدر `Authorization`) برمی‌گردند و `settings.userEmail` هم در حافظه و هم روی دیسک (`settings.json`) پاک می‌شود.

---

## ۳. مشاهدهٔ خارج از محدوده (بدون تغییر کد طبق قانون ۰.۲)

- در بررسی کد مشخص شد `BourseAlertApi._headers()` (`lib/features/iran_bourse/alerts/bourse_alert_api.dart:150`) هدر `Authorization: Bearer` را ضمیمه نمی‌کند در حالی که `getEffectiveUserId()` در حالت واردشده `acct_id` را برمی‌گرداند؛ طبق دستور («فقط AC-FIX2») تغییری روی فایل بورس داده نشد تا با تأیید مالک بررسی شود.
