# گزارش فاز REL15b — یکپارچه‌سازی بات تلگرام (`@ANIPriceAlert_bot`)

- **فاز:** REL15b (`docs/REBRAND_ANI_PRICEALERT.md:47-55`) — **فقط REL15b** (بدون c/d).
- **مقدار نهایی:** `@ANIPriceAlert_bot` (username بدون `@`: `ANIPriceAlert_bot`، لینک: `https://t.me/ANIPriceAlert_bot` و `tg://resolve?domain=ANIPriceAlert_bot`).
- **رعایت PR-gated:** `app/config.py` مستقیم تغییر داده نشد؛ تغییر آن در `docs/patches/REL15b_app_config.diff` آماده شد (`app/routes/auth.py:408-410` دست‌نخورده ماند تا مقدار خالی صریح در تست `test_empty_bot_username_returns_503` همچنان `503` برگرداند).
- **اسرار:** هیچ توکن بات، secret، `google-services.json`، `.jks` یا `key.properties` commit نشده است. `TELEGRAM_BOT_TOKEN` در `.env.example` خالی باقی مانده است.

---

## ۱. خروجی `check_brand` قبل از REL15b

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

---

## ۲. تغییرات انجام‌شده در REL15b

### الف) ثابت واحد بات تلگرام در Dart (`lib/core/config.dart`)
- افزودن `AppConfig.telegramBotDomain = 'ANIPriceAlert_bot'`، `AppConfig.telegramBotUsername = '@ANIPriceAlert_bot'`، `AppConfig.telegramBotUrl = 'https://t.me/ANIPriceAlert_bot'` و متد `AppConfig.buildTelegramBotUrl({String? startParam})`.

### ب) انتقال همه‌ی ارجاع‌های Dart به ثابت واحد `AppConfig`
- `lib/core/utils/app_lifecycle_helper.dart`
- `lib/features/settings/pages/subpages/telegram_settings_page.dart`
- `lib/features/settings/models/app_settings.dart`
- `lib/features/settings/pages/settings_page.dart`
- `lib/features/widgets/server_status_button.dart`
- `lib/features/market_events/widgets/social_event_card.dart`
- `lib/features/notifications/utils/history_log_presenter.dart`
- `lib/features/notifications/widgets/social_alert_card.dart`

*(در ۱۰ فایل `lib/core/localization/locales/*.dart` هیچ ارجاعی به نام‌های قدیمی بات وجود نداشت؛ متن‌های راهنمای اتصال تلگرام به ۱۰ زبان در `src/i18n/loginTelegram.ts` به‌روز شدند.)*

### ج) Kotlin بومی، وب `src/`، مستندات و `.env.example`
- `android/app/src/main/kotlin/com/example/bitcoin_checker/MainActivity.kt` (خطوط ۱۴۵، ۶۱۳، ۶۱۶) → `ANIPriceAlert_bot`.
- `plugins/alarmer_native/android/src/main/kotlin/com/example/alarmer_native/AlarmerNativePlugin.kt` (خط ۳۰۸) → `ANIPriceAlert_bot`.
- `src/App.tsx` (۱۸ خط) و `src/i18n/loginTelegram.ts` (۲۰ خط در ۱۰ زبان) → `ANIPriceAlert_bot`.
- `docs/privacy_policy.html` (۵ خط)، `docs/terms.html` (کامنت خط ۲)، `docs/STORE_DATA_SAFETY.md` (خطوط ۱۶ و ۵۸) و `docs/APP_IDENTITY.md` → `@ANIPriceAlert_bot`.
- `.env.example:40`: `TELEGRAM_BOT_USERNAME=ANIPriceAlert_bot` (فقط نام کاربری عمومی بات؛ `TELEGRAM_BOT_TOKEN` خالی ماند).

### د) تست‌ها
- `test/history_and_share_redesign_test.dart`
- `test/settings_hub_navigation_test.dart`
- `test/telegram_auth_alerts_policy_test.dart`
- `test/telegram_deep_link_test.dart` (به‌علاوه‌ی تست واحد جدید روی `AppConfig.buildTelegramBotUrl` که `https://t.me/ANIPriceAlert_bot` و `?start=...` را تأیید می‌کند)
- `tests/test_user_telegram_isolation.py`

### هـ) patch PR-gated سرور
- **`docs/patches/REL15b_app_config.diff`** — `app/config.py:81`:
  `TELEGRAM_BOT_USERNAME = os.getenv("TELEGRAM_BOT_USERNAME", "ANIPriceAlert_bot").strip().lstrip("@") or "ANIPriceAlert_bot"`

---

## ۳. بررسی پوشه‌ی `src/` (فقط گزارش — بدون حذف)

پوشه‌ی `src/` شامل **۹ فایل** یک رابط وب/نمونه‌ی Vite + React است (نه بخشی از APK فلاتر):
`src/App.tsx`، `src/components/AlarmCard.tsx`، `src/components/AppLogo.tsx`، `src/i18n/fa.ts`، `src/i18n/loginTelegram.ts`، `src/index.css`، `src/main.tsx`، `src/services/serverAlertService.ts`، `src/utils/symbolNames.ts`.

- **هشدار امنیتی برای بررسی مالک:** در `src/App.tsx` خطوط `2455`، `2617` و `2872` هدر `X-API-Key` به‌صورت ثابت نوشته شده است (مقدار آن در این گزارش چاپ نشده). اگر این پنل وب دیگر استفاده نمی‌شود یا قرار است عمومی باشد، تصمیم حذف/پروکسی‌کردن یا چرخش کلید با مالک است.

---

## ۴. خروجی `check_brand` بعد از REL15b

```text
String             |  Files |  Lines
-------------------+--------+-------
BitcoinChecker     |     19 |     31
Bitcoin Checker    |      1 |      1
bitcoin_checker    |    128 |    741
AlertG             |    136 |    377
alertg             |     18 |     37
24Alarm            |      3 |      3
SignalAlert        |     24 |     70
signalalert        |     29 |     44
Alert1             |      0 |      0
Alarmer            |     55 |    232
pricealarm         |      7 |     22
Profi_car_bot      |      1 |      1
aegkalair          |      0 |      0
aegkalair_bot      |      0 |      0
```

- تنها مورد باقی‌مانده‌ی بات قدیمی (حتی به‌صورت case-insensitive): **`docs/RELEASE_ROADMAP_FOR_PROGRAMMER.md:125`** (سابقه‌ی تاریخی توضیح REL12). در **کل کد، تست‌ها، HTML، Kotlin، TS و Dart**: **۰ مورد**.

---

## ۵. راستی‌آزمایی

- **انجام‌شده در محیط Linux:**
  - بررسی case-sensitive و case-insensitive کل مخزن پس از ویرایش `docs/APP_IDENTITY.md` (صفر مورد در کد/تست/مستندات کاربرمحور؛ فقط سطر تاریخی roadmap باقی مانده است).
  - صحت خط‌به‌خط `docs/patches/REL15b_app_config.diff` با `difflib.unified_diff` و سالم‌ماندن `app/config.py` (PR-gated).
- **دستورات بررسی روی ویندوز و `server360`:**

```powershell
git apply --check docs/patches/REL15b_app_config.diff
powershell -ExecutionPolicy Bypass -File .\scripts\check_brand.ps1
powershell -ExecutionPolicy Bypass -File .\scripts\check_identity.ps1
powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull
```

```bash
pytest -q tests/test_user_telegram_isolation.py tests/test_auth_telegram.py tests/test_account_claim_rebind.py
```
