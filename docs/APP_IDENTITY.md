# هویت اپلیکیشن (App Identity — Single Source of Truth)

> **فاز:** REL12 / REL13 / REL15a–d (به‌روزشده پس از تکمیل REL15d طبق `docs/REBRAND_ANI_PRICEALERT.md`)  
> **وضعیت:** سند مرجع هویت اپ (مقادیر فعلی با وضعیت نهایی پس از REL15d هم‌تراز شده‌اند).  
> **قانون امنیتی:** فایل `android/app/google-services.json` و هیچ کلید/secret نباید در git commit یا در این سند نوشته شود. فقط `project_id` و `package_name` مجاز به ثبت هستند.

---

## جدول اصلی هویت اپ

ستون «مقدار فعلی» مطابق وضعیت فعلی شاخه‌ی `rel15d-atomic-internal-rename` (کامیت `8da11c6`) است و توسط `scripts/check_identity.ps1` بررسی می‌شود.  
ستون «مقدار نهایی» طبق تصمیم مالک در `docs/REBRAND_ANI_PRICEALERT.md` پر شده است.

| کلید | مورد | منبع فعلی در مخزن | مقدار فعلی | مقدار نهایی |
|---|---|---|---|---|
| `application_id` | شناسه اپلیکیشن اندروید (`applicationId`) | `android/app/build.gradle:86` | `com.faridamp.anipricealert` | `com.faridamp.anipricealert` |
| `namespace` | `namespace` ماژول اندروید | `android/app/build.gradle:71` | `com.faridamp.anipricealert` | `com.faridamp.anipricealert` |
| `manifest_package` | `package` در `AndroidManifest.xml` | `android/app/src/main/AndroidManifest.xml` (در AGP 8+ حذف شده؛ `namespace` مرجع است) | `REMOVED_AGP8` | `REMOVED_AGP8` |
| `android_label` | نام نمایشی اپ در `AndroidManifest.xml` | `android/app/src/main/AndroidManifest.xml:21` | `ANI PriceAlert` | `ANI PriceAlert` |
| `strings_app_name` | `app_name` در منابع اندروید | `android/app/src/main/res/values/strings.xml:3` | `ANI PriceAlert` | `ANI PriceAlert` |
| `pubspec_name` | نام پکیج Dart/Flutter | `pubspec.yaml:1` | `anipricealert` | `anipricealert` |
| `version` | نسخه کامل (`versionName+versionCode`) | `pubspec.yaml:4` | `3.7.0+35` | `3.7.0+35` |
| `version_name` | نام نسخه (`versionName`) | `pubspec.yaml:4` | `3.7.0` | `3.7.0` |
| `version_code` | کد نسخه (`versionCode`) | `pubspec.yaml:4` | `35` | `35` |
| `app_config_package_id` | مقدار پیش‌فرض `APP_PACKAGE_ID` در کد Dart | `lib/core/config.dart:53` | `com.faridamp.anipricealert` | `com.faridamp.anipricealert` |
| `app_config_version` | مقدار ثابت `appVersionBuild` در کد Dart | `lib/core/config.dart:46` | `3.7.0+35` | `3.7.0+35` |
| `firebase_project_id` | شناسه پروژه Firebase (`project_info.project_id`) | `android/app/google-services.json` (خارج از git) | `ani-pricealert` | `ani-pricealert` |
| `firebase_package_name` | نام پکیج ثبت‌شده در Firebase (`android_client_info.package_name`) | `android/app/google-services.json` (خارج از git) | `com.faridamp.anipricealert` | `com.faridamp.anipricealert` |
| `support_email` | ایمیل پشتیبانی | `lib/core/config.dart:34`، `docs/privacy_policy.html:2`، `docs/terms.html:2`، `docs/delete_account.html:127` | `mehran.aminpoor@gmail.com` | تعیین‌نشده |
| `privacy_policy_url` | آدرس صفحه حریم خصوصی (`PRIVACY_POLICY_URL`) | `lib/core/config.dart:20-23` (فایل محلی: `docs/privacy_policy.html`) | `UNSET` | تعیین‌نشده |
| `terms_url` | آدرس صفحه شرایط استفاده (`TERMS_URL`) | `lib/core/config.dart:24-27` (فایل محلی: `docs/terms.html`) | `UNSET` | تعیین‌نشده |
| `delete_account_url` | آدرس صفحه راهنمای حذف حساب (`DELETE_ACCOUNT_URL`) | `lib/core/config.dart:28-31` (فایل محلی: `docs/delete_account.html`) | `UNSET` | تعیین‌نشده |
| `telegram_bot` | نام کاربری بات تلگرام | `lib/core/config.dart:57-59`، `docs/privacy_policy.html`، `docs/STORE_DATA_SAFETY.md` | `@ANIPriceAlert_bot` | `@ANIPriceAlert_bot` |
| `billing_sku_prefix` | پیشوند SKU اشتراک کافه‌بازار | `lib/features/subscription/services/billing_adapter.dart:20-23`، `app/billing_cafebazaar.py:44-47` | `anipricealert_` | `anipricealert_` |
| `release_signing` | وضعیت امضای بیلد release | `android/app/build.gradle:30-68,94-111` (REL13 merged) | `key.properties` | `key.properties` |

---

## نکات و وضعیت فازهای Rebrand

1. **فاز REL15a (تکمیل‌شده):** هویت هسته، `applicationId` (`com.faridamp.anipricealert`)، `android:label` (`ANI PriceAlert`)، `strings.xml`، پیشوند SKU کافه‌بازار (`anipricealert_`) و اسکنر `scripts/check_brand.ps1`.
2. **فاز REL15b (تکمیل‌شده):** نام کاربری بات تلگرام در ثابت واحد `AppConfig.telegramBotUsername` (`@ANIPriceAlert_bot`).
3. **فاز REL15c (تکمیل‌شده):** ۱۰ فایل ترجمه Flutter، دیکشنری ۱۰ زبانه سرور (`app/i18n.py`)، متن‌های نمایشی، صفحات حقوقی و `STORE_DATA_SAFETY.md`.
4. **فاز REL15d (تکمیل‌شده و push شده روی `origin/rel15d-atomic-internal-rename` — `8da11c6`):**
   - جابه‌جایی اتمیک `namespace`، پکیج کاتلین (`com.faridamp.anipricealert`)، نام پکیج Dart (`anipricealert`)، کلاس‌های `AniPriceAlert*`، منابع `@xml/anipricealert_*` و کانال‌های `com.faridamp.anipricealert/*`.
   - ویژگی `package="..."` در `AndroidManifest.xml` طبق الزام AGP 8+ حذف شده است (`REMOVED_AGP8`).
   - پوشه و `pubspec.yaml` پلاگین `plugins/alarmer_native` عمداً ثابت نگه داشته شده، ولی `group`/`namespace`/`package` اندروید و نام کلاس آن به `com.faridamp.anipricealert_native` / `AniPriceAlertNativePlugin` منتقل شده است.
   - `scripts/check_android_consistency.ps1 -Fail` روی PC سبز است (`Warnings: 0 | Issues: 0`).
   - `scripts/check_brand.ps1` دارای ۰ مورد در کد اجرایی است (۱۴۴ خط باقی‌مانده فقط در اسناد تاریخی، `docs/patches/`، `snapshots/`، مسیر سرور `~/AlertG1/AlertG` و تست نرمال‌سازی `tests/test_iran_bourse_messages.py:181` است)؛ به همین دلیل `check_brand.ps1 -Fail` هنوز در `check.ps1` وصل نشده تا بیلد سبز را قرمز نکند.
5. **Firebase:** پروژه فعال محلی روی PC `ani-pricealert` است و `google-services.json` فقط به‌صورت محلی (gitignored) نگهداری می‌شود (هرگز commit نشود).

---

## نحوه اجرای بررسی‌های خودکار (فقط‌خواندنی)

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\check_identity.ps1
powershell -ExecutionPolicy Bypass -File .\scripts\check_android_consistency.ps1 -Fail
powershell -ExecutionPolicy Bypass -File .\scripts\check_brand.ps1
```
