# گزارش فاز REL13 — امضای release با `android/key.properties`

- **فاز:** REL13 (`docs/RELEASE_ROADMAP_FOR_PROGRAMMER.md:128-131`)
- **وضعیت PR-gated:** `android/app/build.gradle` **مستقیم تغییر داده نشد**. تغییر به‌صورت patch استاندارد در `docs/patches/REL13_build_gradle.diff` آماده شد تا از طریق PR/تأیید مالک اعمال شود.
- **اسرار:** هیچ secret، `key.properties`، `.jks`، `.keystore` یا `google-services.json` ایجاد یا commit نشده است.

## ۱. فایل‌های ایجاد/تغییریافته

- **patch PR-gated (بدون دستکاری مستقیم `android/app/build.gradle`):** `docs/patches/REL13_build_gradle.diff`
  - استفاده از `isReleaseBuild` موجود (`android/app/build.gradle:12`).
  - خواندن `android/key.properties` (با `rootProject.file("key.properties")`) برای ۴ کلید الزامی: `storeFile`، `storePassword`، `keyAlias`، `keyPassword`.
  - اگر `key.properties` نبود (یا کلیدی خالی بود / فایل `storeFile` موجود نبود):
    - بیلد `debug` مثل قبل ادامه می‌یابد.
    - بیلد `release` / `bundle` با `GradleException("keystore missing: ...")` متوقف می‌شود و **هرگز** بی‌صدا با کلید `debug` امضا نمی‌شود.
  - مسیر `storeFile` هم به‌صورت مطلق و هم نسبی به پوشه‌ی `android/` پشتیبانی می‌شود.
  - `versionCode = flutter.versionCode` و `versionName = flutter.versionName` از `pubspec.yaml` (`3.7.0+35`) بدون تغییر می‌مانند.
- **ویرایش `.gitignore`:** افزودن `key.properties`، `android/key.properties`، `*.jks` و `*.keystore`.
- **جدید:** `android/key.properties.example` با مقادیر کاملاً خالی و بدون هیچ secret.
- **ویرایش `scripts/check_identity.ps1`:**
  - گزارش وضعیت `release_signing_mode` (`debug` در وضعیت فعلی قبل از patch، یا `key.properties` همراه با وضعیت وجود محلی `android/key.properties` پس از اعمال patch — بدون خواندن یا چاپ محتوای فایل).
  - بررسی `git ls-files` (فقط نام فایل‌ها) برای `key.properties`، `*.jks` و `*.keystore`: در صورت tracked بودن هر کدام، پیام `[FAIL]` چاپ کرده و حتی بدون `-Strict` با **کد خروج `1`** متوقف می‌شود.
  - پشتیبانی از `firebase_project_id = alertrade-bdbcb` (`OK_LOCAL` هنگام حضور `google-services.json` و تطابق مقدار، و `MISSING_LOCAL` در کلون تمیز بدون فایل).
- **ویرایش `docs/APP_IDENTITY.md`:** ثبت مقدار غیرمحرمانه‌ی `firebase_project_id` برابر `alertrade-bdbcb` (بدون دست‌زدن به `api_key`).

## ۲. بررسی R8 / Firebase Keep-Rules (`docs/RELEASE_CHECKLIST.md` بخش ۴)

- در `android/app/build.gradle` فعلی `minifyEnabled` و `shrinkResources` تنظیم نشده‌اند (پیش‌فرض `false`) و فایل `android/app/proguard-rules.pro` هنوز وجود ندارد.
- این patch عمداً R8 را فعال نمی‌کند تا ریسک strip شدن کلاس‌های Firebase/ویجت‌ها یا فایل‌های صوتی `res/raw/*` بدون تست واقعی روی گوشی ایجاد نشود.
- در صورت فعال‌سازی R8 در آینده: افزودن `proguard-rules.pro` برای `com.example.bitcoin_checker.**`، `com.example.alarmer_native.**`، `com.google.firebase.**` / `com.google.android.gms.**` و `res/raw/keep.xml` الزامی است (طبق `docs/RELEASE_CHECKLIST.md:96-103`).

## ۳. دستورات اعمال patch و بیلد برای مالک (پس از تأیید PR)

۱. بررسی و اعمال patch روی شاخه‌ی PR (نه مستقیم روی `main`):

```powershell
git apply --check docs/patches/REL13_build_gradle.diff
git apply docs/patches/REL13_build_gradle.diff
```

> پس از merge شدن این PR در `main`، ردیف `release_signing` در `docs/APP_IDENTITY.md` باید از `signingConfigs.debug` به `key.properties` به‌روز شود تا `scripts/check_identity.ps1` با `0 diff` سبز بماند.

۲. ساخت upload keystore (فقط یک‌بار توسط مالک، خارج از git یا با نام `.jks` در مسیر امن):

```powershell
keytool -genkey -v -keystore android/app/upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

۳. استخراج SHA-1 / SHA-256 و ثبت آن در Firebase Console → Project Settings → Android App (`alertrade-bdbcb` / `com.faridamp.pricealarm`):

```powershell
keytool -list -v -keystore android/app/upload-keystore.jks -alias upload
```

۴. کپی `android/key.properties.example` به `android/key.properties` و پرکردن مقادیر واقعی (فایل در `.gitignore` است و نباید commit شود).

۵. تست‌ها قبل از انتشار:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\check_identity.ps1
powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull
flutter build apk --debug
```

۶. ساخت بسته‌ی انتشار (مقدار `API_KEY` نمونه است؛ مقدار واقعی را جایگزین کنید):

```powershell
flutter build appbundle --release --dart-define=API_KEY=000000
```

## ۴. راستی‌آزمایی

- در این محیط Linux: `patch`/`python3` برای بررسی اعمال‌پذیری دقیق `docs/patches/REL13_build_gradle.diff` روی کپی موقت `android/app/build.gradle`، صحت نحو و توازن پرانتز/آکولاد در `scripts/check_identity.ps1`، و قوانین `.gitignore` اجرا شد. (فایل اصلی `android/app/build.gradle` دست‌نخورده باقی ماند.)
- `pwsh`، `flutter` و `gradle` در این محیط نصب نیستند؛ بنابراین اجرای `scripts/check_identity.ps1`، `check.ps1 -SkipPull`، `flutter build apk --debug` و تست خطای «keystore missing» در بیلد release باید روی سیستم ویندوز انجام شود.
