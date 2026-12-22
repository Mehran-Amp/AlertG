# گزارش فاز REL12 — سند هویت اپ + اسکریپت بررسی (فقط‌خواندنی)

- **فاز:** REL12 (`docs/RELEASE_ROADMAP_FOR_PROGRAMMER.md:123-126`)
- **نوع تغییر:** مستندات و اسکریپت بررسی فقط‌خواندنی. **هیچ فایل PR-gated تغییر نکرده است.**
- **اسرار / `google-services.json`:** هیچ secret یا `google-services.json` خوانده/چاپ/کامیت نشده است.

## ۱. فایل‌های ایجاد/تغییریافته

- **جدید:** `docs/APP_IDENTITY.md`
  - جدول واحد هویت اپ شامل: `applicationId`، `namespace`، `manifest package`، نام اپ (`android:label` و `strings.xml`)، `pubspec name`، نسخه (`3.7.0+35` / `versionName` / `versionCode`)، `AppConfig`، پروژه و پکیج Firebase، ایمیل پشتیبانی، آدرس صفحات حقوقی (`privacy_policy`، `terms`، `delete_account`)، بات تلگرام، و وضعیت امضای `release`.
  - دارای دو ستون مجزا: **«مقدار فعلی»** و **«مقدار نهایی (تعیین‌نشده)»**.
- **جدید:** `scripts/check_identity.ps1`
  - کاملاً فقط‌خواندنی و سازگار با Windows PowerShell 5.1 و PowerShell 7.
  - مقادیر واقعی را از `android/app/build.gradle`، `android/app/src/main/AndroidManifest.xml`، `android/app/src/main/res/values/strings.xml`، `pubspec.yaml`، `lib/core/config.dart` و (در صورت وجود روی سیستم محلی) `android/app/google-services.json` می‌خواند و با `docs/APP_IDENTITY.md` مقایسه می‌کند.
  - برای `google-services.json` **فقط** `project_info.project_id` و `client[].client_info.android_client_info.package_name` را استخراج می‌کند؛ هرگز `api_key`، توکن، یا محتوای خام JSON را چاپ نمی‌کند.
  - حالت پیش‌فرض با کد خروج `0` گزارش می‌دهد (تا نبود `google-services.json` یا مقادیر نهایی تعیین‌نشده باعث RED شدن بررسی نشود)؛ با سوئیچ `-Strict` در صورت اختلاف یا نبود فیلد واقعی با کد `1` خارج می‌شود.
- **ویرایش حداقلی (۱ خط):** `check.ps1` (خط ۱۹۳)
  - فقط یک خط برای نمایش خلاصه‌ی تک‌خطی `scripts/check_identity.ps1 -Quiet` در مرحله‌ی `3) identity` اضافه شد. منطق قبلی `[OK]   identity : applicationId = ...` و وضعیت `GREEN` دست‌نخورده ماند.
- **فایل‌های PR-gated لمس‌نشده:** `server.py`، `pubspec.yaml`، `android/app/src/main/AndroidManifest.xml`، `android/app/build.gradle`، `app/engine/checker.py`، `app/storage.py`، `app/routes/alerts.py`، `app/models.py`، `app/security.py`، `app/notifier/telegram.py`، `requirements.txt`، `docs/phase_reports/INDEX.md`.

## ۲. یادداشت اختلاف نام با roadmap

در `docs/RELEASE_ROADMAP_FOR_PROGRAMMER.md:124` نام‌های `docs/RELEASE_IDENTITY.md` و `scripts/check_identity_text.py` ذکر شده‌اند، اما طبق درخواست صریح کاربر در این فاز از `docs/APP_IDENTITY.md` و `scripts/check_identity.ps1` استفاده شد (هم‌راستا با `check.ps1` روی ویندوز).

## ۳. یافته‌های فعلی مخزن (بدون تغییر کد)

- `applicationId` = `com.faridamp.pricealarm` (`android/app/build.gradle:46` و `lib/core/config.dart:53`)، اما `namespace` (`build.gradle:31`) و `package` در `AndroidManifest.xml:2` هنوز `com.example.bitcoin_checker` هستند.
- نام اپ در `AndroidManifest.xml:21` و `res/values/strings.xml:3` برابر `BitcoinChecker` است؛ در ویجت‌ها، ترجمه‌ها و صفحات حقوقی `AlertG` و در `docs/ACCOUNTS_FULL_FOR_PROGRAMMER.md:15` نام موقت `24Alarm` دیده می‌شود.
- `pubspec.yaml:4` و `lib/core/config.dart:46` هم‌خوان با `3.7.0+35` هستند (`versionName=3.7.0`, `versionCode=35`).
- ایمیل پشتیبانی فعلی در کد و صفحات حقوقی `mehran.aminpoor@gmail.com` است؛ آدرس‌های عمومی `PRIVACY_POLICY_URL`، `TERMS_URL` و `DELETE_ACCOUNT_URL` در `lib/core/config.dart:20-31` فعلاً خالی (`UNSET`) هستند.
- بات تلگرام اصلی `@Profi_car_bot` است (ارجاع‌هایی به `@aegkalair_bot` نیز در کارت‌های قدیمی/رویداد دیده می‌شود).
- `android/app/build.gradle:56` هنوز از `signingConfigs.debug` برای `release` استفاده می‌کند (مربوط به **REL13**).
- `android/app/google-services.json` در مخزن/کانتینر موجود نیست (در `.gitignore` است).

## ۴. راستی‌آزمایی

- در این محیط Linux: `python3` موجود است اما `pwsh` و `flutter` نصب نیستند. الگوهای regex و پارس جدول `docs/APP_IDENTITY.md` و منطق استخراج امن `google-services.json` (با داده مصنوعی بدون ذخیره روی دیسک) با `python3` تست شد.
- اجرای واقعی `scripts/check_identity.ps1` و `check.ps1 -SkipPull` باید روی کامپیوتر ویندوز انجام شود:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\check_identity.ps1
powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull
```
