# گزارش فاز REL1 — شرطی‌سازی آینه‌ی Aliyun در `android/build.gradle`

- **وضعیت فاز:** `DONE (در انتظار اجرای بیلد و ایجاد PR روی سیستم مالک)`
- **نوع تغییر:** فایل Gradle — **نیازمند برنچ جداگانه و PR** (عدم push مستقیم روی `main`)
- **برنچ پیشنهادی:** `fix/rel1-gate-aliyun-mirror`
- **کامیت در محیط کانتینر:** انجام **نشد** (محیط کانتینر بدون `.git` است: `git status` با `fatal: not a git repository` مواجه می‌شود؛ دستور کامیت و PR برای سیستم مالک در پایین آمده است).
- **فایل‌های تغییریافته:**
  1. `android/build.gradle` *(تنها فایل کد/پیکربندی تغییریافته طبق دستور)*
  2. `docs/phase_reports/REL1.md`
  3. `docs/phase_reports/INDEX.md`

---

## ۱. رفتار پیاده‌سازی‌شده در `android/build.gradle`

هر سه بلوک مخازن در `android/build.gradle` (`buildscript.repositories`، `allprojects` و `subprojects.buildscript.repositories`) اکنون از قاعده‌ی یکسان زیر پیروی می‌کنند:

1. **حالت پیش‌فرض (بدون پارامتر):**
   - فقط `google()` و `mavenCentral()` اضافه می‌شوند؛ هیچ آینه‌ای از `maven.aliyun.com` فعال نیست.
2. **فعال‌سازی اختیاری آینه‌ی Aliyun (فقط برای بیلدهای غیرانتشار مثل `debug` / `profile`):**
   - فقط در صورتی فعال می‌شود که `-PuseMirror=true` (غیرحساس به حروف بزرگ/کوچک) یا متغیر محیطی `USE_MIRROR=1` مقداردهی شده باشد.
   - در آن حالت هر ۳ مخزن Aliyun (`google`، `public`، `gradle-plugin`) پیش از `google()` و `mavenCentral()` اضافه می‌شوند.
3. **قفل سخت روی بیلد release / bundle:**
   - اگر هر یک از تسک‌های `gradle.startParameter.taskNames` شامل `release` یا `bundle` باشد (هماهنگ با گارد `android/app/build.gradle:11-12`، از جمله `assembleRelease` و `bundleRelease`)، مقدار `enableMirror` همیشه `false` می‌شود و فقط `google()` و `mavenCentral()` استفاده می‌شوند — حتی اگر `-PuseMirror=true` یا `USE_MIRROR=1` داده شده باشد.
   - اگر در بیلد `release`/`bundle` آینه درخواست شده باشد، یک هشدار `WARNING` در خروجی Gradle چاپ می‌شود تا نادیده‌گرفتن آینه شفاف باشد.

---

## ۲. تست‌ها و وضعیت اجرا در کانتینر

- **تغییر در `lib/` یا `test/`:** هیچ تغییری داده نشده است.
- **اجرای Gradle / Flutter در کانتینر:** اجرا **نشد** (`flutter`, `gradle`, `java` و `.git` در محیط کانتینر نصب نیستند).
- **بررسی دستی روی سیستم ویندوز مالک (لازم پیش از ادغام PR):**
  1. بیلد پیش‌فرض دیباگ بدون آینه:
     ```powershell
     flutter build apk --debug
     ```
  2. تست فعال‌سازی آینه در دیباگ (با `-PuseMirror=true` یا `USE_MIRROR=1`):
     ```powershell
     cd android
     .\gradlew assembleDebug -PuseMirror=true
     cd ..
     ```
  3. تست قطع‌بودن قطعی آینه در بیلد `release` حتی با وجود `USE_MIRROR=1`:
     ```powershell
     $env:USE_MIRROR = "1"
     flutter build apk --release
     Remove-Item Env:\USE_MIRROR
     ```
     *(باید در خروجی خط هشدار `WARNING: Aliyun mirror requested (-PuseMirror=true / USE_MIRROR=1), but disabled because release/bundle builds must never use mirrors.` دیده شود.)*
  4. اجرای گیت اجباری پیش از push:
     ```powershell
     flutter analyze --no-pub lib test
     flutter test --no-pub
     ```

---

## ۳. ریسک‌ها و یادداشت‌های فنی

- **فایل `android/settings.gradle` دست‌نخورده مانده است:** مطابق دستور صریح («فقط فایل `android/build.gradle` را تغییر بده»)، فایل `android/settings.gradle` تغییر داده نشد. در صورت نیاز توجه داشته باشید که در `android/settings.gradle` (خطوط ۱۳–۱۵ در `pluginManagement.repositories` و خطوط ۲۸–۳۴ در `gradle.beforeProject`) هنوز مخازن `maven.aliyun.com` به‌صورت ثابت وجود دارند؛ اگر مایلید برای آن‌ها نیز همین گیت اعمال شود، در یک فاز جداگانه اعلام کنید.
- **حسابداری `buildscript` در Gradle:** چون Gradle بلوک `buildscript { ... }` را قبل از بدنه‌ی اصلی اسکریپت ارزیابی می‌کند، بررسی شرط `mirrorRequested` و `isReleaseBuild` به‌صورت مستقل هم درون `buildscript.repositories` و هم برای `allprojects`/`subprojects` انجام شده است.

---

## ۴. دستورات پیشنهادی Git (روی سیستم مالک برای PR)

```powershell
git checkout -b fix/rel1-gate-aliyun-mirror
git add android/build.gradle docs/phase_reports/REL1.md docs/phase_reports/INDEX.md
git commit -m "build(android): gate Aliyun maven mirrors behind useMirror flag and disable for release"
git push -u origin fix/rel1-gate-aliyun-mirror
```
سپس روی GitHub برای ادغام `fix/rel1-gate-aliyun-mirror` به `main` یک PR باز کنید.
