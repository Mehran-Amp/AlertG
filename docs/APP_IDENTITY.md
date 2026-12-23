# هویت اپلیکیشن (App Identity — Single Source of Truth)

> **فاز:** REL12 / REL13 / REL15a (به‌روزشده طبق `docs/REBRAND_ANI_PRICEALERT.md`)  
> **وضعیت:** سند مرجع هویت اپ (تغییرات PR-gated در `docs/patches/` نگهداری می‌شوند).  
> **قانون امنیتی:** فایل `android/app/google-services.json` و هیچ کلید/secret نباید در git commit یا در این سند نوشته شود. فقط `project_id` و `package_name` مجاز به ثبت هستند.

---

## جدول اصلی هویت اپ

ستون «مقدار فعلی» دقیقاً مطابق وضعیت فعلی فایل‌های مخزن است و توسط `scripts/check_identity.ps1` بررسی می‌شود (موارد PR-gated پس از merge patchهای `docs/patches/REL15a_*.diff` به مقدار نهایی می‌رسند).  
ستون «مقدار نهایی» طبق تصمیم مالک در `docs/REBRAND_ANI_PRICEALERT.md` پر شده است.

| کلید | مورد | منبع فعلی در مخزن | مقدار فعلی | مقدار نهایی |
|---|---|---|---|---|
| `application_id` | شناسه اپلیکیشن اندروید (`applicationId`) | `android/app/build.gradle:86` (PR patch: `REL15a_build_gradle.diff`) | `com.faridamp.pricealarm` | `com.faridamp.anipricealert` |
| `namespace` | `namespace` ماژول اندروید | `android/app/build.gradle:71` | `com.example.bitcoin_checker` | `com.faridamp.anipricealert` (REL15d) |
| `manifest_package` | `package` در `AndroidManifest.xml` | `android/app/src/main/AndroidManifest.xml:2` | `com.example.bitcoin_checker` | `com.faridamp.anipricealert` (REL15d) |
| `android_label` | نام نمایشی اپ در `AndroidManifest.xml` | `android/app/src/main/AndroidManifest.xml:21` (PR patch: `REL15a_android_manifest.diff`) | `BitcoinChecker` | `ANI PriceAlert` |
| `strings_app_name` | `app_name` در منابع اندروید | `android/app/src/main/res/values/strings.xml:3` | `ANI PriceAlert` | `ANI PriceAlert` |
| `pubspec_name` | نام پکیج Dart/Flutter | `pubspec.yaml:1` | `bitcoin_checker` | `anipricealert` (REL15d) |
| `version` | نسخه کامل (`versionName+versionCode`) | `pubspec.yaml:4` | `3.7.0+35` | `3.7.0+35` |
| `version_name` | نام نسخه (`versionName`) | `pubspec.yaml:4` | `3.7.0` | `3.7.0` |
| `version_code` | کد نسخه (`versionCode`) | `pubspec.yaml:4` | `35` | `35` |
| `app_config_package_id` | مقدار پیش‌فرض `APP_PACKAGE_ID` در کد Dart | `lib/core/config.dart:53` | `com.faridamp.anipricealert` | `com.faridamp.anipricealert` |
| `app_config_version` | مقدار ثابت `appVersionBuild` در کد Dart | `lib/core/config.dart:46` | `3.7.0+35` | `3.7.0+35` |
| `firebase_project_id` | شناسه پروژه Firebase (`project_info.project_id`) | `android/app/google-services.json` (خارج از git) | `alertrade-bdbcb` | `alertrade-bdbcb` |
| `firebase_package_name` | نام پکیج ثبت‌شده در Firebase (`android_client_info.package_name`) | `android/app/google-services.json` (خارج از git) | `MISSING_LOCAL` | `com.faridamp.anipricealert` |
| `support_email` | ایمیل پشتیبانی | `lib/core/config.dart:34`، `docs/privacy_policy.html:2`، `docs/terms.html:2`، `docs/delete_account.html:127` | `mehran.aminpoor@gmail.com` | تعیین‌نشده |
| `privacy_policy_url` | آدرس صفحه حریم خصوصی (`PRIVACY_POLICY_URL`) | `lib/core/config.dart:20-23` (فایل محلی: `docs/privacy_policy.html`) | `UNSET` | تعیین‌نشده |
| `terms_url` | آدرس صفحه شرایط استفاده (`TERMS_URL`) | `lib/core/config.dart:24-27` (فایل محلی: `docs/terms.html`) | `UNSET` | تعیین‌نشده |
| `delete_account_url` | آدرس صفحه راهنمای حذف حساب (`DELETE_ACCOUNT_URL`) | `lib/core/config.dart:28-31` (فایل محلی: `docs/delete_account.html`) | `UNSET` | تعیین‌نشده |
| `telegram_bot` | نام کاربری بات تلگرام | `lib/core/config.dart:57-59`، `docs/privacy_policy.html`، `docs/STORE_DATA_SAFETY.md` | `@ANIPriceAlert_bot` | `@ANIPriceAlert_bot` |
| `billing_sku_prefix` | پیشوند SKU اشتراک کافه‌بازار | `lib/features/subscription/services/billing_adapter.dart:20-23`، `app/billing_cafebazaar.py:44-47` | `anipricealert_` | `anipricealert_` |
| `release_signing` | وضعیت امضای بیلد release | `android/app/build.gradle:30-68,94-111` (REL13 merged) | `key.properties` | `key.properties` |

---

## نکات و وضعیت فازهای Rebrand

1. **فاز REL15a (تکمیل‌شده — بدون دستکاری مستقیم فایل‌های PR-gated):**
   - منابع اندروید (`strings.xml`)، کد Dart (`config.dart`، `app_update_service.dart`، `billing_adapter.dart`)، سرور غیر PR-gated (`app/billing_cafebazaar.py`)، `.env.example`، `docs/CAFEBAZAAR_BILLING_DESIGN.md`، `test/app_update_and_share_test.dart` و `tests/test_billing_cafebazaar.py` به‌روز شدند.
   - برای ۳ فایل PR-gated patch دقیق در `docs/patches/` آماده شده است:
     - `docs/patches/REL15a_build_gradle.diff` (`applicationId` → `com.faridamp.anipricealert`)
     - `docs/patches/REL15a_android_manifest.diff` (`android:label` → `ANI PriceAlert`)
     - `docs/patches/REL15a_app_config.diff` (`app/config.py` + `tests/test_app_version_endpoint.py` → `com.faridamp.anipricealert`)
   - پس از اعمال و merge این ۳ patch، مقادیر `application_id` و `android_label` در ستون «مقدار فعلی» این سند را به مقدار نهایی به‌روز کنید.
2. **REL15b (تکمیل‌شده — patch PR-gated برای `app/config.py`):** تمام ارجاع‌های بات‌های قدیمی تلگرام به ثابت واحد `AppConfig.telegramBotUsername` (`@ANIPriceAlert_bot`) منتقل شدند و `docs/patches/REL15b_app_config.diff` آماده شد.
3. **REL15c (تکمیل‌شده — بدون دستکاری مستقیم فایل‌های PR-gated):** هر ۱۰ فایل ترجمه Flutter (`lib/core/localization/locales/*.dart`)، دیکشنری ۱۰ زبانه سرور (`app/i18n.py`)، متن‌های نمایشی Dart/Kotlin/XML/Web، صفحات حقوقی (`privacy_policy.html`, `terms.html`, `delete_account.html`) و `STORE_DATA_SAFETY.md` و مستندات/تست‌های غیر PR-gated به `ANI PriceAlert` به‌روز شدند. دو patch برای فایل‌های PR-gated در `docs/patches/` آماده شده است:
   - `docs/patches/REL15c_telegram.diff` (`app/notifier/telegram.py` خطوط 574، 581، 586 → `ANI PriceAlert`)
   - `docs/patches/REL15c_server.diff` (`server.py` خطوط 329، 425، 431، 467، 576، 601، 630، 660 → `ANI PriceAlert`)
4. **REL15d (بخش غیرمخرب تکمیل‌شده + بسته‌ی اتمیک PR-gated آماده):** `AniPriceAlertApp`، رشته‌های `test_alert_title` در ۱۰ زبان، لاگرهای `anipricealert.*` غیر PR-gated، رشته‌های وب/مانیفست وب و پیشوندهای temp/test به‌روز شدند. برای جابه‌جایی اتمیک و پرخطر `namespace`/پکیج کاتلین/نام پکیج Dart (`bitcoin_checker` → `anipricealert`) و کلاس‌های `Alarmer*` → `AniPriceAlert*`، اسکریپت `scripts/apply_rel15d_internal_rename.ps1` (dry-run پیش‌فرض) و patchهای PR-gated (`REL15d_security.diff`، `REL15d_server.diff`، `REL15d_pubspec.diff`، `REL15d_build_gradle.diff`، `REL15d_android_manifest.diff`، `REL15d_check_ps1_brand_hook.diff`) آماده شده‌اند.
5. **Firebase:** مالک باید اپ اندروید جدید `com.faridamp.anipricealert` را در پروژه‌ی `alertrade-bdbcb` اضافه کند و `google-services.json` جدید را فقط به‌صورت محلی جایگزین کند (هرگز commit نشود).

---

## نحوه اجرای بررسی‌های خودکار (فقط‌خواندنی)

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\check_identity.ps1
powershell -ExecutionPolicy Bypass -File .\scripts\check_brand.ps1
```
