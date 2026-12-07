# گزارش فاز REL2 — تغییر `applicationId` به `com.faridamp.pricealarm`

- **وضعیت فاز:** `DONE` *(تغییر و تست و بیلد روی سیستم ویندوز مالک اجرا و سبز شدند)*
- **کامیت ثبت‌شده روی `main` / `fix/rel2-application-id`:** `08be1f7` (`build: update android applicationId to com.faridamp.pricealarm`)
- **نوع تغییر:** فایل Gradle (`android/app/build.gradle`) — بدون تغییر `namespace` و پکیج Kotlin؛ `google-services.json` در `.gitignore` مانده و کامیت نشده است.
- **فایل‌های تغییریافته:**
  1. `android/app/build.gradle` *(فقط خط ۴۶: `applicationId = "com.faridamp.pricealarm"`؛ `namespace = "com.example.bitcoin_checker"` و پکیج‌های Kotlin دست‌نخورده ماندند)*
  2. `docs/phase_reports/REL2.md`
  3. `docs/phase_reports/INDEX.md`
- **`google-services.json`:** در `.gitignore` (خط ۲۱: `android/app/google-services.json`) قرار دارد و در مخزن وجود ندارد/کامیت نمی‌شود.

---

## ۱. تغییر اعمال‌شده در `android/app/build.gradle`

```diff
     defaultConfig {
-        applicationId = "com.example.bitcoin_checker"
+        applicationId = "com.faridamp.pricealarm"
```

- `namespace = "com.example.bitcoin_checker"` (خط ۳۱) و پکیج Kotlin در `android/app/src/main/kotlin/com/example/bitcoin_checker/*.kt` تغییر داده **نشدند**.

---

## ۲. فهرست کامل موارد وابسته به `com.example.bitcoin_checker` در پروژه (فقط گزارش، بدون تغییر)

### الف) موارد حساس به `applicationId` (وابسته به شناسه‌ی نصب/فایربیس، نیازمند توجه مالک پیش از بیلد)
1. **`android/app/google-services.json` (git-ignored، خارج از مخزن):**
   - پلاگین `com.google.gms.google-services` (`android/app/build.gradle:14-15`) کلاینت داخل `google-services.json` را با **`applicationId`** (`com.faridamp.pricealarm`) تطبیق می‌دهد. اگر در `google-services.json` فعلیِ سیستم شما فقط `com.example.bitcoin_checker` ثبت شده باشد، تسک `processDebugGoogleServices` هنگام `flutter build apk --debug` خطای `No matching client found for package name 'com.faridamp.pricealarm'` خواهد داد تا زمانی که در Firebase Console اپ اندروید با package name جدید `com.faridamp.pricealarm` ساخته و `google-services.json` جدید جایگزین شود (و کامیت نشود).
2. **نقاطی که از `${applicationId}` / `context.packageName` به‌صورت پویا پیروی می‌کنند (بدون نیاز به تغییر کد):**
   - `android/app/src/main/AndroidManifest.xml:203`: `android:authorities="${applicationId}.fileprovider"`
   - `android/app/src/main/kotlin/com/example/bitcoin_checker/MainActivity.kt:97`: `"${applicationContext.packageName}.fileprovider"`
   - `plugins/alarmer_native/android/src/main/kotlin/com/example/alarmer_native/AlarmerNativePlugin.kt:280`: `"${ctx.packageName}.fileprovider"`
   - `plugins/alarmer_native/android/src/main/kotlin/com/example/alarmer_native/AlarmerNativePlugin.kt:254-257`: `ComponentName(ctx.packageName, "com.example.bitcoin_checker.AlarmerAppWidgetProvider")` (زیرا `ctx.packageName` برابر `applicationId` جدید و نام کلاس Kotlin همچنان `com.example.bitcoin_checker.AlarmerAppWidgetProvider` است)
   - `android/app/src/main/kotlin/com/example/bitcoin_checker/AlarmerAlertPlayer.kt:50, 70` و `plugins/alarmer_native/android/src/main/kotlin/com/example/alarmer_native/AlarmerAlertPlayer.kt:50, 70`: از `context.packageName` استفاده می‌کنند.

### ب) فایل‌های Gradle و Manifest (ثابت مانده برای `namespace` / نام رشته‌ی Intent Action)
- `android/app/build.gradle:31`: `namespace = "com.example.bitcoin_checker"`
- `android/app/src/main/AndroidManifest.xml:2`: `package="com.example.bitcoin_checker"`
- `android/app/src/main/AndroidManifest.xml:85, 86, 100, 101, 115, 116, 130, 131, 145, 146, 160, 161, 178, 179`: رشته‌های اکشن ویجت (`com.example.bitcoin_checker.ACTION_REFRESH_WIDGET`, `ACTION_WIDGET_DATA_UPDATED`, `ACTION_BENTO_REFRESH`, `ACTION_CRYPTO_REFRESH`, `ACTION_STOCKS_REFRESH`, `ACTION_BOURSE_REFRESH`, `ACTION_GOLDFX_REFRESH`, `ACTION_DATE_TICKER_REFRESH`).

### پ) فایل‌های Kotlin اندروید (۱۳ فایل — پکیج، اکشن‌ها و کانال ویجت، دست‌نخورده)
- مسیر `android/app/src/main/kotlin/com/example/bitcoin_checker/`:
  - `MainActivity.kt` (خط ۱ پکیج، خط ۲۷ `WIDGET_CHANNEL = "com.example.bitcoin_checker/widget"`)
  - `AlarmerAlertPlayer.kt` (خط ۱ پکیج)
  - `AlarmerAppWidgetProvider.kt` (خط ۱ پکیج، خطوط ۱۲۱–۱۲۵ ثابت‌های `ACTION_*`)
  - `AlarmerBentoWidgetProvider.kt` (خط ۱ پکیج، خط ۹۹ `ACTION_BENTO_REFRESH`)
  - `AlarmerBourseWidgetProvider.kt` (خط ۱ پکیج، خط ۱۴ `ACTION_REFRESH`)
  - `AlarmerCalendarHelper.kt` (خط ۱ پکیج)
  - `AlarmerCryptoWidgetProvider.kt` (خط ۱ پکیج، خط ۱۴ `ACTION_REFRESH`)
  - `AlarmerDateTickerWidgetProvider.kt` (خط ۱ پکیج، خط ۱۰۳ `ACTION_DATE_TICKER_REFRESH`)
  - `AlarmerGoldFxWidgetProvider.kt` (خط ۱ پکیج، خط ۱۴ `ACTION_REFRESH` — در `grep` به دلیل هم‌خطی‌نداشتن با فیلتر بررسی شد و تایید شده خط ۱ آن `package com.example.bitcoin_checker` است)
  - `AlarmerStocksWidgetProvider.kt` (خط ۱ پکیج، خط ۱۴ `ACTION_REFRESH`)
  - `AlarmerTtsEngine.kt` (خط ۱ پکیج)
  - `AlarmerWidgetService.kt` (خط ۱ پکیج، خطوط ۳۱–۳۲ `EXTRA_WIDGET_MODE`, `EXTRA_MARKET_GROUP`)
  - `MarketWidgetSupport.kt` (خط ۱ پکیج)
- `plugins/alarmer_native/android/src/main/kotlin/com/example/alarmer_native/AlarmerNativePlugin.kt`: خطوط ۹، ۲۸ (`com.example.bitcoin_checker/app_lifecycle`)، ۲۵۳ (`ACTION_WIDGET_DATA_UPDATED`)، ۲۵۶ (`com.example.bitcoin_checker.AlarmerAppWidgetProvider`).

### ت) فایل‌های Dart و پلاگین (نام `MethodChannel`، دست‌نخورده)
- `plugins/alarmer_native/lib/alarmer_native.dart:5, 10`
- `lib/core/utils/app_lifecycle_helper.dart:5, 6, 9, 11`
- `lib/core/services/tts_service.dart:17`
- `lib/core/services/native_widget_sync_service.dart:61, 63`
- `lib/features/settings/pages/notification_health_page.dart:227`
- `lib/features/settings/pages/debug_diagnostics_page.dart:52`
- `lib/features/notifications/services/notification_service.dart:753, 773, 797`
- `lib/app/navigation/app_shell.dart:83`

### ث) فایل‌های تست Dart (Mock برای `MethodChannel`، دست‌نخورده)
- `test/settings_reliability_diagnostics_test.dart:22, 24`
- `test/history_and_share_redesign_test.dart:394`
- `test/market_widgets_sync_test.dart:154, 155`
- `test/native_widget_accuracy_test.dart:245, 246`
- `test/settings_hub_navigation_test.dart:180`
- `test/auth_login_claim_test.dart:77`
- `test/persian_price_digits_test.dart:76, 81, 279`
- `test/about_and_delete_data_test.dart:73, 74`
- `test/native_widget_theme_test.dart:47, 48`
- `test/notification_sound_mute_test.dart:42`
- `test/telegram_deep_link_test.dart:11, 12`
- `test/telegram_auth_alerts_policy_test.dart:59`
- `test/about_links_test.dart:26, 27`

*(توضیح: جست‌وجو در `ios`، `macos`، `windows`، `linux`، `web`، `pubspec.yaml` و `metadata.json` موردی نیافت.)*

---

## ۳. خروجی واقعی اجرا روی سیستم ویندوز مالک

### ۳.۱ وضعیت Git و فایل‌ها روی ویندوز
```text
PS C:\Users\0xFaridAmp\StudioProjects\AlertGG> git branch --show-current
fix/rel2-application-id

PS C:\Users\0xFaridAmp\StudioProjects\AlertGG> git show --stat --oneline -n 2
08be1f7 (HEAD -> fix/rel2-application-id, origin/main, origin/HEAD, fix/rel1-gate-aliyun-mirror) build: update android applicationId to com.faridamp.pricealarm
 android/app/build.gradle    |   2 +-
 docs/phase_reports/INDEX.md |   1 +
 docs/phase_reports/REL2.md  | 111 ++++++++++++++++++++++++++++++++++++++++++++
 3 files changed, 113 insertions(+), 1 deletion(-)

PS C:\Users\0xFaridAmp\StudioProjects\AlertGG> Select-String -Path android/app/build.gradle -Pattern "applicationId|namespace"
android\app\build.gradle:31:    namespace = "com.example.bitcoin_checker"
android\app\build.gradle:46:        applicationId = "com.faridamp.pricealarm"

PS C:\Users\0xFaridAmp\StudioProjects\AlertGG> Test-Path android/app/google-services.json
True
```
*(نکته: چون تغییر قبلاً در کامیت `08be1f7` روی `origin/main` ثبت شده بود، برنچ `fix/rel2-application-id` هم‌اکنون دقیقاً روی `08be1f7` است و برای همین `git commit` پیام `no changes added to commit` داد.)*

### ۳.۲ اجرای `check.ps1 -SkipPull`
```text
================= SUMMARY =================
commit : 08be1f7 (pull skipped)
[OK]   analyze : No issues found
[OK]   test    : +786 passed, 0 skipped, 0 failed
time   : 0m 37s
RESULT : GREEN
```

### ۳.۳ اجرای `flutter build apk --debug`
- تلاش اول بدون `FLUTTER_STORAGE_BASE_URL` روی `https://storage.googleapis.com/download.flutter.io/...` به خطای شبکه `403 Forbidden` برخورد کرد.
- با تنظیم `$env:FLUTTER_STORAGE_BASE_URL = "https://storage.flutter-io.cn"` بیلد دیباگ با موفقیت انجام شد:
```text
Running Gradle task 'assembleDebug'...                             267.8s
√ Built build\app\outputs\flutter-apk\app-debug.apk
```

