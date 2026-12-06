# Phase AC5b — هدر `Authorization` و مدیریت `401 session_invalid` / `403 auth_required`

- **وضعیت:** PENDING_PC_VERIFY (تغییرات کدی و تست‌ها در کانتینر نوشته شدند؛ اجرای `flutter analyze` و `flutter test` روی PC مالک لازم است. هیچ فایل PR-gated تغییر نکرده است)
- **کامیت(ها) / شاخه:** در محیط کانتینر `.git` وجود ندارد. پیام کامیت پیشنهادی: `feat(AC5b): add Authorization header and 401/403 handling in ServerAlertService`
- **فایل‌های تغییریافته / اضافه‌شده:**
  - `lib/core/services/server_alert_service.dart` (افزودن هدر `Authorization: Bearer ...` در `_buildHeaders`، اعلان `sessionExpiredNoticePending`، هندلر `_handleAuthResponse` برای `401 session_invalid` و `403 auth_required`، استفاده‌ی یکسان از `acctId` واقعی در حالت ورود و پشتیبانی کامل `httpClientForTesting` بدون دست‌زدن به منطق `409 transferred` / `X1`)
  - `test/server_alert_auth_header_test.dart` (جدید — ۶ تست واحد برای نبود هدر در مهمان، وجود هدر و `acct_id` در حالت ورود، بازگشت به مهمان و حفظ آلارم‌های محلی در `401 session_invalid`، حفظ نشست در `401` کلید API، حفظ رفتار مهمان در `403 auth_required` و دست‌نخورده‌ماندن `409 transferred` / `X1`)
  - `docs/phase_reports/AC5b.md` (جدید)

## رفتار پیاده‌سازی‌شده
- **هدر `Authorization`:** متد `_buildHeaders()` در `ServerAlertService` مقدار `AuthService.sessionToken` را می‌خواند؛ در صورت ورود کاربر، هدر `Authorization: Bearer <token>` را به همه‌ی درخواست‌های سرور (از جمله `syncAllRulesToServer`، `createAlertOnServer`، `refreshServerAlertStatuses`، `restoreUserAlertsFromCloud`، `claimGuestAlerts`، `deleteAlertFromServer`، `get`/`post` که شامل `DeviceHealthService` نیز هست و سایر مسیرها) اضافه می‌کند. برای مهمان هیچ هدر `Authorization` ارسال نمی‌شود.
- **تطابق `user_id` با `acct_id` در حالت ورود:** چون `AuthService` در `SettingsService` برای نمایش، ایمیل ماسک‌شده یا نام کاربری می‌گذارد (`AC5a`)، متدهای `getEffectiveUserId()`، `_doSyncAllRulesToServer()` و `createAlertOnServer()` هنگام `isSignedIn == true` شناسه‌ی واقعی `acctId` را به‌عنوان `user_id` ارسال می‌کنند تا با گارد `AC4a` سرور (`resolve_owner`) ناسازگاری پیش نیاید. در حالت مهمان رفتار قبلی (`user_default`) دقیقاً حفظ شده است.
- **پاسخ `401 session_invalid`:** با تشخیص `{"status": "session_invalid"}` یا `{"detail": {"status": "session_invalid"}}`، نشست با `AuthService.clear()` پاک می‌شود (دستگاه مهمان می‌شود)، `sessionExpiredNoticePending.value = true` (هم‌الگو با `transferredNoticePending` + متد `markSessionExpiredNoticeConsumed()`) ست می‌شود و **آلارم‌های محلی کاربر به هیچ وجه پاک نمی‌شوند**. خطاهای `401` مربوط به `API_KEY` باعث پاک‌شدن نشست نمی‌شوند.
- **پاسخ `403 auth_required`:** اگر برای کاربر مهمان رخ دهد، لاگ می‌شود و بدون پاک‌کردن آلارم‌ها یا کرش، رفتار مهمان حفظ می‌گردد؛ در `syncAllRulesToServer` از زمان‌بندی retry بی‌مورد روی `401 session_invalid` / `403 auth_required` جلوگیری شد.
- **منطق `409 transferred` / `X1`:** بدون کوچک‌ترین تغییر حفظ شده است.

## تست‌های اجراشده (خروجی واقعی)
- در محیط کانتینر Flutter SDK نصب نیست. دستورات اجرای PC مالک:
```powershell
flutter test --no-pub test/server_alert_auth_header_test.dart
powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull
```

## تصمیم‌های فنی
- اضافه‌شدن `@visibleForTesting static AuthService? authServiceForTesting` در `ServerAlertService` (که در `resetSyncStateForTesting()` پاک می‌شود) امکان تست مستقل از singletone و امن بدون تماس با `FlutterSecureStorage` واقعی را فراهم کرد.
- سیم‌کشی نمایش UI برای `sessionExpiredNoticePending` در `app_shell.dart` خارج از لیست فایل‌های مجاز `AC5b` بود و برای فازهای UI (`AC6b`/`AC6d` همراه با کلیدهای ۱۰ زبان) یادداشت شد.

## ریسک‌ها
- پیش از `AC6d` که فراخوانندهٔ UI برای `sessionExpiredNoticePending` به `app_shell.dart` اضافه شود، نوتیفایر آماده است ولی هنوز دیالوگ/اسنک‌بار خودکار روی آن بسته نشده است.

## نیاز به تست دستی مالک
1. اجرای `flutter test --no-pub test/server_alert_auth_header_test.dart` و `check.ps1 -SkipPull` روی سیستم ویندوز و ارسال خروجی.
