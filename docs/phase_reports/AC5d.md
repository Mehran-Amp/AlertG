# Phase AC5d — ورود با Telegram در اپ (`AuthService.signInWithTelegram`)

- **وضعیت:** DONE (تأییدشده روی PC مالک با fake؛ تست بات واقعی در CHECKPOINT-P؛ فایل PR-gated: `pubspec.yaml`)
- **کامیت(ها) / شاخه:** `5c92e8b` (**PR لازم** برای `pubspec.yaml`)
- **فایل‌های تغییریافته / اضافه‌شده:**
  - `pubspec.yaml` (افزودن `url_launcher: ^6.3.1` — **PR لازم**)
  - `lib/core/services/auth_service.dart` (افزودن `TelegramLoginPhase`، `telegramLoginPhase`، `activeTelegramDeepLink`، `_ActiveTelegramAttempt` فقط در حافظه، `signInWithTelegram()`، `checkTelegramSignInNow()` و `cancelTelegramSignIn()`)
  - `test/auth_telegram_flow_test.dart` (جدید — ۶ تست واحد با fake برای جریان `pending→pending→ok`، اطمینان از عدم ذخیره‌ی `poll_secret` روی دیسک، دکمه‌ی «بررسی دوباره»، انقضای ۱۰ دقیقه‌ای، لغو کاربر، خطاهای `401`/`503`/شبکه و حالت اتصال روش دوم / `409 already_linked`)
  - `docs/phase_reports/AC5d.md` (جدید)

## رفتار پیاده‌سازی‌شده
- **شروع و باز کردن بات:** متد `signInWithTelegram()` ابتدا به `POST /api/auth/telegram/start` درخواست می‌فرستد، سپس با `url_launcher` (`LaunchMode.externalApplication` و fallback روی `AppLifecycleHelper.openExternalUrl`) لینک `deep_link` را باز می‌کند.
- **Polling قابل لغو و امنیت `poll_secret`:** پس از باز کردن لینک، هر ۲ ثانیه (با `Timer` تک‌ضرب و قابل لغو از طریق `cancelTelegramSignIn()`) تا سقف ۱۰ دقیقه به `POST /api/auth/telegram/poll` با `{nonce, poll_secret, fcm_token}` درخواست می‌زند. مقدار `poll_secret` فقط در `_ActiveTelegramAttempt` داخل RAM نگهداری می‌شود و هرگز روی دیسک یا لاگ نوشته نمی‌شود.
- **بازگشت به اپ و خطاها:** وضعیت فعلی در `AuthService.telegramLoginPhase` (`idle | starting | waitingForBot`) منتشر می‌شود و متد `checkTelegramSignInNow()` امکان poll فوری برای دکمه‌ی «بررسی دوباره» را در UI فراهم می‌کند. پاسخ `401`/`409 already_linked`/`429`/`503`، انقضا و لغو کاربر بدون کرش و با پیام فارسی کوتاه هندل می‌شوند و در ورود/اتصال موفق، نام کاربری تلگرام با فراخوانی بهترین-تلاش `GET /api/account` تکمیل می‌گردد.

## تست‌های اجراشده (خروجی واقعی)
- روی PC مالک (`5c92e8b`):
```text
PS C:\Users\0xFaridAmp\StudioProjects\AlertGG> flutter test --no-pub test/auth_telegram_flow_test.dart
Flutter assets will be downloaded from https://storage.flutter-io.cn. Make sure you trust this source!
00:01 +6: All tests passed!

PS C:\Users\0xFaridAmp\StudioProjects\AlertGG> powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull
Running flutter analyze ...
Running flutter test ... (this can take a minute or two)

================= SUMMARY =================
commit : 5c92e8b (pull skipped)
[OK]   analyze : No issues found
[OK]   test    : +746 passed, 0 skipped, 0 failed
time   : 0m 46s

logs   : C:\Users\0XFARI~1\AppData\Local\Temp\alertg_check_analyze.log
         C:\Users\0XFARI~1\AppData\Local\Temp\alertg_check_test.log
RESULT : GREEN
```

## تصمیم‌های فنی
- استفاده از `Timer` تک‌ضرب (`_scheduleNextTelegramPoll`) به‌جای `Timer.periodic` مانع از هم‌پوشانی درخواست‌های کند شبکه روی گوشی‌های ضعیف می‌شود.
- برای تست‌پذیری بدون پلتفرم چنل واقعی، `urlLauncher`، `nowProvider`، `telegramPollInterval` و `telegramTimeoutOverride` به‌صورت اختیاری در سازنده‌ی `AuthService` تزریق می‌شوند و پیش‌فرض تولید دست‌نخورده باقی می‌ماند.

## ریسک‌ها / موارد نیازمند تست دستی مالک
- یادآوری PR: فایل `pubspec.yaml` باید در برنچ/PR جداگانه بماند و مستقیم روی `main` پوش نشود.
- تست واقعی بات تلگرام پس از پایان `AC6d` روی گوشی واقعی (همراه با تنظیم `TELEGRAM_BOT_USERNAME` روی سرور) در `CHECKPOINT-P` انجام می‌شود.
