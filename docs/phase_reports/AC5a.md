# Phase AC5a — `AuthService` و ذخیره‌ی امن `session_token`

- **وضعیت:** DONE (تأییدشده روی PC مالک — فایل PR-gated: `pubspec.yaml`)
- **کامیت(ها) / شاخه:** `3c6b82e` روی برنچ/PR شامل `pubspec.yaml` (**PR لازم** برای `pubspec.yaml`)
- **فایل‌های تغییریافته / اضافه‌شده:**
  - `pubspec.yaml` (افزودن `flutter_secure_storage: ^9.2.2` — PR لازم)
  - `lib/core/services/auth_service.dart` (جدید — `AuthStatus`، `AuthState`، `AuthSecureStorage`، `FlutterAuthSecureStorage` و `AuthService`)
  - `lib/core/services/google_auth_service.dart` (حذف stub توضیحی `AUTH-OFF-1` و نگه‌داری wrapper سازگار با `AuthService.instance.isSignedIn` برای فراخواننده موجود)
  - `test/auth_service_test.dart` (جدید — ۴ تست واحد با fake secure storage برای `init` مهمان، `setSession`، بازیابی پس از راه‌اندازی مجدد و `clear`، و بررسی عدم ذخیره‌ی توکن خام در `settings.json`)
  - `docs/phase_reports/AC5a.md` (جدید)

## رفتار پیاده‌سازی‌شده
- `AuthService`:
  - `ValueNotifier<AuthState> state` با دو حالت `guest` و `signedIn(acctId, providers)` (به همراه `emailMasked` / `telegramUsername` نمایشی).
  - `Future<void> init()` برای بازیابی نشست از `AuthSecureStorage` (با بازگشت امن به `guest` در صورت نبود یا خطای ذخیره‌سازی).
  - `String? get sessionToken` (نگهداری فقط در حافظه و `FlutterSecureStorage` با `encryptedSharedPreferences: true`؛ هرگز در `settings.json` یا `SharedPreferences` نوشته نمی‌شود).
  - `Future<void> setSession(token, acctId, providers, ...)` و `Future<void> clear()`.
  - در صورت اتصال اختیاری به `SettingsService`، فقط مقدار نمایشی `AppSettings.userEmail` به‌روزرسانی/پاک می‌شود و هیچ تغییری در منطق اشتراک (`isPremium`) یا `heartbeat` داده نمی‌شود.
- هنوز هیچ UI یا تماس شبکه‌ای در این فاز اضافه نشده است.

## تست‌های اجراشده (خروجی واقعی)
- روی PC مالک (`3c6b82e`):
```text
PS C:\Users\0xFaridAmp\StudioProjects\AlertGG> flutter test --no-pub test/auth_service_test.dart
Flutter assets will be downloaded from https://storage.flutter-io.cn. Make sure you trust this source!
00:12 +4: All tests passed!
PS C:\Users\0xFaridAmp\StudioProjects\AlertGG> powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull
Running flutter analyze ...
Running flutter test ... (this can take a minute or two)

================= SUMMARY =================
commit : 3c6b82e (pull skipped)
[OK]   analyze : No issues found
[OK]   test    : +729 passed, 0 skipped, 0 failed
time   : 0m 46s

logs   : C:\Users\0XFARI~1\AppData\Local\Temp\alertg_check_analyze.log
         C:\Users\0XFARI~1\AppData\Local\Temp\alertg_check_test.log
RESULT : GREEN
```

## تصمیم‌های فنی
- تعریف رابط `AuthSecureStorage` با پیاده‌سازی پیش‌فرض `FlutterAuthSecureStorage` و سازنده‌ی تزریق‌پذیر در `AuthService` اجازه می‌دهد هم تک‌نمونه‌ی `AuthService.instance` در اپ کار کند و هم تست‌های واحد کاملاً بدون کانال پلتفرم با fake storage اجرا شوند.

## ریسک‌ها
- بعد از افزودن `flutter_secure_storage` در `pubspec.yaml`، `flutter pub get` با منبع `storage.flutter-io.cn` روی PC مالک با موفقیت انجام شد. فایل `pubspec.yaml` همچنان نیازمند PR جداگانه است.

## نیاز به تست دستی مالک
1. اطمینان از ماندن `pubspec.yaml` روی PR جداگانه پیش از merge به `main`.
