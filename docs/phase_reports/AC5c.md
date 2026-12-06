# Phase AC5c — ورود با Google در اپ (`AuthService.signInWithGoogle`)

- **وضعیت:** DONE (تأییدشده روی PC مالک با fake؛ تست واقعی گوگل منتظر تحویل `GOOGLE_SERVER_CLIENT_ID`، `applicationId` نهایی و SHA-1 کیستور؛ فایل PR-gated: `pubspec.yaml`)
- **کامیت(ها) / شاخه:** `eeba1b2`، `390cda3` (**PR لازم** برای `pubspec.yaml`)
- **فایل‌های تغییریافته / اضافه‌شده:**
  - `pubspec.yaml` (افزودن `google_sign_in: ^6.2.1` — **PR لازم**)
  - `lib/core/config.dart` (افزودن `AppConfig.googleServerClientId` با `--dart-define=GOOGLE_SERVER_CLIENT_ID` و پیش‌فرض خالی `''`)
  - `lib/core/services/auth_service.dart` (افزودن `AuthResultStatus`، `AuthResult`، رابط تزریق‌پذیر `GoogleSignInClient` / `FlutterGoogleSignInClient`، `isGoogleSignInConfigured`، `maskEmail`، `AuthService.httpClientForTesting` و `signInWithGoogle()` با پشتیبانی از `link` هنگام وجود session)
  - `test/auth_google_flow_test.dart` (جدید — ۵ تست واحد با fake برای حالت `notConfigured`، ورود موفق + ارسال `fcm_token`، لغو کاربر، `401 invalid_token` و خطای شبکه، و حالت اتصال روش دوم / `409 already_linked`)
  - `docs/phase_reports/AC5c.md` (جدید)

## رفتار پیاده‌سازی‌شده
- **`AppConfig.googleServerClientId`:** از `--dart-define=GOOGLE_SERVER_CLIENT_ID` خوانده می‌شود و به‌صورت پیش‌فرض خالی (`''`) است. متد `AuthService.isGoogleSignInConfigured` / `isGoogleSignInEnabled` در نبود مقدار `false` برمی‌گرداند تا لایه‌های UI دکمه‌ی گوگل را مخفی کنند و `signInWithGoogle()` نیز بدون کرش `AuthResultStatus.notConfigured` برگرداند.
- **جریان `signInWithGoogle()`:** از `GoogleSignInClient` (در تولید `GoogleSignIn(serverClientId: ..., scopes: ['email'])`) `idToken` و ایمیل نمایشی می‌گیرد، سپس با `fcm_token` فعلی (`FCMNotificationService.getFCMToken()`) به `POST /api/auth/google` می‌فرستد و با `setSession` نشست را فقط در `AuthSecureStorage` ذخیره می‌کند (ایمیل نمایشی با `maskEmail` هم‌شکل سرور ماسک می‌شود).
- **اتصال روش دوم (`link`) و خطاها:** اگر دستگاه از قبل وارد شده باشد، هدر `Authorization: Bearer ...` نیز همراه درخواست ارسال می‌شود تا با پاسخ `status: "linked"` روش گوگل به همان `acct_id` اضافه شود و در تعارض `409 already_linked` یا `401` / خطای شبکه / لغو کاربر بدون کرش نتیجه‌ی مناسب برگردد.
- `android/app/build.gradle` نیازی به تغییر نداشت (`minSdk = 24` و `com.google.gms.google-services` از قبل فعال هستند).

## تست‌های اجراشده (خروجی واقعی)
- روی PC مالک (`390cda3`):
```text
PS C:\Users\0xFaridAmp\StudioProjects\AlertGG> flutter test --no-pub test/auth_google_flow_test.dart
Flutter assets will be downloaded from https://storage.flutter-io.cn. Make sure you trust this source!
00:02 +5: All tests passed!

PS C:\Users\0xFaridAmp\StudioProjects\AlertGG> powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull
Running flutter analyze ...
Running flutter test ... (this can take a minute or two)

================= SUMMARY =================
commit : 390cda3 (pull skipped)
[OK]   analyze : No issues found
[OK]   test    : +740 passed, 0 skipped, 0 failed
time   : 0m 36s

logs   : C:\Users\0XFARI~1\AppData\Local\Temp\alertg_check_analyze.log
         C:\Users\0XFARI~1\AppData\Local\Temp\alertg_check_test.log
RESULT : GREEN
```

## تصمیم‌های فنی
- استفاده از `google_sign_in: ^6.2.1` پشت رابط `GoogleSignInClient` باعث شد کل جریان بدون وابستگی به پلتفرم در تست‌ها قابل شبیه‌سازی باشد و روی `build.gradle` فعلی اندروید تغییر اضافی اعمال نشود.

## ریسک‌ها / موارد نیازمند اقدام مالک پیش از تست واقعی
- برای آزمایش روی گوشی واقعی (فازهای پایانی): تحویل `GOOGLE_SERVER_CLIENT_ID` و `GOOGLE_CLIENT_IDS`، نهایی‌کردن `applicationId` و ثبت SHA-1 کیستور release در Google Cloud / Firebase لازم است.
- یادآوری PR: `pubspec.yaml` در برنچ/PR جداگانه بماند.
