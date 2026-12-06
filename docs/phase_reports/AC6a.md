# Phase AC6a — برگه‌ی ورود هنگام اولین آلارم (`SignInSheet`)

- **وضعیت:** PENDING_PC_VERIFY (کد و تست‌ها نوشته شد؛ منتظر اجرای `check.ps1 -SkipPull` روی PC مالک؛ هیچ فایل PR-gated تغییر نکرد)
- **کامیت(ها) / شاخه:** در حال آماده‌سازی برای کامیت روی سیستم مالک
- **فایل‌های تغییریافته / اضافه‌شده:**
  - `lib/features/auth/widgets/sign_in_sheet.dart` (جدید — `SignInSheet` با ثابت‌های متمرکز `kReminderCooldown = 7 days`، `kSecondPromptAlertCountThreshold = 3`، `kMaxAutomaticPrompts = 2`، دکمه‌های Google، Telegram همراه با حالت «در انتظار تأیید / بررسی دوباره / لغو» و «فعلاً نه»)
  - `lib/features/watchlist/pages/create_alert_flow.dart` (افزودن یک نقطه‌ی فراخوانی پس از ذخیره‌ی آلارم جدید یا بازگشت موفق از جریان بورس، بدون مسدودکردن ساخت آلارم)
  - `lib/features/settings/models/app_settings.dart` و `lib/features/settings/services/settings_service.dart` (ذخیره‌ی ماندگار `signInPromptDismissedAtUtc`، `signInPromptDismissCount` و `signInPromptDismissedAtAlertCount` در `settings.json`)
  - همه‌ی ۱۰ فایل زبان در `lib/core/localization/locales/*.dart` (۱۶ کلید جدید با برابری کامل ۱۰ زبانه)
  - `test/sign_in_sheet_test.dart` (جدید — تست قوانین یادآوری ۷ روز/آلارم سوم و ماندگاری روی دیسک، مخفی‌ماندن Google در نبود Client ID، جریان «بررسی دوباره» تلگرام، و تست ویجتی با `CreateAlertFlow` برای مهمان و کاربر واردشده)
  - `docs/phase_reports/AC6a.md` (جدید)

## رفتار پیاده‌سازی‌شده
- **پیشنهاد اختیاری در اولین ساخت آلارم:** پس از ذخیره‌ی آلارم جدید (در حالت مهمان و اگر قبلاً رد نشده باشد)، برگه‌ی `SignInSheet` با پیام «برای حفظ آلارم‌ها و استفاده روی چند گوشی وارد شوید» نمایش داده می‌شود. ساخت آلارم هیچ‌وقت متوقف یا مشروط به ورود نیست و در ویرایش آلارم قبلی نیز نمایش داده نمی‌شود.
- **قانون «فعلاً نه» و یادآوری محدود:** زدن «فعلاً نه» (یا بستن برگه بدون ورود) وضعیت رد را در `settings.json` ثبت می‌کند. در آلارم دوم مزاحم نمی‌شود و حداکثر **یک بار دیگر** بعد از ۷ روز یا هنگام ساخت آلارم سوم نمایش مجاز است؛ پس از رد دوم دیگر خودکار باز نمی‌شود. کاربر واردشده هرگز این برگه را نمی‌بیند.
- **مخفی‌بودن دکمه‌ی Google:** تا زمانی که `GOOGLE_SERVER_CLIENT_ID` ست نشده باشد، دکمه‌ی Google به‌صورت تمیز پنهان می‌ماند و فقط Telegram و «فعلاً نه» نمایش داده می‌شوند.

## تست‌های اجراشده (خروجی واقعی)
- هنوز روی PC مالک اجرا نشده است (محیط کانتینر بدون Flutter/Dart SDK است). پس از اجرای `check.ps1 -SkipPull` توسط مالک تکمیل می‌شود.

## تصمیم‌های فنی
- قرارگیری ثابت‌های سیاست نمایش (`kReminderCooldown`، `kSecondPromptAlertCountThreshold`، `kMaxAutomaticPrompts`) و تابع تصمیم‌گیر `shouldPromptOnAlertCreation` داخل `SignInSheet` همه‌چیز را متمرکز و بدون پراکندگی نگه می‌دارد و تست واحد را ساده می‌کند.
- ذخیره‌ی رد از مسیر `SettingsService.updateSettings` انجام شد تا هم روی دیسک واقعی (`settings.json`) و هم با فیک‌های تست‌های موجود سازگار باشد.

## ریسک‌ها / موارد نیازمند اقدام مالک
- ندارد (فایل PR-gated تغییر نکرده؛ پس از سبزشدن `check.ps1` سراغ `AC6b` می‌رویم).
