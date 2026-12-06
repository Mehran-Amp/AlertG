# Phase AC6a — برگه‌ی ورود هنگام اولین آلارم (`SignInSheet`)

- **وضعیت:** DONE (تأییدشده و سبز روی PC مالک؛ هیچ فایل PR-gated تغییر نکرد)
- **کامیت(ها) / شاخه:** `b5d2dc7` (پس از اصلاح تست‌های ادغامی و رفع سرریز افقی عنوان‌های حد بالا/پایین در `create_alert_flow.dart`)
- **فایل‌های تغییریافته / اضافه‌شده:**
  - `lib/features/auth/widgets/sign_in_sheet.dart` (جدید — `SignInSheet` با ثابت‌های متمرکز `kReminderCooldown = 7 days`، `kSecondPromptAlertCountThreshold = 3`، `kMaxAutomaticPrompts = 2`، دکمه‌های Google، Telegram همراه با حالت «در انتظار تأیید / بررسی دوباره / لغو» و «فعلاً نه»)
  - `lib/features/watchlist/pages/create_alert_flow.dart` (افزودن یک نقطه‌ی فراخوانی پس از ذخیره‌ی آلارم جدید یا بازگشت موفق از جریان بورس، بدون مسدودکردن ساخت آلارم + قرار دادن `Expanded` روی ردیف عنوان «حد بالا/حد پایین» برای جلوگیری از سرریز در عرض‌های کم)
  - `lib/features/settings/models/app_settings.dart` و `lib/features/settings/services/settings_service.dart` (ذخیره‌ی ماندگار `signInPromptDismissedAtUtc`، `signInPromptDismissCount` و `signInPromptDismissedAtAlertCount` در `settings.json`)
  - همه‌ی ۱۰ فایل زبان در `lib/core/localization/locales/*.dart` (۱۶ کلید جدید با برابری کامل ۱۰ زبانه)
  - `test/sign_in_sheet_test.dart` (جدید — تست قوانین یادآوری ۷ روز/آلارم سوم و ماندگاری روی دیسک، مخفی‌ماندن Google در نبود Client ID، جریان «بررسی دوباره» تلگرام، و تست ویجتی با `CreateAlertFlow` برای مهمان و کاربر واردشده)
  - `docs/phase_reports/AC6a.md`

## رفتار پیاده‌سازی‌شده
- **پیشنهاد اختیاری در اولین ساخت آلارم:** پس از ذخیره‌ی آلارم جدید (در حالت مهمان و اگر قبلاً رد نشده باشد)، برگه‌ی `SignInSheet` با پیام «برای حفظ آلارم‌ها و استفاده روی چند گوشی وارد شوید» نمایش داده می‌شود. ساخت آلارم هیچ‌وقت متوقف یا مشروط به ورود نیست و در ویرایش آلارم قبلی نیز نمایش داده نمی‌شود.
- **قانون «فعلاً نه» و یادآوری محدود:** زدن «فعلاً نه» (یا بستن برگه بدون ورود) وضعیت رد را در `settings.json` ثبت می‌کند. در آلارم دوم مزاحم نمی‌شود و حداکثر **یک بار دیگر** بعد از ۷ روز یا هنگام ساخت آلارم سوم نمایش مجاز است؛ پس از رد دوم دیگر خودکار باز نمی‌شود. کاربر واردشده هرگز این برگه را نمی‌بیند.
- **مخفی‌بودن دکمه‌ی Google:** تا زمانی که `GOOGLE_SERVER_CLIENT_ID` ست نشده باشد، دکمه‌ی Google به‌صورت تمیز پنهان می‌ماند و فقط Telegram و «فعلاً نه» نمایش داده می‌شوند.

## تست‌های اجراشده (خروجی واقعی روی PC مالک — `b5d2dc7`)
- `flutter test --no-pub test/sign_in_sheet_test.dart`:
  - `00:04 +4: All tests passed!`
- `powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull`:
  - `commit : b5d2dc7 (pull skipped)`
  - `[OK]   analyze : No issues found`
  - `[OK]   test    : +750 passed, 0 skipped, 0 failed`
  - `time   : 0m 38s`
  - `RESULT : GREEN`

## تصمیم‌های فنی
- قرارگیری ثابت‌های سیاست نمایش (`kReminderCooldown`، `kSecondPromptAlertCountThreshold`، `kMaxAutomaticPrompts`) و تابع تصمیم‌گیر `shouldPromptOnAlertCreation` داخل `SignInSheet` همه‌چیز را متمرکز و بدون پراکندگی نگه می‌دارد و تست واحد را ساده می‌کند.
- `_resolveAuthService` هر دو نوع `Provider<AuthService>` و `Provider<AuthService?>` را پیش از fallback به `AuthService.instance` پشتیبانی می‌کند تا هم در برنامه و هم در تست‌ها تزریق تمیز انجام شود.
- ذخیره‌ی رد از مسیر `SettingsService.updateSettings` انجام شد تا هم روی دیسک واقعی (`settings.json`) و هم با فیک‌های تست‌های موجود سازگار باشد.

## ریسک‌ها / موارد نیازمند اقدام مالک
- ندارد (فایل PR-gated تغییر نکرده؛ همه‌ی تست‌ها سبز هستند).
