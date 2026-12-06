# Phase AC5a — `AuthService` و ذخیره‌ی امن `session_token`

- **وضعیت:** PENDING_PC_VERIFY (کد و تست‌ها در کانتینر نوشته شدند؛ به‌علت نبودن Flutter SDK در کانتینر، اجرای `flutter pub get`، `flutter analyze` و `flutter test` روی PC مالک لازم است. فایل PR-gated: `pubspec.yaml`)
- **کامیت(ها) / شاخه:** در محیط کانتینر `.git` وجود ندارد. **PR لازم است** (`pubspec.yaml`). نام شاخه‌ی پیشنهادی: `feat/ac5a-auth-service-storage` و پیام کامیت: `feat(AC5a): add AuthService and secure session token storage`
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
- در محیط کانتینر Flutter SDK نصب نیست (`which flutter dart` خالی است).
- دستورات مورد نیاز روی PC مالک:
```powershell
flutter pub get
flutter analyze --no-pub lib test
flutter test --no-pub test/auth_service_test.dart
```
*(و پس از آن `check.ps1 -SkipPull` برای اطمینان از سبز بودن همه‌ی تست‌های ۷۲۵+ اپ).*

## تصمیم‌های فنی
- تعریف رابط `AuthSecureStorage` با پیاده‌سازی پیش‌فرض `FlutterAuthSecureStorage` و سازنده‌ی تزریق‌پذیر در `AuthService` اجازه می‌دهد هم تک‌نمونه‌ی `AuthService.instance` در اپ کار کند و هم تست‌های واحد کاملاً بدون کانال پلتفرم با fake storage اجرا شوند.

## ریسک‌ها
- بعد از افزودن `flutter_secure_storage` در `pubspec.yaml` باید حتماً پیش از `flutter analyze --no-pub` یک بار `flutter pub get` اجرا شود؛ در اندروید `minSdk = 24` قبلاً از حداقل نیاز پکیج (`18`) بالاتر است.

## نیاز به تست دستی مالک
1. باز کردن PR جداگانه برای `pubspec.yaml`.
2. اجرای `flutter pub get` و `check.ps1 -SkipPull` روی سیستم ویندوز و ارسال خروجی.
