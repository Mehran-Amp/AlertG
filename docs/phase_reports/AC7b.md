# گزارش فاز AC7b — صفحه‌ی حذف حساب و اتصال آدرس‌های بخش درباره

- **وضعیت:** `DONE` (تأییدشده `All Green` روی ویندوز PC مالک: `test/about_and_delete_data_test.dart`, `test/about_links_test.dart`, `test/localization_parity_test.dart` و `check.ps1 -SkipPull`)
- **فایل‌های ایجاد و به‌روزرسانی‌شده (بدون تغییر فایل PR-gated):**
  - `docs/delete_account.html` (جدید — تک‌فایل HTML دوزبانه فارسی + انگلیسی بدون اسکریپت خارجی)
  - `lib/core/config.dart` (افزودن `deleteAccountUrl` و تنظیم پیش‌فرض `supportEmail` روی `mehran.aminpoor@gmail.com`)
  - `lib/features/settings/pages/settings_page.dart` (افزودن `deleteAccountUrlOverride` و ردیف `settings_about_delete_account` در بخش «درباره»)
  - `lib/core/localization/locales/{ar,ckb,de,en,es,fa,fr,ru,tr,zh}.dart` (افزودن کلید `about_delete_account_title`)
  - `test/about_and_delete_data_test.dart` (تطبیق با پیش‌فرض `supportEmail` در AC7b)
  - `test/about_links_test.dart` (جدید)
  - `docs/phase_reports/AC7b.md` (جدید)
  - `docs/phase_reports/INDEX.md` و `docs/phase_reports/QUESTIONS.md`

---

## ۱. جزئیات پیاده‌سازی

1. **ثابت‌های پیکربندی (`lib/core/config.dart`):**
   - `privacyPolicyUrl` (`PRIVACY_POLICY_URL`)، `termsUrl` (`TERMS_URL`) و `deleteAccountUrl` (`DELETE_ACCOUNT_URL`) تا دریافت دامنه‌ی نهایی از مالک (`aegkala.com`) به‌صورت پیش‌فرض `''` می‌مانند تا ردیف‌های متناظر در «تنظیمات ← درباره» پنهان باشند.
   - `supportEmail` (`SUPPORT_EMAIL`) به‌صورت پیش‌فرض روی `mehran.aminpoor@gmail.com` تنظیم شد و با لمس ردیف در بخش «درباره»، لینک `mailto:mehran.aminpoor@gmail.com` باز می‌شود.
2. **صفحه‌ی حذف حساب (`docs/delete_account.html`):**
   - راهنمای گام‌به‌گام حذف فوری داخل اپ (مسیر حساب کاربری با `DELETE /api/account` و مسیر مهمان با `POST /api/device/erase`) و گزینه‌ی ایمیلی (`mehran.aminpoor@gmail.com`) با فهرست دقیق داده‌های حذف‌شده، آماده بارگذاری روی وب‌سایت برای فرم Google Play Data Safety.
3. **اتصال ردیف‌های بخش «درباره» (`SettingsPage`):**
   - اگر هر یک از آدرس‌های `--dart-define=PRIVACY_POLICY_URL=...`، `TERMS_URL=...` یا `DELETE_ACCOUNT_URL=...` تنظیم شوند، ردیف مربوطه با بازکردن در مرورگر پیش‌فرض (`AppLifecycleHelper.openExternalUrl`) نمایش داده می‌شود.

---

## ۲. راهنمای ساخت نهایی برای انتشار با آدرس‌های `aegkala.com`

پس از آپلود سه فایل `docs/privacy_policy.html`، `docs/terms.html` و `docs/delete_account.html` روی دامنه، در زمان `flutter build appbundle --release` پارامترهای زیر را اضافه کنید:
```text
--dart-define=PRIVACY_POLICY_URL=https://aegkala.com/alertg/privacy.html
--dart-define=TERMS_URL=https://aegkala.com/alertg/terms.html
--dart-define=DELETE_ACCOUNT_URL=https://aegkala.com/alertg/delete-account.html
```
