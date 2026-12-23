# هویت اپلیکیشن (App Identity — Single Source of Truth)

> **فاز:** REL12  
> **وضعیت:** سند فقط‌خواندنی (هیچ فایل PR-gated تغییر نکرده است).  
> **قانون امنیتی:** فایل `android/app/google-services.json` و هیچ کلید/secret نباید در git commit یا در این سند نوشته شود. فقط `project_id` و `package_name` مجاز به ثبت هستند.

---

## جدول اصلی هویت اپ

ستون «مقدار فعلی» دقیقاً مطابق وضعیت فعلی مخزن است و توسط `scripts/check_identity.ps1` به‌صورت خودکار بررسی می‌شود.  
ستون «مقدار نهایی (تعیین‌نشده)» تا زمان تصمیم نهایی مالک به‌صورت `تعیین‌نشده` باقی می‌ماند.

| کلید | مورد | منبع فعلی در مخزن | مقدار فعلی | مقدار نهایی (تعیین‌نشده) |
|---|---|---|---|---|
| `application_id` | شناسه اپلیکیشن اندروید (`applicationId`) | `android/app/build.gradle:46` | `com.faridamp.pricealarm` | تعیین‌نشده |
| `namespace` | `namespace` ماژول اندروید | `android/app/build.gradle:31` | `com.example.bitcoin_checker` | تعیین‌نشده |
| `manifest_package` | `package` در `AndroidManifest.xml` | `android/app/src/main/AndroidManifest.xml:2` | `com.example.bitcoin_checker` | تعیین‌نشده |
| `android_label` | نام نمایشی اپ در `AndroidManifest.xml` | `android/app/src/main/AndroidManifest.xml:21` | `BitcoinChecker` | تعیین‌نشده |
| `strings_app_name` | `app_name` در منابع اندروید | `android/app/src/main/res/values/strings.xml:3` | `BitcoinChecker` | تعیین‌نشده |
| `pubspec_name` | نام پکیج Dart/Flutter | `pubspec.yaml:1` | `bitcoin_checker` | تعیین‌نشده |
| `version` | نسخه کامل (`versionName+versionCode`) | `pubspec.yaml:4` | `3.7.0+35` | تعیین‌نشده |
| `version_name` | نام نسخه (`versionName`) | `pubspec.yaml:4` | `3.7.0` | تعیین‌نشده |
| `version_code` | کد نسخه (`versionCode`) | `pubspec.yaml:4` | `35` | تعیین‌نشده |
| `app_config_package_id` | مقدار پیش‌فرض `APP_PACKAGE_ID` در کد Dart | `lib/core/config.dart:53` | `com.faridamp.pricealarm` | تعیین‌نشده |
| `app_config_version` | مقدار ثابت `appVersionBuild` در کد Dart | `lib/core/config.dart:46` | `3.7.0+35` | تعیین‌نشده |
| `firebase_project_id` | شناسه پروژه Firebase (`project_info.project_id`) | `android/app/google-services.json` (خارج از git) | `alertrade-bdbcb` | تعیین‌نشده |
| `firebase_package_name` | نام پکیج ثبت‌شده در Firebase (`android_client_info.package_name`) | `android/app/google-services.json` (خارج از git) | `MISSING_LOCAL` | تعیین‌نشده |
| `support_email` | ایمیل پشتیبانی | `lib/core/config.dart:34`، `docs/privacy_policy.html:2`، `docs/terms.html:2`، `docs/delete_account.html:127` | `mehran.aminpoor@gmail.com` | تعیین‌نشده |
| `privacy_policy_url` | آدرس صفحه حریم خصوصی (`PRIVACY_POLICY_URL`) | `lib/core/config.dart:20-23` (فایل محلی: `docs/privacy_policy.html`) | `UNSET` | تعیین‌نشده |
| `terms_url` | آدرس صفحه شرایط استفاده (`TERMS_URL`) | `lib/core/config.dart:24-27` (فایل محلی: `docs/terms.html`) | `UNSET` | تعیین‌نشده |
| `delete_account_url` | آدرس صفحه راهنمای حذف حساب (`DELETE_ACCOUNT_URL`) | `lib/core/config.dart:28-31` (فایل محلی: `docs/delete_account.html`) | `UNSET` | تعیین‌نشده |
| `telegram_bot` | نام کاربری بات تلگرام | `lib/features/settings/pages/subpages/telegram_settings_page.dart:18`، `lib/features/settings/pages/settings_page.dart:1318`، `docs/STORE_DATA_SAFETY.md:16` | `@Profi_car_bot` | تعیین‌نشده |
| `release_signing` | وضعیت امضای بیلد release | `android/app/build.gradle:56` | `signingConfigs.debug` | تعیین‌نشده (REL13) |

---

## نکات و اختلاف‌های فعلی مشاهده‌شده (فقط گزارش)

1. **اختلاف پکیج قدیمی با `applicationId`:**
   - `applicationId` روی `com.faridamp.pricealarm` تنظیم شده (`android/app/build.gradle:46` و `lib/core/config.dart:53`).
   - اما `namespace` (`android/app/build.gradle:31`) و `package` در `AndroidManifest.xml` (خط ۲) همچنان `com.example.bitcoin_checker` هستند.
2. **نام برندهای قدیمی/متفاوت در مخزن:**
   - `BitcoinChecker` در `AndroidManifest.xml:21` و `res/values/strings.xml:3`.
   - `AlertG` در ویجت‌ها (`strings.xml:6-17`)، فایل‌های ترجمه (`lib/core/localization/locales/*.dart`) و صفحات حقوقی (`docs/privacy_policy.html`، `docs/terms.html`).
   - `24Alarm` به‌عنوان نام موقت قدیمی در `docs/ACCOUNTS_FULL_FOR_PROGRAMMER.md:15`.
3. **Firebase (`android/app/google-services.json`):**
   - این فایل در `.gitignore` است و در مخزن قرار ندارد؛ مقدار `MISSING_LOCAL` در جدول نشان می‌دهد این فایل نباید commit شود.
   - هنگام اجرای `scripts/check_identity.ps1` روی سیستم محلی (جایی که فایل وجود دارد)، اسکریپت **فقط** `project_info.project_id` و `client[].client_info.android_client_info.package_name` را می‌خواند و هرگز `api_key` یا محتوای خام فایل را چاپ نمی‌کند.
4. **بات‌های تلگرام چندگانه در کد:**
   - بات اصلی ثبت‌شده در صفحات تنظیمات و مستندات `@Profi_car_bot` است؛ در برخی فایل‌های قدیمی/کارت‌های رویداد ارجاع به `@aegkalair_bot` نیز دیده می‌شود (`history_log_presenter.dart:1034`, `social_alert_card.dart:606`, `social_event_card.dart:444`).
5. **آدرس صفحات حقوقی:**
   - فایل‌های HTML در مخزن (`docs/privacy_policy.html`، `docs/terms.html`، `docs/delete_account.html`) موجودند، اما مقادیر پیش‌فرض `PRIVACY_POLICY_URL`، `TERMS_URL` و `DELETE_ACCOUNT_URL` در `lib/core/config.dart:20-31` خالی (`UNSET`) هستند.
   - دامنه‌ی سرور فعلی در کد: `https://aisocialfeed.com` (`lib/core/services/server_alert_service.dart:80`).
6. **امضای release:**
   - `android/app/build.gradle:56` هنوز از `signingConfigs.debug` استفاده می‌کند (تغییر آن مربوط به فاز PR-gated **REL13** است).

---

## نحوه اجرای بررسی خودکار (فقط‌خواندنی)

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\check_identity.ps1
```

برای سخت‌گیری کامل (خروج با کد `1` هنگام وجود اختلاف):

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\check_identity.ps1 -Strict
```
