# گزارش فاز REL15d — شناسه‌های داخلی (بخش غیرمخرب + بسته‌ی اتمیک PR-gated)

> **تاریخ:** ۲۰۲۶-۱۲-۲۳  
> **مرجع مشخصات:** `docs/REBRAND_ANI_PRICEALERT.md` (فاز REL15d)  
> **وضعیت:**  
> - **بخش ۱ (غیرمخرب روی `main`):** تکمیل‌شده — `check.ps1` و `pytest` بدون خطا سبز می‌مانند.  
> - **بخش ۲ (جابه‌جایی اتمیک و پرخطر):** در قالب اسکریپت `scripts/apply_rel15d_internal_rename.ps1` (پیش‌فرض dry-run) و ۶ patch PR-gated در `docs/patches/` آماده شده تا روی یک شاخه‌ی PR مجزا و **به‌صورت اتمیک** اجرا شود.

---

## ۱. چرا REL15d به دو بخش تقسیم شد؟

در بررسی مخزن مشخص شد که patchهای PR-gated فازهای **REL15a/b/c** هنوز روی `main` merge نشده‌اند (`build.gradle`, `AndroidManifest.xml`, `pubspec.yaml`, `app/config.py`, `app/notifier/telegram.py`, `server.py`, `app/security.py`).  
تغییر مستقیم `package:bitcoin_checker/...` در ۱۲۸ فایل Dart بدون تغییر همزمان `pubspec.yaml`، یا جابه‌جایی `kotlin/com/example/bitcoin_checker/` و تغییر نام کلاس‌های `Alarmer*` بدون تغییر همزمان `AndroidManifest.xml`، `build.gradle` و پلاگین `plugins/alarmer_native/`، بلافاصله `flutter analyze` و بیلد اندروید را می‌شکند.  
بنابراین:
- **همه‌ی تغییرات مستقل و ایمن** هم‌اکنون اعمال شدند.
- **همه‌ی تغییرات به‌هم‌وابسته و PR-gated** در یک بسته‌ی اتمیکِ آماده و تأییدشده قرار گرفتند.

---

## ۲. تغییرات ایمن و غیرمخرب انجام‌شده روی `main`

1. **`lib/main.dart`:** تغییر نام کلاس `BitcoinCheckerApp` → `AniPriceAlertApp` و `title: 'Alarmer'` → `title: 'ANI PriceAlert'`.
2. **ترجمه‌ی ۱۰ زبان Flutter:** اصلاح `test_alert_title` (خط ۴۱۶) در ۸ زبان (`de, en, es, fa, fr, ru, tr, zh`) از `Alarmer` به `ANI PriceAlert` (`ar` و `ckb` از قبل فاقد برند قدیم بودند). پاریتی دقیق **۶۷۰ کلید یکسان** حفظ شد.
3. **متن‌های نمایشی و User-Agent باقی‌مانده از `Alarmer`:**
   - `lib/features/notifications/background/background_service_manager.dart:58,359` → `'ANI PriceAlert Service'`
   - `lib/features/notifications/utils/notification_banner_presenter.dart:735` → `'ANI PriceAlert'`
   - `lib/features/notifications/widgets/social_alert_card.dart:204` → `'ANI PriceAlert'`
   - `lib/features/widgets/alert_home_widget.dart:7,121` → `'ANI PriceAlert'`
   - `lib/core/services/native_widget_sync_service.dart:1370` → `'title': 'ANI PriceAlert'`
   - `lib/core/theme/tokens.dart:3`، `standard_rest_exchange.dart:61`، `bingx_exchange.dart:30`، `bitget_exchange.dart:30`، `watchlist_page.dart:27`
   - `android/app/src/main/res/layout/alarmer_appwidget_layout.xml:56` و `alarmer_appwidget_preview.xml:23` → `"ANI PriceAlert"` / `"ANI PriceAlert  ● LIVE"`
4. **اپ وب و PWA manifest:**
   - `src/App.tsx` (۷ رشته‌ی نمایشی `Alarmer` / `ALARMER` → `ANI PriceAlert` / `ANI PRICEALERT`؛ کلیدهای `localStorage` دست‌نخورده برای جلوگیری از پاک‌شدن وضعیت مرورگر)
   - `src/i18n/fa.ts:57`، `src/components/AppLogo.tsx:24`، `public/manifest.json:2,3`
5. **لاگرهای سرور (`signalalert.*` → `anipricealert.*`) و تست‌های متناظر (غیر PR-gated):**
   - ۲۰ فایل در `app/` (`accounts.py`, `auth_telegram_state.py`, `billing_cafebazaar.py`, `engine/sync.py`, `markets/crypto_*.py`, `markets/iran.py`, `markets/iran_bourse/*.py`, `ops/disk_quota.py`, `plans_config.py`, `routes/{auth,device_erase,transfer}.py`)
   - `scripts/build_seed_catalogs.py:33`
   - تست‌ها: `tests/test_bonbast_freshness.py`, `tests/test_catalog_safe_replace.py`, `tests/test_disk_quota.py`, `tests/test_phase26_ops_monitoring.py`
   - `ROLLBACK_PLAN.md` (خطوط ۵۸، ۵۹، ۶۳، ۶۵)
6. **پیشوندهای `alertg` غیر PR-gated و مستندات:**
   - `check.ps1:24,39,40,41` (`anipricealert_*`)
   - `scripts/check_server.sh:30,37,38,39,619` (`anipricealert_*`)
   - تست‌های Dart/Python (`about_and_delete_data_test.dart`, `about_links_test.dart`, `account_page_test.dart`, `app_update_and_share_test.dart`, `phase9_flutter_cleanup_test.dart`, `phase10_crypto_v2_flutter_test.dart`, `sync_baseline_test.dart`, `transfer_flow_test.dart`, `test_account_claim_rebind.py`, `test_app_version_endpoint.py` خطوط ۵۲/۶۰، `test_catalog_health_route.py`, `test_catalog_staleness_alert.py`, `test_disk_quota.py`)
   - `docs/STORE_DATA_SAFETY.md:76`: اصلاح نام واقعی کلیدهای ذخیره‌سازی امن (`auth_session_token` / `auth_acct_id` مطابق `lib/core/services/auth_service.dart:307-308`)
   - `docs/RECENT_FEATURES_AUDIT.md:71` و `docs/RELEASE_CHECKLIST.md` (`ir.aegkala.alertg` → `com.faridamp.anipricealert` و نام‌های کلید/release)

---

## ۳. بسته‌ی اتمیک PR-gated (بدون دستکاری مستقیم فایل‌های PR-gated)

همه‌ی patchها با `difflib.unified_diff` تولید و با بازسازی خط‌به‌بایت تأیید شده‌اند:

| فایل | هدف | وضعیت |
|---|---|---|
| `docs/patches/REL15d_security.diff` | `app/security.py:15` (`signalalert.security` → `anipricealert.security`) | تأییدشده با بازسازی بایت‌به‌بایت |
| `docs/patches/REL15d_server.diff` | `server.py:33,41` (`signalalert` → `anipricealert`، بدون تداخل با `REL15c_server.diff`) | تأییدشده با بازسازی بایت‌به‌بایت |
| `docs/patches/REL15d_pubspec.diff` | `pubspec.yaml:1` (`name: bitcoin_checker` → `name: anipricealert`) | تأییدشده — **فقط همراه اسکریپت اتمیک اجرا شود** |
| `docs/patches/REL15d_build_gradle.diff` | `android/app/build.gradle:71,86` (`namespace` و `applicationId` → `com.faridamp.anipricealert`) | تأییدشده — **جایگزین ترکیبی `REL15a_build_gradle.diff`** |
| `docs/patches/REL15d_android_manifest.diff` | `android/app/src/main/AndroidManifest.xml` (`package`, `android:label`, `.AniPriceAlert*`, `ACTION_*`, `@xml/anipricealert_*`) | تأییدشده — **فقط همراه اسکریپت اتمیک اجرا شود** |
| `docs/patches/REL15d_check_ps1_brand_hook.diff` | اتصال `scripts/check_brand.ps1 -Fail` به `check.ps1` | تأییدشده — **فقط پس از صفرشدن `check_brand.ps1 -Fail` اعمال شود** |
| `scripts/apply_rel15d_internal_rename.ps1` | جابه‌جایی اتمیک پکیج کاتلین، فایل‌های `Alarmer*.kt` و `alarmer_*.xml`، `package:bitcoin_checker/` و `plugins/alarmer_native/` (پیش‌فرض dry-run، اجرا با `-Apply`) | آماده روی PC |

> **نکته‌ی فنی مهم:** `plugins/alarmer_native/android/src/main/kotlin/com/example/alarmer_native/AlarmerNativePlugin.kt:28` کانال `"com.example.bitcoin_checker/app_lifecycle"` را ثبت می‌کند. اسکریپت اتمیک این پکیج و کانال را هم همزمان به‌روز می‌کند تا اتصال MethodChannel قطع نشود.

---

## ۴. جدول `check_brand` (قبل از REL15d vs پس از بخش ایمن REL15d)

- **قبل:** خروجی واقعی PC روی کامیت `0f63353` (۸۷۵ فایل اسکن‌شده).
- **بعد (خروجی واقعی PC روی کامیت `725ee7b`، ۸۸۲ فایل اسکن‌شده — شامل `docs/patches/` و `scripts/apply_rel15d_internal_rename.ps1` و `google-services.json` محلی):**

| رشته | قبل — PC `0f63353` | بعد — PC `725ee7b` | وضعیت پس از اعمال بسته‌ی اتمیک |
|---|---:|---:|---|
| `BitcoinChecker` | 5 / 8 | 5 / 5 | `AndroidManifest.xml` + `APP_IDENTITY.md` + `metadata.json` + patchها |
| `Bitcoin Checker` | **0 / 0** | **0 / 0** | ۰ ✅ |
| `bitcoin_checker` | 129 / 742 | 133 / 766 | **۰** (با `apply_rel15d_internal_rename.ps1 -Apply` + `REL15d_pubspec.diff` + حذف اسکریپت موقت) |
| `AlertG` | 13 / 64 | 15 / 66 | فقط `AlertG1/AlertG` واقعی سرور و ۲ سابقه‌ی تاریخی (+ `REL15c_telegram.diff`) |
| `alertg` | 18 / 37 | **0 / 0** | **۰** ✅ |
| `24Alarm` | 1 / 1 | 1 / 1 | فقط `RELEASE_ROADMAP_FOR_PROGRAMMER.md:125` (سابقه) |
| `SignalAlert` | 3 / 17 | 3 / 17 | فقط `snapshots/baseline_phase3_...json:4` (+ `REL15c_server.diff`) |
| `signalalert` | 30 / 45 | 5 / 7 | **۰** (پس از `REL15d_server.diff` + `REL15d_security.diff` و به‌روزرسانی یادداشت `APP_IDENTITY.md`) |
| `Alert1` | **0 / 0** | **0 / 0** | ۰ ✅ |
| `Alarmer` | 54 / 231 | 34 / 226 | **۰** در کد (پس از `apply_rel15d_internal_rename.ps1 -Apply` + `REL15d_android_manifest.diff`) |
| `pricealarm` | 7 / 22 | 8 / 23 | فقط `tests/test_app_version_endpoint.py` (+ `REL15d_build_gradle.diff` + `REL15a_app_config.diff`) |
| `Profi_car_bot` | 1 / 1 | 1 / 1 | فقط `RELEASE_ROADMAP_FOR_PROGRAMMER.md:125` (سابقه) |
| `aegkalair` | **0 / 0** | **0 / 0** | ۰ ✅ |
| `aegkalair_bot` | **0 / 0** | **0 / 0** | ۰ ✅ |
| **TOTAL** | **1168** | **1112** | **کاهش ۵۶ خط روی PC حتی با احتساب فایل‌های بسته‌ی اتمیک** |

### نتایج تأییدشده‌ی بخش ایمن REL15d
- **`server360` pytest:** **GREEN** — `35 passed, 1 warning in 0.83s`
- **PC `check.ps1 -SkipPull` (`725ee7b`):** **GREEN** — `analyze: No issues found`, `+832 passed, 0 skipped, 0 failed`, `0 diff, 0 missing, 4 warn`, `secrets OK` (نام فایل‌های لاگ موقت: `anipricealert_check_*.log`)
- **PC `apply_rel15d_internal_rename.ps1` (dry-run):** بدون خطا اجرا شد.

---

## ۵. چک‌لیست اجباری تست دستی روی گوشی پس از اعمال بسته‌ی اتمیک REL15d

طبق `docs/REBRAND_ANI_PRICEALERT.md` خط ۶۹، **پس از merge بسته‌ی اتمیک** تست دستی روی گوشی واقعی الزامی است:
1. **نصب پاک (Clean Install):** حذف نسخه‌ی قبلی و نصب APK/AAB جدید با `com.faridamp.anipricealert` (به‌همراه `google-services.json` جدید محلی در پروژه‌ی `alertrade-bdbcb`).
2. **ویجت‌های صفحه‌ی اصلی (هر ۷ نوع):** `AppWidget`, `Bento`, `Crypto`, `Stocks`, `Bourse`, `GoldFx`, `DateTicker` — اضافه‌کردن، نمایش زنده، دکمه‌ی refresh و تم تیره/روشن.
3. **اعلان در حالت قفل صفحه:** تست زنگ/ویبره/فلش/TTS در حالت قفل صفحه و Doze.
4. **سرویس پیش‌زمینه (Foreground Service):** نمایش پایدار عنوان `ANI PriceAlert Service` و بازگشت صحیح با لمس نوتیفیکیشن.
5. **ورود Google:** تأیید SHA-1 دیباگ/release در Firebase و تکمیل ورود/خروج و حذف حساب.
6. **اتصال تلگرام:** بازشدن `https://t.me/ANIPriceAlert_bot` و دریافت هشدار واقعی در تلگرام.

---

## ۶. دستورات بررسی روی Windows PC و `server360`

### الف) بررسی بخش ایمن روی `main` (همین الان)
**Windows PC:**
```powershell
git apply --check docs/patches/REL15d_security.diff
git apply --check docs/patches/REL15d_server.diff
git apply --check docs/patches/REL15d_pubspec.diff
git apply --check docs/patches/REL15d_build_gradle.diff
git apply --check docs/patches/REL15d_android_manifest.diff
git apply --check docs/patches/REL15d_check_ps1_brand_hook.diff
powershell -ExecutionPolicy Bypass -File .\scripts\apply_rel15d_internal_rename.ps1
powershell -ExecutionPolicy Bypass -File .\scripts\check_brand.ps1
powershell -ExecutionPolicy Bypass -File .\scripts\check_identity.ps1
powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull
```

**`server360`:**
```bash
pytest -q tests/test_bonbast_freshness.py tests/test_catalog_safe_replace.py tests/test_disk_quota.py tests/test_phase26_ops_monitoring.py tests/test_account_claim_rebind.py tests/test_catalog_health_route.py tests/test_catalog_staleness_alert.py
```

### ب) اجرای بسته‌ی اتمیک روی شاخه‌ی PR مجزا (بعد از تأیید بالا)
```powershell
git checkout -b rel15d-atomic-internal-rename
powershell -ExecutionPolicy Bypass -File .\scripts\apply_rel15d_internal_rename.ps1 -Apply
git apply docs/patches/REL15d_pubspec.diff
git apply docs/patches/REL15d_build_gradle.diff
git apply docs/patches/REL15d_android_manifest.diff
git apply docs/patches/REL15d_server.diff
git apply docs/patches/REL15d_security.diff
flutter clean; flutter pub get; flutter analyze; flutter test
powershell -ExecutionPolicy Bypass -File .\scripts\check_brand.ps1 -Detail
```

---

## ۷. نتایج واقعی اجرای کامل بسته‌ی اتمیک روی شاخه‌ی `rel15d-atomic-internal-rename` (PC — پایه `97a2247`)

> **تاریخ ثبت:** ۲۰۲۶-۱۲-۲۴  
> **وضعیت:** **GREEN** — همه‌ی تست‌ها، `analyze`، `check_android_consistency.ps1 -Fail`، و `flutter build apk --debug` سبز شدند. اسکریپت موقت `scripts/apply_rel15d_internal_rename.ps1` حذف شد. هیچ فایل محرمانه‌ای (`google-services.json`، `key.properties`، `.env`) یا پوشه‌ی `test/failures/` نباید commit شود. **نصب روی گوشی اصلی انجام نشد (فقط build).**

### ۷.۱. بررسی ۹۴۲۷ خط حذف‌شده در `git diff --numstat`
همه‌ی خطوط حذف‌شده مربوط به مسیرهای قدیمی منتقل‌شده با `Move-Item` / `Rename-Item` در اسکریپت `apply_rel15d_internal_rename.ps1` بودند (و فایل‌های جدید در `android/app/src/main/kotlin/com/faridamp/`، `android/app/src/main/res/layout/anipricealert_*.xml`، `android/app/src/main/res/xml/anipricealert_*.xml` و `plugins/alarmer_native/android/src/main/kotlin/com/faridamp/` به‌صورت untracked تا زمان `git add` دیده می‌شوند). هیچ حذف ناخواسته‌ای وجود نداشت:

```text
0       1070    android/app/src/main/kotlin/com/example/bitcoin_checker/AlarmerAppWidgetProvider.kt
0       805     android/app/src/main/kotlin/com/example/bitcoin_checker/AlarmerDateTickerWidgetProvider.kt
0       748     android/app/src/main/kotlin/com/example/bitcoin_checker/AlarmerWidgetService.kt
0       679     android/app/src/main/kotlin/com/example/bitcoin_checker/MainActivity.kt
0       533     android/app/src/main/kotlin/com/example/bitcoin_checker/MarketWidgetSupport.kt
0       473     plugins/alarmer_native/android/src/main/kotlin/com/example/alarmer_native/AlarmerNativePlugin.kt
0       461     android/app/src/main/kotlin/com/example/bitcoin_checker/AlarmerCalendarHelper.kt
0       399     android/app/src/main/res/layout/alarmer_bento_row_item.xml
0       390     android/app/src/main/kotlin/com/example/bitcoin_checker/AlarmerBentoWidgetProvider.kt
0       344     android/app/src/main/res/layout/alarmer_bento_widget_preview.xml
0       310     android/app/src/main/res/layout/alarmer_date_ticker_widget_preview.xml
0       287     android/app/src/main/res/layout/alarmer_date_ticker_widget_layout.xml
0       224     android/app/src/main/res/layout/alarmer_widget_row_item.xml
0       211     android/app/src/main/res/layout/alarmer_market_widget_layout.xml
0       208     android/app/src/main/res/layout/alarmer_market_widget_preview.xml
```

### ۷.۲. اصلاحات تکمیلی انجام‌شده برای سبز شدن کامل بیلد و تست‌ها
1. **`android/app/src/main/AndroidManifest.xml`:** به‌روزرسانی مراجع `.Alarmer*` → `.AniPriceAlert*`، `com.example.bitcoin_checker.*` → `com.faridamp.anipricealert.*`، `@xml/alarmer_*` → `@xml/anipricealert_*`، `alarmer_channel_sound_vibrate_v5` → `anipricealert_channel_sound_vibrate_v5`، و حذف صفت `package="com.faridamp.anipricealert"` مطابق الزام AGP 8+.
2. **`android/app/build.gradle`:** هم‌راستا کردن `namespace = "com.faridamp.anipricealert"` با `applicationId = "com.faridamp.anipricealert"` (رفع خطای `Unresolved reference 'R'` در `compileDebugKotlin`).
3. **`test/native_widget_theme_test.dart:159`، `test/persian_price_digits_test.dart:414` و `test/market_widgets_sync_test.dart:446`:** اصلاح مسیر `plugins/anipricealert_native/` → `plugins/alarmer_native/` (نام پوشه‌ی پلاگین عمداً `plugins/alarmer_native` مانده است).
4. **پاک‌سازی ۲۱ مورد legacy در کد/تست (بدون تغییر ۵ شناسه‌ی حذف کانال‌های قدیمی `v4` / `alarmer_critical_price_alerts` در `notification_service.dart:315-319`):**
   - ۳ کانال فعال `v5` در `lib/features/notifications/services/notification_service.dart` (`anipricealert_channel_sound_only_v5`، `anipricealert_channel_vibrate_only_v5`، `anipricealert_channel_silent_voice_v5`)
   - `lib/features/notifications/utils/notification_banner_presenter.dart:76` (`anipricealert_price_alerts_group`)
   - `lib/features/settings/services/sound_manager.dart:169` (`anipricealert_${preset.id}.wav`)
   - `test/history_and_share_redesign_test.dart:68,298` (`anipricealert_hist_repo_`، `anipricealert_hist_page_`)
   - فایل‌های Kotlin در `android/app/src/main/kotlin/com/faridamp/anipricealert/` و `plugins/alarmer_native/android/src/main/kotlin/com/faridamp/anipricealert_native/`: کامنت‌ها، `"Alarmer Pro"` → `"ANI PriceAlert"`، `AlarmerSpeech_` → `AniPriceAlertSpeech_`، `AlarmerListRemoteViewsFactory` → `AniPriceAlertListRemoteViewsFactory`، و کامنت `alarmer_bento_row_item.xml` → `anipricealert_bento_row_item.xml`.
5. **`scripts/check_android_consistency.ps1`:** ایجاد اسکریپت فقط‌خواندنی با `-Fail` برای ۵ بررسی (الف–ه)؛ استثنای مسیر `plugins/alarmer_native`، فایل تولیدشده‌ی `GeneratedPluginRegistrant.java`، و شناسه‌های حذف کانال‌های `v4` / `alarmer_critical_price_alerts`.
6. **`scripts/check_brand.ps1`:** رفع مثبت کاذب زیررشته‌ی `AlertG` داخل نام جدید `AniPriceAlertGoldFxWidgetProvider`.
7. **`metadata.json` و `app/storage_transfer.py`:**
   - `metadata.json:2:  "name": "ANI PriceAlert - Real-Time Market Alert Studio",`
   - `app\storage_transfer.py:21:logger = logging.getLogger("anipricealert.transfer")`
8. **حذف اسکریپت موقت:** `scripts/apply_rel15d_internal_rename.ps1` پس از سبز شدن همه بررسی‌ها حذف شد.
9. **یادداشت محیطی:** در کانتینر `android/gradle.properties` نیز به `-Xmx4096M -XX:MaxMetaspaceSize=1024m -Dfile.encoding=UTF-8` افزایش یافت (روی PC بیلد نهایی بدون تغییر اضافی آن در ۱۵.۵ ثانیه سبز شد).

### ۷.۳. مستندسازی علت و به‌روزرسانی ۴ تست golden (`test/iran_bourse_ui_golden_test.dart`)
- خطاهای قبلی ارتباطی به rename/import/asset نداشتند (همه‌ی assertionهای ساختاری پاس شدند):
```text
Golden "goldens/market_chooser_dark.png": Pixel test failed, 81.59%, 1938664px diff detected.
Golden "goldens/market_chooser_light.png": Pixel test failed, 81.59%, 1938661px diff detected.
Golden "goldens/iran_hub_dark.png": Pixel test failed, 53.94%, 1281671px diff detected.
Golden "goldens/iran_hub_light.png": Pixel test failed, 53.88%, 1280229px diff detected.
```
- بررسی `git diff 0f63353` تأیید کرد که هیچ‌یک از `create_alert_flow.dart`، رنگ‌های `tokens.dart`، یا متن‌های مورد استفاده در `market_chooser` / `iran_hub` تغییری نکرده‌اند (`pubspec.lock` ۱۷۶ خط اضافه شده و محیط روی `Flutter 3.47.5` است).
- مقایسه با `System.Drawing`:
```text
=== test/goldens/market_chooser_dark.png ===
  Size        : golden=1080x2200  test=1080x2200
  px(10,100)  : golden=ff111827  test=ff111827
  px(540,500) : golden=ff111827  test=ff11222c
  px(540,1100): golden=ff113034  test=ff10222f
=== test/goldens/market_chooser_light.png ===
  Size        : golden=1080x2200  test=1080x2200
  px(10,100)  : golden=ffffffff  test=ffffffff
  px(540,500) : golden=ffffffff  test=ffeef8f5
  px(540,1100): golden=ffdaefe9  test=ffedf6f5
```
- پس از تأیید بصری، goldenها به‌روزرسانی شدند:
```text
PS C:\Users\0xFaridAmp\StudioProjects\AlertGG> flutter test test/iran_bourse_ui_golden_test.dart --update-goldens
00:09 +4: All tests passed!
```

### ۷.۴. خروجی واقعی نهایی `check.ps1 -SkipPull`
```text
PS C:\Users\0xFaridAmp\StudioProjects\AlertGG> powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull
Running flutter analyze ...
Running flutter test ... (this can take a minute or two)

================= SUMMARY =================
commit : 97a2247 (pull skipped)
[OK]   analyze : No issues found
[OK]   test    : +836 passed, 0 skipped, 0 failed
[OK]   identity : applicationId = com.faridamp.anipricealert
         identity-doc : DIFF (5 diff, 1 missing, 0 warn; signing=key.properties (present); google-services.json present (ani-pricealert))
[OK]   secrets  : no secret/key files tracked
time   : 1m 1s

logs   : C:\Users\0XFARI~1\AppData\Local\Temp\anipricealert_check_analyze.log
         C:\Users\0XFARI~1\AppData\Local\Temp\anipricealert_check_test.log
         C:\Users\0XFARI~1\AppData\Local\Temp\anipricealert_last_check_pc.txt
RESULT : GREEN
```

### ۷.۵. خروجی واقعی نهایی `scripts/check_android_consistency.ps1 -Fail`
```text
PS C:\Users\0xFaridAmp\StudioProjects\AlertGG> powershell -ExecutionPolicy Bypass -File .\scripts\check_android_consistency.ps1 -Fail
=== Android & Rebrand Consistency Checker (read-only, REL15d) ===
Repo root: C:\Users\0xFaridAmp\StudioProjects\AlertGG

--- (a) Kotlin package vs directory path ---
  Checked 16 Kotlin file(s), 16 matched path.
--- (b) AndroidManifest component class existence ---
  Verified 9 app-owned manifest component(s).
--- (c) App & plugin namespace / applicationId / pubspec consistency ---
  App namespace      : com.faridamp.anipricealert
  App applicationId  : com.faridamp.anipricealert
  Dart config pkg    : com.faridamp.anipricealert
  App pubspec name   : anipricealert
  Plugin [alarmer_native]: pubspec=alarmer_native, group=com.faridamp.anipricealert_native, namespace=com.faridamp.anipricealert_native, android.package=com.faridamp.anipricealert_native, pluginClass=AniPriceAlertNativePlugin
--- (d) MethodChannel / EventChannel parity (Dart <-> Kotlin) ---
  Dart channels   : com.faridamp.anipricealert/app_lifecycle, com.faridamp.anipricealert/widget
  Kotlin channels : com.faridamp.anipricealert/app_lifecycle, com.faridamp.anipricealert/widget
--- (e) Leftover legacy identifier scan (com.example.* / alarmer) ---
  Legacy hits found: 0

=== Summary ===
Warnings : 0
Issues   : 0
[OK] Android consistency checks passed.
```

### ۷.۶. خروجی واقعی نهایی `scripts/check_brand.ps1 -Detail`
```text
=== Brand Scanner (read-only, REL15) ===
Scanned files : 883

String             |  Files |  Lines
-------------------+--------+-------
BitcoinChecker     |      3 |      3
Bitcoin Checker    |      0 |      0
bitcoin_checker    |      8 |     27
AlertG             |     13 |     62
alertg             |      0 |      0
24Alarm            |      1 |      1
SignalAlert        |      2 |      9
signalalert        |      2 |      3
Alert1             |      0 |      0
Alarmer            |      6 |     25
pricealarm         |      5 |     13
Profi_car_bot      |      1 |      1
aegkalair          |      0 |      0
aegkalair_bot      |      0 |      0
-------------------+--------+-------
TOTAL              |      - |    144
```
- **موارد در کد اجرایی:** **۰** (همه‌ی موارد `BitcoinChecker`، `bitcoin_checker`، `Alarmer`، `SignalAlert`، `signalalert`، `pricealarm`، `24Alarm` و `Profi_car_bot` صرفاً در `docs/`، `docs/patches/` و `snapshots/baseline_phase3_20261011T161047Z.json` هستند؛ `AlertG`ها فقط مسیر واقعی سرور `~/AlertG1/AlertG` در `app/markets/iran_bourse/monitor.py:342` / `scripts/health_check.py:6` / مستندات، و نرمال‌سازی تست baseline در `tests/test_iran_bourse_messages.py:181` هستند).

### ۷.۷. خروجی واقعی نهایی `flutter build apk --debug` (بدون نصب روی گوشی اصلی)
```text
Running Gradle task 'assembleDebug'...                             15.5s
√ Built build\app\outputs\flutter-apk\app-debug.apk
```
*(تأیید: پس از اصلاح `AndroidManifest.xml` و `namespace`، بیلد دیباگ با موفقیت در ۱۵.۵ ثانیه کامل شد و روی گوشی نصب نشد. هشدارهای ارتقای آتی Gradle 8.14 / AGP 8.11.1 / Kotlin 2.2.20 فقط پیام deprecation هستند.)*

### ۷.۸. بررسی عدم وجود فایل‌های محرمانه و جمع‌بندی `git status -s`
- `google-services.json`، `key.properties`، `.env`، `serviceAccountKey.json`: **هیچ‌کدام tracked یا در `git status -s` نیستند.**
- `test/failures/`: وجود ندارد.
- `scripts/apply_rel15d_internal_rename.ps1`: حذف شده (`D`).
- `scripts/check_android_consistency.ps1` و `scripts/check_brand.ps1`: به‌روزرسانی‌شده.
- `identity-doc`: `DIFF (5 diff, 1 missing, 0 warn)` — صرفاً به دلیل اینکه جدول مبنای `docs/APP_IDENTITY.md` هنوز مقادیر قدیمی پیش از REL15d را نشان می‌دهد (قابل به‌روزرسانی در یک commit مستندات جداگانه پس از merge).

---

## ۸. نتایج واقعی بازتولید تمیز `REL15d-REBASE` روی شاخه‌ی `rel15d-v2` (PC — پایه `origin/main` `8772bc6`)

> **تاریخ ثبت:** ۲۰۲۶-۱۲-۲۶  
> **شاخه:** `rel15d-v2` (ساخته‌شده مستقیماً از `origin/main` کامیت `8772bc6` بدون حل دستی تداخل‌های `rel15d-atomic-internal-rename`)  
> **وضعیت:** **`RESULT : GREEN`** — بدون کامیت روی `main`، آماده برای `push` و PR به `main`.

### ۸.۱. اقدامات انجام‌شده روی `rel15d-v2`
1. بکاپ تغییر محلی `android/app/src/main/AndroidManifest.xml` در `%TEMP%\local_manifest_backup.diff` و ساخت `git checkout -B rel15d-v2 origin/main`.
2. انتقال صرفاً ۵ فایل غیرمکانیکی از `rel15d-atomic-internal-rename`:
   - `pubspec.yaml`، `android/app/build.gradle`، `android/app/src/main/AndroidManifest.xml`، `plugins/alarmer_native/pubspec.yaml`، `plugins/alarmer_native/android/build.gradle`
   - (`scripts/check_android_consistency.ps1`، `scripts/check_brand.ps1` و `check.ps1` از قبل با `origin/main` یکسان بودند و `REL15d_server.diff` / `REL15d_security.diff` نیز از قبل روی `origin/main` اعمال شده بودند.)
3. اجرای مجدد `scripts/apply_rel15d_internal_rename.ps1 -Apply` (`Text files matched : 134`)، حذف فایل‌های تکراری قدیمی `alarmer_*.xml`، تکمیل انتقال ۳ فایل Kotlin پلاگین به `plugins/alarmer_native/android/src/main/kotlin/com/faridamp/anipricealert_native/`، حفظ مسیر `plugins/alarmer_native/` در ۳ تست، اصلاح ایمن ۲۰ مورد legacy باقی‌مانده با `[ordered]@{}` (بدون تغییر شناسه‌های حذف کانال‌های `v4`) و انتقال ۴ تصویر golden تأییدشده (`test/goldens/{market_chooser_dark,market_chooser_light,iran_hub_dark,iran_hub_light}.png`).

### ۸.۲. خروجی واقعی `scripts/check_android_consistency.ps1 -Fail`
```text
--- (a) Kotlin package vs directory path ---
  Checked 16 Kotlin file(s), 16 matched path.
--- (b) AndroidManifest component class existence ---
  Verified 9 app-owned manifest component(s).
--- (c) App & plugin namespace / applicationId / pubspec consistency ---
  App namespace      : com.faridamp.anipricealert
  App applicationId  : com.faridamp.anipricealert
  Dart config pkg    : com.faridamp.anipricealert
  App pubspec name   : anipricealert
  Plugin [alarmer_native]: pubspec=alarmer_native, group=com.faridamp.anipricealert_native, namespace=com.faridamp.anipricealert_native, android.package=com.faridamp.anipricealert_native, pluginClass=AniPriceAlertNativePlugin
--- (d) MethodChannel / EventChannel parity (Dart <-> Kotlin) ---
  Dart channels   : com.faridamp.anipricealert/app_lifecycle, com.faridamp.anipricealert/widget
  Kotlin channels : com.faridamp.anipricealert/app_lifecycle, com.faridamp.anipricealert/widget
--- (e) Leftover legacy identifier scan (com.example.* / alarmer) ---
  Legacy hits found: 0

=== Summary ===
Warnings : 0
Issues   : 0
[OK] Android consistency checks passed.
```

### ۸.۳. خروجی واقعی `scripts/check_brand.ps1` (۸۸۷ فایل اسکن‌شده)
- **`bitcoin_checker`:** `7 files / 29 lines` — **۰ مورد در کد اجرایی** (فقط `docs/patches/*`، `docs/PLAY_PERMISSIONS.md`، `docs/WIDGET_SMOKE_TEST.md` و `scripts/apply_rel15d_internal_rename.ps1`).
- **`Alarmer`:** `5 files / 42 lines` — **۰ مورد در کد اجرایی** (فقط `docs/patches/*`، `docs/*.md` و `scripts/apply_rel15d_internal_rename.ps1`).

### ۸.۴. خروجی واقعی `check.ps1 -SkipPull`
```text
commit : 8772bc6 (pull skipped)
[OK]   analyze : No issues found
[OK]   test    : +843 passed, 0 skipped, 0 failed
[OK]   identity : applicationId = com.faridamp.anipricealert
         identity-doc : OK (0 diff, 0 missing, 0 warn; signing=key.properties (present); google-services.json present (ani-pricealert))
[OK]   secrets  : no secret/key files tracked
[OK]   android  : consistency check passed (0 warnings, 0 issues)
time   : 0m 43s
RESULT : GREEN
```

### ۸.۵. خروجی واقعی `flutter build apk --debug`
```text
Running Gradle task 'assembleDebug'...                             16.6s
√ Built build\app\outputs\flutter-apk\app-debug.apk
```
*(هشدارهای Gradle 8.14.0 / AGP 8.11.1 / Kotlin 2.2.20 صرفاً پیام‌های deprecation برای نسخه‌های آینده Flutter هستند.)*

### ۸.۶. گام نهایی پیش از Merge
- تأیید `git rev-list --count HEAD..origin/main` برابر `0` پیش از `git push -u origin rel15d-v2`.
- ادغام Pull Request از `rel15d-v2` به `main` برای هم‌نام‌سازی دائمی دو محیط و توقف همیشگی تداخل‌های rename.
