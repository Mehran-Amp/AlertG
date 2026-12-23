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
