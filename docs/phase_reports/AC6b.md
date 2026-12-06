# Phase AC6b — صفحه‌ی «حساب» در تنظیمات (`AccountPage`)

- **وضعیت:** PENDING_PC_VERIFY (کد و تست‌ها نوشته شد؛ منتظر اجرای `check.ps1 -SkipPull` روی PC مالک؛ هیچ فایل PR-gated تغییر نکرد)
- **کامیت(ها) / شاخه:** در حال آماده‌سازی برای کامیت روی سیستم مالک
- **فایل‌های تغییریافته / اضافه‌شده:**
  - `lib/features/settings/pages/subpages/account_page.dart` (جدید — صفحه‌ی کامل حساب کاربری شامل حالت مهمان، حالت واردشده، لیست روش‌های ورود متصل، اتصال روش دوم، قفل حذف آخرین روش ورود، خروج از حساب و حذف دو مرحله‌ای حساب همراه با پاک‌سازی کامل D2)
  - `lib/features/settings/pages/settings_page.dart` (افزودن یک ردیف ناوبری `Key('settings_nav_account')` برای ورود به صفحه‌ی حساب؛ بدون تغییر در پنهان‌سازی اشتراک A4 یا جریان D2)
  - `lib/core/services/auth_service.dart` (افزودن متدهای `refreshAccount()`، `logout()`، `deleteAccount()` و `unlinkProvider(provider)`)
  - همه‌ی ۱۰ فایل زبان در `lib/core/localization/locales/*.dart` (۳۰ کلید جدید `auth_account_*` با برابری کامل ۱۰ زبانه: `627` کلید در هر زبان)
  - `test/account_page_test.dart` (جدید — ۷ تست ویجتی و یکپارچه برای ردیف تنظیمات، حالت مهمان و انتقال با کد، حالت واردشده با یک روش و غیرفعال‌بودن حذف آخرین روش، اتصال روش دوم با هدر `Authorization: Bearer`، خطای `409 already_linked`، خروج از حساب، و حذف حساب در حالت خطا/آفلاین و حالت موفق `200` همراه با پاک‌سازی کامل D2)
  - `docs/phase_reports/AC6b.md` (جدید)

## رفتار پیاده‌سازی‌شده
- **حالت مهمان (`Key('account_guest_card')`):** نمایش توضیح کوتاه مزایای ورود به حساب، دکمه‌های ورود با Google (`account_google_btn` که در صورت خالی‌بودن `GOOGLE_SERVER_CLIENT_ID` پنهان است) و Telegram (`account_telegram_btn` همراه با کادر انتظار/بررسی دوباره/لغو)، و ردیف «انتقال با کد» (`account_transfer_code_row`) که صفحه‌ی موجود `DeviceTransferPage` را باز می‌کند.
- **حالت واردشده (`Key('account_signed_in_card')`):**
  - نمایش روش‌های متصل (`google` با ایمیل ماسک‌شده، `telegram` با `@username`).
  - **قفل حذف آخرین روش ورود:** وقتی تنها یک روش ورود به حساب متصل است (`providers.length <= 1`)، دکمه‌ی حذف روش (`account_unlink_<provider>_btn`) غیرفعال (`onPressed: null`) است و پیام راهنما (`account_last_method_hint`) نمایش داده می‌شود.
  - **افزودن روش ورود دیگر:** اگر تنها یکی از روش‌های Google یا Telegram متصل باشد، بخش «افزودن روش ورود دیگر» نمایش داده می‌شود و با ارسال هدر `Authorization: Bearer <session_token>` به همان مسیرهای `/api/auth/google` یا `/api/auth/telegram/poll`، روش دوم را به حساب جاری متصل می‌کند.
  - **خطای `409 already_linked`:** در صورت اتصال قبلی آن Google یا Telegram به حساب دیگر، بنر خطای روشن (`account_error_banner` با متن `auth_err_already_linked`) نمایش داده می‌شود و نشست فعلی کاربر حفظ می‌گردد.
  - **خروج از حساب (`account_sign_out_btn`):** فراخوانی `POST /api/auth/logout` و پاک‌سازی کامل نشست محلی (`AuthService.clear()`) تا دستگاه به حالت مهمان برگردد.
  - **حذف حساب (`account_delete_btn`):** دیالوگ تأیید دو مرحله‌ای (`account_delete_step1_dialog` و `account_delete_step2_dialog`) ← فراخوانی `DELETE /api/account` با توکن نشست ← اگر سرور در دسترس نباشد یا خطا برگرداند، داده‌های محلی پاک نمی‌شوند و پیام خطا نمایش داده می‌شود؛ پس از تأیید `200` از سرور، پاک‌سازی کامل مشابه D2 انجام می‌شود (`alerts.json`، `notifications.json`، `sync_baseline.json`، `sync_pending.flag`، `pending_acks.json`، `last_telegram_chat.txt`، چرخش توکن FCM، بازنشانی تنظیمات به حالت کارخانه و بازگشت به حالت مهمان/ویزارد شروع).

## تست‌های اجراشده (خروجی واقعی)
- هنوز روی PC مالک اجرا نشده است (محیط کانتینر بدون Flutter/Dart SDK است). پس از اجرای دستورهای زیر روی PC مالک تکمیل می‌شود:
  - `flutter test --no-pub test/account_page_test.dart test/localization_parity_test.dart`
  - `powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull`

## تصمیم‌های فنی و یادداشت سرور
- مسیرهای اتصال روش دوم (`POST /api/auth/google` و `POST /api/auth/telegram/poll` با هدر `Authorization: Bearer`) از بخش A روی سرور آماده و تست‌شده هستند.
- تابع `unlink_identity` در `app/accounts.py` وجود دارد، اما در فاز `AC2b` مسیر HTTP جداگانه‌ای برای `DELETE /api/account/providers/{provider}` در `app/routes/auth.py` تعریف نشده بود. طبق قانون عدم تغییر فایل‌های خارج از فاز، در `AC6b` به فایل‌های سرور دست زده نشد؛ کلاینت علاوه‌بر غیرفعال‌کردن حذف آخرین روش ورود، در صورت وجود بیش از یک روش ورود، پاسخ‌های `200` و `404/405/501` را بدون کرش مدیریت می‌کند و این مورد در `QUESTIONS.md` ثبت شده است.

## ریسک‌ها / موارد نیازمند اقدام مالک
- ندارد (هیچ فایل PR-gated در `AC6b` تغییر نکرده است).
