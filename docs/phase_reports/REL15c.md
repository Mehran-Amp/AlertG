# گزارش فاز REL15c — متن‌های نمایشی، ۱۰ زبان، صفحات حقوقی و ممیزی دارایی‌های تصویری

> **تاریخ:** ۲۰۲۶-۱۲-۲۳  
> **مرجع مشخصات:** `docs/REBRAND_ANI_PRICEALERT.md` (فاز REL15c)  
> **وضعیت:** تکمیل‌شده (به‌جز ۲ فایل PR-gated که به‌صورت unified diff در `docs/patches/` آماده شده‌اند)  
> **دامنه:** فقط **REL15c**؛ هیچ تغییری در شناسه‌های داخلی REL15d (`namespace`, پکیج کاتلین، نام پکیج Dart، کلاس `BitcoinCheckerApp`، نام لاگرهای `signalalert.*` و `Alarmer*`) انجام نشده است.

---

## ۱. خلاصه‌ی تغییرات انجام‌شده

### الف) ۱۰ فایل ترجمه‌ی Flutter (`lib/core/localization/locales/*.dart`)
در هر ۱۰ زبان (`ar`, `ckb`, `de`, `en`, `es`, `fa`, `fr`, `ru`, `tr`, `zh`) کلیدهای `share_app_title`، `share_app_message`، `app_update_sheet_title` و `app_update_force_title` (خطوط ۶۳۶، ۶۳۸، ۶۴۱، ۶۴۲) با نگارش طبیعی و گرامر صحیح هر زبان به `ANI PriceAlert` به‌روز شدند (مثل `ANI PriceAlert\'i` در ترکی و `ANI PriceAlert-Update` در آلمانی).  
- **پاریتی ۱۰ زبان:** **۶۷۰ کلید یکسان در تمام ۱۰ فایل — ۰ اختلاف.**

### ب) دیکشنری ۱۰ زبانه‌ی سرور (`app/i18n.py`)
تمامی ۴۱ مورد `AlertG`/`ALERTG` در docstring و کلیدهای `engine_radar`، `engine_events`، `upcoming_event_header` و `reminder_30m_header` در هر ۱۰ زبان به `ANI PriceAlert` / `ANI PRICEALERT` تبدیل شدند.  
- **پاریتی ۱۰ زبان:** **۶۸ کلید یکسان در تمام ۱۰ زبان — ۰ رشته‌ی قدیمی.**

### ج) سایر متن‌های دیدنی UI، ویجت، اندروید، وب و حقوقی
- **Flutter (`lib/`):**
  - `lib/core/constants/strings.dart`: `appName = 'ANI PriceAlert'` و docstring
  - `lib/core/utils/oem_reliability_guide.dart`: ۱۴ رشته‌ی فارسی/انگلیسی راهنمای OEM
  - `lib/features/settings/pages/subpages/reliability_settings_page.dart`: ۲ رشته‌ی فارسی/انگلیسی راهنمای قفل در Recent Apps
  - `lib/features/market_events/widgets/social_event_card.dart`: ۳ رشته‌ی نمایشی کارت اشتراک‌گذاری
  - `lib/features/widgets/alert_bento_home_widget.dart`: عنوان هدر و comment ویجت Bento
  - `lib/features/settings/pages/debug_diagnostics_page.dart`: هدر گزارش تشخیصی `=== ANI PriceAlert Diagnostic Report ===`
  - `lib/features/exchanges/base/crypto_catalog_service.dart`: User-Agent → `ANIPriceAlert-Flutter-CryptoCatalog/2.0`
  - کامنت‌های فنی غیر PR-gated در `format_utils.dart`، `crypto_catalog_data.dart`، `currency_pairs_helper.dart`، `exchange.dart`، `standard_rest_exchange.dart`، `exchange_registry.dart`، `bourse_alert_api.dart`، `iran_bourse_service.dart`، `subscription_tier.dart` و خط ۱۴۹ `lib/main.dart`.
- **Android (غیر PR-gated):**
  - `AlarmerBentoWidgetProvider.kt`: خطوط ۱۹، ۱۷۵، ۱۹۲ → `"ANI PriceAlert"`
  - `MainActivity.kt`: کامنت خط ۶۰۸ → `ANI PriceAlert`
  - `res/layout/alarmer_bento_widget_layout.xml:53` و `alarmer_bento_widget_preview.xml:36` → `android:text="ANI PriceAlert"`
- **Web و ریشه:**
  - `index.html`: `<title>`، `og:title` و `apple-mobile-web-app-title` → `ANI PriceAlert`
  - `src/App.tsx:4192`: `ANI PriceAlert v2.6.0 Online`
  - `README.md`، `ROLLBACK_PLAN.md`، `check.ps1:2`، `design.md`، `requirements.md`، `tasks.md`، `market-bridge.php`، `run_server.sh`، `test_push.py`
- **صفحات حقوقی و کاربرمحور:**
  - `docs/privacy_policy.html` (فارسی و انگلیسی + کامنت بالای فایل)
  - `docs/terms.html` (فارسی و انگلیسی + کامنت بالای فایل)
  - `docs/delete_account.html` (شامل موضوع `mailto:` → `ANI%20PriceAlert%20Account%20Deletion%20Request`)
  - `docs/STORE_DATA_SAFETY.md` و `docs/CAFEBAZAAR_BILLING_DESIGN.md`
  - سایر مستندات و اسکریپت‌های غیر PR-gated و کامنت‌های `app/` و `tests/` (با **حفظ کامل مسیرهای واقعی سرور** مثل `~/AlertG1/AlertG/...`، `/home/aisocial/AlertG1/AlertG/...` و نام متغیر محیطی `SIGNALALERT_BRIDGE_TOKEN`).
- **فایل `docs/STORE_LISTING.md`:** در مخزن وجود ندارد (بررسی شد).
- **تست‌ها:**
  - `test/auth_login_claim_test.dart:575` (`AlertGGBot` → `ANIPriceAlert_bot`)
  - `test/auth_telegram_flow_test.dart` (۹ خط `AlertGTestBot` → `ANIPriceAlertTestBot`)
  - `test/sign_in_sheet_test.dart:233` (`AlertGBot` → `ANIPriceAlert_bot`)
  - `tests/test_auth_telegram.py:35,69` (`AlertGBot` → `ANIPriceAlert_bot`)
  - `tests/test_phase3_baseline_and_catalog.py:103,123` (`ANI PriceAlert Enterprise Engine v9.9.9`)
  - docstring در ۳۵ فایل تست پایتون دیگر.

---

## ۲. Patchهای PR-gated (فایل‌های اصلی دست‌نخورده‌اند)

دو فایل PR-gated مطابق قوانین مستقیماً تغییر داده نشدند و patch آن‌ها با `difflib.unified_diff` تولید و خط‌به‌خط (بازسازی بایت‌به‌بایت) تأیید شد:

1. `docs/patches/REL15c_telegram.diff` — `app/notifier/telegram.py` (خطوط ۵۷۴، ۵۸۱، ۵۸۶ → `ANI PriceAlert`)
2. `docs/patches/REL15c_server.diff` — `server.py` (خطوط ۳۲۹، ۴۲۵، ۴۳۱، ۴۶۷، ۵۷۶، ۶۰۱، ۶۳۰، ۶۶۰ → `ANI PriceAlert`)

---

## ۳. جدول `check_brand` قبل و بعد

- **قبل (خروجی تأییدشده‌ی PC روی کامیت `b4e16e7`، ۸۷۳ فایل اسکن‌شده):**
- **بعد (خروجی واقعی تأییدشده‌ی PC روی کامیت `0f63353`، ۸۷۵ فایل اسکن‌شده — شامل فایل‌های `docs/patches/` و `google-services.json` محلی):**

| رشته | قبل (فایل / خط) | بعد — PC (فایل / خط) | تغییر خط |
|---|---:|---:|---:|
| `BitcoinChecker` | 19 / 31 | 5 / 8 | -23 |
| `Bitcoin Checker` | 1 / 1 | **0 / 0** | -1 |
| `bitcoin_checker` | 129 / 742 | 129 / 742 | 0 |
| `AlertG` | 136 / 377 | 13 / 64 | -313 |
| `alertg` | 18 / 37 | 18 / 37 | 0 |
| `24Alarm` | 3 / 3 | 1 / 1 | -2 |
| `SignalAlert` | 24 / 70 | 3 / 17 | -53 |
| `signalalert` | 29 / 44 | 30 / 45 | +1 |
| `Alert1` | 0 / 0 | 0 / 0 | 0 |
| `Alarmer` | 55 / 232 | 54 / 231 | -1 |
| `pricealarm` | 7 / 22 | 7 / 22 | 0 |
| `Profi_car_bot` | 1 / 1 | 1 / 1 | 0 |
| `aegkalair` | 0 / 0 | 0 / 0 | 0 |
| `aegkalair_bot` | 0 / 0 | 0 / 0 | 0 |
| **TOTAL** | **1560** | **1168** | **-392** |

> اختلاف جزئی نسبت به آینه‌ی پایتون کانتینر (`1143`) دقیقاً به دلیل این است که `check_brand.ps1` روی PC پوشه‌ی `docs/patches/` (مثل `REL15a_android_manifest.diff`، `REL15c_telegram.diff`، `REL15c_server.diff`) و `android/app/google-services.json` محلی را نیز می‌شمارد.

### تفکیک دقیق موارد باقی‌مانده از ۵ رشته‌ی REL15c

| رشته | فایل | خطوط | دلیل باقی‌ماندن |
|---|---|---|---|
| `BitcoinChecker` | `android/app/src/main/AndroidManifest.xml` | 21 | PR-gated — تحت پوشش `docs/patches/REL15a_android_manifest.diff` |
| `BitcoinChecker` | `docs/APP_IDENTITY.md` | 19 | ثبت وضعیت فعلی فایل PR-gated بالا تا زمان merge |
| `BitcoinChecker` | `lib/main.dart` | 164, 175, 183 | نام کلاس داخلی `BitcoinCheckerApp` — موکول به REL15d |
| `BitcoinChecker` | `metadata.json` | 2 | محدودیت پلتفرم میزبان (تغییر نام `metadata.json` پس از نوبت اول ممنوع) |
| `AlertG` | `app/notifier/telegram.py` | 574, 581, 586 | PR-gated — تحت پوشش `docs/patches/REL15c_telegram.diff` |
| `AlertG` | `app/markets/iran_bourse/monitor.py` | 342 | مسیر واقعی فایل‌سیستم سرور `~/AlertG1/AlertG/...` |
| `AlertG` | `scripts/health_check.py` | 6 | مسیر واقعی cron سرور `/home/aisocial/AlertG1/AlertG/...` |
| `AlertG` | `docs/ALERT_CARD_AUDIT.md`, `IRAN_BOURSE_*.md`, `KEY_ROTATION_RUNBOOK.md`, `OPS.md`, `release_gate.md` | مسیرهای `AlertG1/AlertG` | مسیر واقعی پوشه‌ی سرور روی `server360` |
| `AlertG` | `docs/RELEASE_ROADMAP_FOR_PROGRAMMER.md` | 125 | سابقه/یادداشت تاریخی |
| `AlertG` | `docs/baseline_iran_bourse.txt` | 1 | فایل خروجی baseline تاریخی |
| `24Alarm` | `docs/RELEASE_ROADMAP_FOR_PROGRAMMER.md` | 125 | سابقه/یادداشت تاریخی |
| `SignalAlert` | `server.py` | 329, 425, 431, 467, 576, 601, 630, 660 | PR-gated — تحت پوشش `docs/patches/REL15c_server.diff` |
| `SignalAlert` | `snapshots/baseline_phase3_20261011T161047Z.json` | 4 | snapshot تاریخی immutable |

---

## ۴. ممیزی تصاویر، آیکون‌ها و Splash (فقط گزارش — بدون ویرایش)

| مسیر | نوع / اندازه | نتیجه‌ی بررسی متنی / برند | اقدام پیشنهادی مالک |
|---|---:|---|---|
| `android/app/src/main/res/drawable/ic_launcher_foreground.xml` | XML (469 B) | آیکون برداری زنگ هشدار طلایی بدون متن برند | جایگزینی با لوگوی نهایی `ANI PriceAlert` در زمان انتشار |
| `android/app/src/main/res/drawable/ic_launcher_background.xml` | XML | پس‌زمینه‌ی آیکون لانچر (بدون متن) | هماهنگ‌سازی رنگ با هویت جدید در صورت نیاز |
| `android/app/src/main/res/drawable/launch_background.xml` و `drawable-v21/launch_background.xml` | XML | splash اندروید (بدون متن برند قدیمی) | افزودن لوگوی جدید در صورت نیاز |
| `android/app/src/main/res/drawable/widget_preview_bento.xml` | XML | پیش‌نمایش برداری ویجت Bento | بدون رشته‌ی برند قدیمی در XML (رندر واقعی از `alarmer_bento_widget_preview.xml` اصلاح شد) |
| `android/app/src/main/res/drawable/widget_preview_date_ticker.xml` | XML (4898 B) | پیش‌نمایش ردیف‌های ticker (بدون متن برند) | بدون نیاز به تغییر متنی |
| `android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml` و `ic_launcher_round.xml` | XML | ارجاع به لایه‌های adaptive icon | پس از تحویل آیکون جدید جایگزین/بازتولید شوند |
| `public/logo.svg` و `public/favicon.svg` | SVG (8464 B) | نماد موج رادار/هشدار بدون متن برند (تنها کامنت‌های طراحی) | جایگزینی با لوگوی نهایی برند |
| `public/apple-touch-icon.png`, `favicon-32.png`, `favicon-64.png`, `icon-192.png`, `icon-512.png` | PNG (1.8–83 KB) | فایل‌های رستر (در کانتینر بدون بررسی بصری انسانی) | بررسی چشمی و بازتولید از لوگوی نهایی `ANI PriceAlert` |
| `test/goldens/iran_hub_{dark,light}.png`, `market_chooser_{dark,light}.png` | PNG (52–76 KB) | تصاویر golden تست‌های UI | بازبینی و در صورت تغییر بصری، به‌روزرسانی با `flutter test --update-goldens` |

---

## ۵. نتایج تأییدشده‌ی نهایی

| محیط / بررسی | نتیجه |
|---|---|
| **`server360` pytest** | **GREEN** — `44 passed, 1 warning in 2.05s` |
| **PC `check.ps1 -SkipPull` (`0f63353`)** | **GREEN** — `analyze: No issues found`, `+832 passed, 0 skipped, 0 failed`, `0 diff, 0 missing, 4 warn`, `secrets OK` |
| **PC `check_identity.ps1`** | **OK** — `0 diff, 0 missing, 4 warning(s)`؛ `signing=key.properties (present)`؛ `google-services.json present (alertrade-bdbcb)` |
| **PC `check_brand.ps1`** | **OK** — `1560 → 1168` (`Bitcoin Checker = 0`؛ باقی‌مانده‌ها فقط PR-gated / مسیر واقعی سرور / `REL15d` / سوابق تاریخی / `metadata.json` / `docs/patches/`) |
| **پاریتی ۱۰ زبان Flutter (`lib/core/localization/locales/*.dart`)** | **OK** — 10 زبان، **670 کلید یکسان**، 0 اختلاف |
| **پاریتی ۱۰ زبان سرور (`app/i18n.py`)** | **OK** — 10 زبان، **68 کلید یکسان**، 0 برند قدیمی |
| **صحت patchهای PR-gated (`REL15c_telegram.diff`, `REL15c_server.diff`)** | **OK** — بازسازی بایت‌به‌بایت در کانتینر و `git apply --check` روی PC هر دو بدون خطا تأیید شدند |

---

## ۶. دستورات بررسی روی Windows PC و `server360`

### Windows PC
```powershell
git apply --check docs/patches/REL15c_telegram.diff
git apply --check docs/patches/REL15c_server.diff
powershell -ExecutionPolicy Bypass -File .\scripts\check_brand.ps1
powershell -ExecutionPolicy Bypass -File .\scripts\check_identity.ps1
powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull
```

### `server360`
```bash
pytest -q tests/test_auth_telegram.py tests/test_billing_cafebazaar.py tests/test_plans_config.py tests/test_phase3_baseline_and_catalog.py tests/test_undefined_names_static_analysis.py
```
