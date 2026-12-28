# گزارش فاز BILL-C2 — تأیید ارتقا و جلوگیری از تنزل

- **تاریخ:** 2026-12-28
- **مبنای اجرا:** بخش ۴ سند `docs/BILLING_PREPAID_PHASES.md` (فاز `BILL-C2`)
- **Commit:** در محیط کانتینر `.git` در دسترس نیست؛ لطفاً پس از اجرای `check.ps1` روی سیستم مالک commit شود.
- **وضعیت:** کد و تست‌ها پیاده‌سازی شدند؛ بررسی توازن ۱۰ زبان و عدم لاگ‌شدن توکن سبز است؛ اجرای `.\check.ps1 -SkipPull` به‌دلیل نبودن `flutter`/`dart`/`pwsh` در کانتینر باید روی سیستم مالک انجام شود.

## فایل‌های تغییرکرده و جدید

1. `lib/features/subscription/services/billing_verification_client.dart`
   - افزودن مقدار `BillingVerifyStatus.lowerTierActive`.
   - افزودن فیلدهای اختیاری/nullable `previousTier` (`String?`) و `replacedDays` (`int?`) به `BillingVerifyResult` و parse ایمن `previous_tier` و `replaced_days` در پاسخ `200` (نبودنشان خطا نمی‌دهد).
   - نگاشت پاسخ HTTP `409` با کد `lower_tier_active` (هم `detail.status` و هم `status` سطح بالا) به `BillingVerifyStatus.lowerTierActive`.
2. `lib/features/subscription/pages/subscription_plans_page.dart`
   - افزودن helper `_remainingDays(DateTime? expiresAtUtc)` (سقف روزهای باقی‌مانده).
   - افزودن دیالوگ تأیید ارتقا `_showUpgradeConfirmDialog` با متن «N روز باقی‌مانده‌ی {tier} با خرید این طرح جایگزین می‌شود»، `CheckboxListTile` تأیید (`Key('sub_upgrade_confirm_checkbox')`)، دکمه‌ی `ادامه` (`Key('sub_upgrade_confirm_continue_btn')` تا تیک‌خوردن غیرفعال)، و دکمه‌ی `انصراف` (`Key('sub_upgrade_confirm_cancel_btn')`).
   - در `_handlePurchase` پیش از `_adapter.purchase`:
     - تنزل (`_selectedTier.rank < currentTier.rank`): مسدودسازی کامل بدون تماس با `purchase`.
     - ارتقا (`_selectedTier.rank > currentTier.rank`): نمایش دیالوگ تأیید؛ بدون تأیید هیچ تماسی با `purchase` انجام نمی‌شود.
     - تمدید همان tier فعال (`_selectedTier == currentTier`): بدون دیالوگ و مستقیم به `purchase`.
   - در `_buildBottomBar`:
     - فعال‌کردن دکمه‌ی خرید برای تمدید همان tier پولی با برچسب `sub_cta_renew`.
     - غیرفعال‌کردن دکمه‌ی خرید در حالت تنزل به همراه متن توضیحی `Key('sub_downgrade_blocked_text')`.
   - در `_verifyAndApplyReceipt`: مدیریت `BillingVerifyStatus.lowerTierActive` با نمایش پیام `sub_lower_tier_active_snack` بدون تغییر پلن محلی و بدون مصرف توکن.
   - در `_handleRestore`: جلوگیری از ارسال تکراری همان توکن در یک چرخه (`seenTokens`)، عدم مصرف و عدم تغییر پلن محلی در حالت `lowerTierActive`، و نمایش پیام `sub_lower_tier_active_snack` حداکثر یک بار.
3. فایل‌های زبان (هر ۱۰ فایل هم‌زمان، مجموع ۷۱۴ کلید با توازن کامل):
   - `lib/core/localization/locales/fa.dart`
   - `lib/core/localization/locales/en.dart`
   - `lib/core/localization/locales/ckb.dart`
   - `lib/core/localization/locales/ar.dart`
   - `lib/core/localization/locales/tr.dart`
   - `lib/core/localization/locales/de.dart`
   - `lib/core/localization/locales/es.dart`
   - `lib/core/localization/locales/fr.dart`
   - `lib/core/localization/locales/ru.dart`
   - `lib/core/localization/locales/zh.dart`
   - کلیدهای افزوده‌شده: `sub_cta_renew`، `sub_upgrade_confirm_title`، `sub_upgrade_confirm_body`، `sub_upgrade_confirm_checkbox`، `sub_upgrade_confirm_continue`، `sub_upgrade_confirm_cancel`، `sub_downgrade_blocked_desc`، `sub_lower_tier_active_snack`.
4. `test/subscription_upgrade_confirm_test.dart` (جدید)
   - تست واحد `BillingVerificationClient`: نگاشت `409 lower_tier_active` (تو در تو و سطح بالا) و parse اختیاری `previous_tier` / `replaced_days`.
   - تست ویجت (۱): ارتقا (`Plus` → `Premium`) — `ادامه` تا تیک غیرفعال، بعد از تیک `purchase` صدا زده می‌شود.
   - تست ویجت (۲): انصراف از دیالوگ ارتقا ⇒ `purchase` صفر بار.
   - تست ویجت (۳): تنزل (`Premium` → `Plus`) ⇒ دکمه غیرفعال با متن توضیحی، `purchase` صفر بار.
   - تست ویجت (۴): تمدید همان tier (`Plus` → `Plus`) ⇒ بدون دیالوگ و تماس مستقیم با `purchase`.
   - تست ویجت (۵): پاسخ `409 lower_tier_active` ⇒ نمایش پیام دقیق پشتیبانی، عدم تغییر پلن محلی و عدم مصرف توکن.
   - تست بازیابی (`restore`): رد توکن تکراری بدون حلقه، عدم مصرف، و نمایش پیام `lowerTierActive` فقط یک بار.
   - تست ایستا: نبودن `print(` و `debugPrint(` در فایل‌های billing.
5. `docs/phase_reports/BILL-C2.md` (همین گزارش)

## فایل‌های PR-gated و دست‌نخورده

- هیچ‌یک از فایل‌های `pubspec.yaml`، `gradle`، `AndroidManifest.xml`، `server.py`، `app/config.py` و هیچ فایل یا سند دیگری تغییر، حذف یا جابه‌جا نشد.

## بررسی‌های انجام‌شده در کانتینر

- **توازن ۱۰ زبان (اسکریپت Python):**
  - `fa, en, ckb, ar, tr, de, es, fr, ru, zh`: هر ۱۰ فایل دقیقاً `714` کلید، بدون کلید تکراری، بدون مقدار خالی، بدون خطای نحوی، و با placeholderهای دقیقاً یکسان (`{days}` و `{tier}`).
- **بهداشت لاگ توکن (`grep`):**
  - هیچ موردی از `print(` یا `debugPrint(` در `billing_verification_client.dart` و `subscription_plans_page.dart` وجود ندارد.
- **توازن پرانتز/آکولاد فایل‌های Dart:**
  - هر سه فایل `billing_verification_client.dart`، `subscription_plans_page.dart` و `test/subscription_upgrade_confirm_test.dart` متعادل هستند.

## موارد باز / اقدام لازم توسط مالک

1. در این کانتینر ابزارهای `flutter`، `dart`، `pwsh` و `.git` نصب نیستند؛ لطفاً روی سیستم ویندوز اجرا کنید:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull
   ```
2. در صورت سبز بودن خروجی، تغییرها را commit و push کنید تا `BILL-C2` نهایی شود.
3. موارد باقی‌مانده‌ی مالک از بخش ۵ سند: تعیین قیمت و ساخت ۶ SKU نوع Consumable در پیشخان، تنظیم `CAFEBAZAAR_PRODUCT_TYPE=consumable` در `.env` سرور و restart سرور (`./run_server.sh restart`)، بیلد با `--dart-define=BAZAAR_PRODUCT_TYPE=consumable`، نصب cron بکاپ روزانه و تست sandbox.
