# گزارش فاز REL15a — هویت هسته + اسکنر برند (`ANI PriceAlert`)

- **فاز:** REL15a (`docs/REBRAND_ANI_PRICEALERT.md:36-45`) — **فقط REL15a** (بدون b/c/d).
- **مقادیر نهایی:** نام نمایشی `ANI PriceAlert`، `applicationId = com.faridamp.anipricealert`، پیشوند SKU: `anipricealert_`.
- **رعایت PR-gated:** فایل‌های `android/app/build.gradle`، `android/app/src/main/AndroidManifest.xml` و `app/config.py` **مستقیم تغییر داده نشدند** و برای هر سه، patch استاندارد در `docs/patches/` آماده شد.
- **اسرار:** هیچ secret، توکن بات، `google-services.json`، `.jks` یا `key.properties` commit نشده است.

---

## ۱. خروجی پایه‌ی `check_brand` (قبل از تغییرات)

اسکنر `scripts/check_brand.ps1` ساخته شد (فقط‌خواندنی، بدون اتصال به `check.ps1` تا REL15d). چون در این محیط Linux دستور `pwsh` نصب نیست، آینه‌ی دقیق الگوریتم آن با `python3` روی مخزن اجرا شد:

```text
Scanned files : 867

String             |  Files |  Lines
-------------------+--------+-------
BitcoinChecker     |     19 |     33
Bitcoin Checker    |      1 |      1
bitcoin_checker    |    128 |    740
AlertG             |    138 |    384
alertg             |     22 |     67
24Alarm            |      4 |      4
SignalAlert        |     24 |     70
signalalert        |     29 |     44
Alert1             |      0 |      0
Alarmer            |     56 |    233
pricealarm         |     12 |     36
Profi_car_bot      |     14 |     42
aegkalair          |     10 |     53
aegkalair_bot      |     10 |     53
-------------------+--------+-------
TOTAL              |      - |   1760
```

---

## ۲. تغییرات انجام‌شده در REL15a

### الف) اسکنر برند (مرحله‌ی ۱)
- **جدید:** `scripts/check_brand.ps1` (سازگار با Windows PowerShell 5.1 و 7+، فقط‌خواندنی، پارامترهای `-Fail`، `-Term` و `-Detail`، حذف استثناهای مجاز و `aisocialfeed.com`، بدون اتصال به `check.ps1`).

### ب) تغییرات مستقیم غیر PR-gated
- `android/app/src/main/res/values/strings.xml`: تغییر `app_name` به `ANI PriceAlert`، `widget_name` به `ANI PriceAlert Live Widget` و تمامی برچسب‌های ویجت (`AlertG` → `ANI PriceAlert`).
- `lib/core/config.dart:53`: مقدار پیش‌فرض `androidPackageId` → `com.faridamp.anipricealert`.
- `lib/core/services/app_update_service.dart:155,177`: مقدار fallback `packageId` برای لینک‌های `bazaar://`، `myket://`، `market://` و `cafebazaar.ir/app/...` → `com.faridamp.anipricealert`.
- `lib/features/subscription/services/billing_adapter.dart:20-23`: پیشوند SKUها → `anipricealert_plus_monthly`، `anipricealert_plus_yearly`، `anipricealert_premium_monthly`، `anipricealert_premium_yearly`.
- `app/billing_cafebazaar.py:38,44-47`: `DEFAULT_PACKAGE_NAME` → `com.faridamp.anipricealert` و کلیدهای `SKU_CATALOG` → `anipricealert_*`.
- `.env.example:112,132`: `APP_ANDROID_PACKAGE_ID` و `CAFEBAZAAR_PACKAGE_NAME` → `com.faridamp.anipricealert`.
- `docs/CAFEBAZAAR_BILLING_DESIGN.md`: پکیج اندروید و ۴ SKU → `com.faridamp.anipricealert` و `anipricealert_*`.
- `test/app_update_and_share_test.dart`: همه‌ی لینک‌ها و `package_id`های تست → `com.faridamp.anipricealert`.
- `tests/test_billing_cafebazaar.py`: `package_name` و همه‌ی `sku_id`ها → `com.faridamp.anipricealert` و `anipricealert_*`.
- `docs/APP_IDENTITY.md`: به‌روزرسانی مقادیر فعلی (`strings_app_name`، `app_config_package_id`، `release_signing = key.properties` پس از جایگزینی `build.gradle`، افزودن `billing_sku_prefix = anipricealert_`) و پرکردن ستون «مقدار نهایی» طبق `docs/REBRAND_ANI_PRICEALERT.md`. (`application_id` و `android_label` در ستون «مقدار فعلی» تا merge شدن patchهای PR-gated عمداً مطابق فایل زنده نگه داشته شده‌اند تا `check_identity.ps1` روی `0 diff` بماند.)

### ج) patchهای فایل‌های PR-gated (بدون تغییر مستقیم روی `main`)
1. **`docs/patches/REL15a_build_gradle.diff`** — `android/app/build.gradle:86`: `applicationId = "com.faridamp.anipricealert"` (روی نسخه‌ی دارای REL13).
2. **`docs/patches/REL15a_android_manifest.diff`** — `android/app/src/main/AndroidManifest.xml:21`: `android:label="ANI PriceAlert"`.
3. **`docs/patches/REL15a_app_config.diff`** — `app/config.py:168,186` و هم‌زمان `tests/test_app_version_endpoint.py:27,36-41` → `com.faridamp.anipricealert` (جفت‌شده در یک patch تا `pytest` هم قبل و هم بعد از اعمال PR سبز بماند).

> **نکته‌ی مهم برای `build.gradle`:** طبق `docs/REBRAND_ANI_PRICEALERT.md`، پس از اعمال `REL15a_build_gradle.diff`، مالک باید اپ اندروید جدید `com.faridamp.anipricealert` را در Firebase (`alertrade-bdbcb`) اضافه کند و `google-services.json` جدید را فقط محلی جایگزین کند (بدون commit).

---

## ۳. خروجی `check_brand` بعد از تغییرات REL15a (قبل از merge patchهای PR-gated)

```text
Scanned files : 870

String             |  Files |  Lines
-------------------+--------+-------
BitcoinChecker     |     19 |     31
Bitcoin Checker    |      1 |      1
bitcoin_checker    |    128 |    740
AlertG             |    136 |    377
alertg             |     18 |     37
24Alarm            |      3 |      3
SignalAlert        |     24 |     70
signalalert        |     29 |     44
Alert1             |      0 |      0
Alarmer            |     55 |    232
pricealarm         |      7 |     22
Profi_car_bot      |     14 |     42
aegkalair          |     10 |     53
aegkalair_bot      |     10 |     53
-------------------+--------+-------
TOTAL              |      - |   1705
```

### وضعیت ۲۲ خط باقی‌مانده‌ی `pricealarm`:
- `android/app/build.gradle:86` (منتظر اعمال `docs/patches/REL15a_build_gradle.diff`)
- `app/config.py:168,186` و `tests/test_app_version_endpoint.py:27,36-41` (منتظر اعمال `docs/patches/REL15a_app_config.diff`)
- `docs/APP_IDENTITY.md:16` (ستون «مقدار فعلی» تا merge شدن patch)
- `docs/patches/REL15a_build_gradle.diff:7` و `docs/patches/REL15a_app_config.diff` (خطوط `-` داخل خود patchها)
- `docs/RELEASE_ROADMAP_FOR_PROGRAMMER.md:125` (سابقه‌ی تاریخی توضیح REL12)

---

## ۴. راستی‌آزمایی

### انجام‌شده در محیط Linux:
- `python3 -m unittest tests/test_billing_cafebazaar.py tests/test_plans_config.py` → **`Ran 16 tests in 0.017s — OK (skipped=3)`** (۳ تست FastAPI به دلیل نصب‌نبودن `fastapi` در این کانتینر skip شدند).
- بررسی خط‌به‌خط و بازسازی دقیق هر ۳ فایل patch با `difflib.unified_diff` (تمام hunkها با `android/app/build.gradle`، `AndroidManifest.xml`، `app/config.py` و `tests/test_app_version_endpoint.py` تطابق کامل دارند).
- شبیه‌سازی `scripts/check_identity.ps1` → **`diffs=0, release_signing=key.properties`**.
- توازن آکولاد/پرانتز در `scripts/check_brand.ps1` تأیید شد.

### دستورات بررسی روی ویندوز و `server360`:

```powershell
git apply --check docs/patches/REL15a_build_gradle.diff
git apply --check docs/patches/REL15a_android_manifest.diff
git apply --check docs/patches/REL15a_app_config.diff
powershell -ExecutionPolicy Bypass -File .\scripts\check_brand.ps1
powershell -ExecutionPolicy Bypass -File .\scripts\check_identity.ps1
powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull
```

و روی `server360`:

```bash
pytest -q tests/test_billing_cafebazaar.py tests/test_plans_config.py tests/test_app_version_endpoint.py
```
