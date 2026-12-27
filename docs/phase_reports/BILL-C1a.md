# BILL-C1a — کاتالوگ ۶ طرح پیش‌پرداخت در اپ (Flutter)

- **وضعیت:** انجام‌شده (در انتظار تأیید مدیر برای `BILL-C1b` — **نکته مهم درباره تست توازن زبان‌ها پایین‌تر ثبت شده**)
- **commit:** این محیط مخزن `.git` ندارد؛ پس از sync/push در مخزن اصلی ثبت شود.
- **سند مرجع:** `docs/BILLING_PREPAID_PHASES.md` بخش ۴ (`BILL-C1a`).
- **اجرای `.\check.ps1 -SkipPull`:** در این محیط `flutter`، `dart` و `powershell`/`pwsh` نصب نیستند؛ باید توسط مالک روی Windows اجرا شود.

## فایل‌های تغییرکرده
1. `lib/features/subscription/services/billing_adapter.dart`
   - `enum BillingPeriod { quarterly, semiannual, yearly; }` با getter `durationDays` (`90` / `180` / `365`).
   - ۶ ثابت SKU جدید جایگزین ثابت‌های `*_monthly` شدند:
     - `skuPlusQuarterly = 'anipricealert_plus_quarterly'`
     - `skuPlusSemiannual = 'anipricealert_plus_semiannual'`
     - `skuPlusYearly = 'anipricealert_plus_yearly'`
     - `skuPremiumQuarterly = 'anipricealert_premium_quarterly'`
     - `skuPremiumSemiannual = 'anipricealert_premium_semiannual'`
     - `skuPremiumYearly = 'anipricealert_premium_yearly'`
   - `SubscriptionProduct.durationDays` (`=> period.durationDays`) اضافه شد.
   - `canonicalCatalog` با دقیقاً ۶ مورد جایگزین شد؛ `forSelection` بدون تغییر باقی ماند.
2. `lib/features/subscription/pages/subscription_plans_page.dart`
   - پیش‌فرض `_selectedPeriod = BillingPeriod.quarterly`.
   - `_buildBillingPeriodToggle` به سوئیچ ۳ بخشی تبدیل شد با کلیدهای دقیق:
     - `Key('sub_period_quarterly_btn')` → `AppStrings.get('sub_period_quarterly', lang)`
     - `Key('sub_period_semiannual_btn')` → `AppStrings.get('sub_period_semiannual', lang)`
     - `Key('sub_period_yearly_btn')` → `AppStrings.get('sub_period_yearly', lang)`
   - padding افقی هر بخش (`horizontal: 4`) و اندازه فونت (`12.0`) کمی جمع‌تر شد تا در عرض `360px` بدون overflow/برش جا شود.
3. `lib/core/localization/locales/fa.dart`
   - `sub_period_monthly` حذف شد و کلیدهای `'sub_period_quarterly': '۳ ماهه'` و `'sub_period_semiannual': '۶ ماهه'` اضافه شدند.
4. `lib/core/localization/locales/en.dart`
   - `sub_period_monthly` حذف شد و کلیدهای `'sub_period_quarterly': '3 Months'` و `'sub_period_semiannual': '6 Months'` اضافه شدند.
5. `test/cafebazaar_billing_test.dart`
   - همه‌ی ارجاعات `skuPlusMonthly` / `skuPremiumMonthly` / `BillingPeriod.monthly` و `Duration(days: 30)` به معادل `quarterly` / `90` روز منتقل شدند.
   - تست جدید `canonicalCatalog exposes exact 6 prepaid SKUs and durationDays` اضافه شد.
6. `test/subscription_tiers_test.dart`
   - `_FakePurchasingAdapter.fetchProducts()` به ۶ SKU پیش‌پرداخت به‌روزرسانی شد.
   - تست RTL فارسی روی عرض `360px` وجود هر ۳ کلید `sub_period_quarterly_btn`، `sub_period_semiannual_btn` و `sub_period_yearly_btn` را بررسی کرده و بین آن‌ها سوئیچ می‌کند.
   - تست خرید LTR انگلیسی از پیش‌فرض `quarterly` (`skuPlusQuarterly`، قیمت `\$12.99 / 3 mo`، اعتبار `90` روز) استفاده می‌کند.
7. `docs/phase_reports/BILL-C1a.md` (این گزارش)

هیچ فایل PR-gated (`pubspec.yaml`، `gradle`، `AndroidManifest.xml`، `server.py`، `app/config.py`) و هیچ فایل/سند دیگری تغییر، جابه‌جا یا حذف نشد.

## بررسی رفتار `AppStrings.get` برای زبان‌های فاقد کلید
در `lib/core/localization/app_strings.dart` (خطوط ۵۵–۵۸):
```dart
static String get(String key, [String lang = 'fa']) {
  final map = _translations[lang] ?? stringsEn;
  return map[key] ?? stringsEn[key] ?? key;
}
```
- **نتیجه:** در زمان اجرا، اگر زبانی کلید را نداشته باشد به شکل امن به **مقدار انگلیسی (`stringsEn[key]`)** برمی‌گردد (یعنی `'3 Months'` / `'6 Months'`)؛ و اگر در `en.dart` هم نباشد خود `key` خام برگردانده می‌شود.
- **یافته‌ی مهم تست (نیازمند توجه مالک):** تست `test/localization_parity_test.dart` (خطوط ۲۸–۴۴) توازن دقیق ۱۰۰٪ مجموعه کلیدها میان همه‌ی ۱۰ زبان را اجباری می‌کند (`expect(locKeys, equals(enKeys))`). بنابراین چون مطابق محدوده‌ی `BILL-C1a` فقط `fa.dart` و `en.dart` تغییر کرده‌اند، اجرای `.\check.ps1 -SkipPull` تا پیش از انجام `BILL-C1b` (اضافه‌کردن `sub_period_quarterly`/`sub_period_semiannual` و حذف `sub_period_monthly` در ۸ زبان دیگر) روی `test/localization_parity_test.dart` خطا خواهد داد. مطابق محدوده‌ی فاز، به ۸ فایل زبان دیگر و `test/localization_parity_test.dart` دست زده نشد.

## بررسی باقی‌مانده‌ی `monthly` در `lib/` و `test/`
خروجی `grep -rni 'monthly' lib/ test/`:
- **نامرتبط (باقی می‌ماند):** `delay_monthly` در همه‌ی ۱۰ فایل locale (برچسب تاخیر داده‌ی تقویم بازار، غیرمرتبط با اشتراک).
- **مربوط به فاز بعدی (`BILL-C1b`):** `sub_period_monthly` در ۸ فایل `ar.dart`, `ckb.dart`, `de.dart`, `es.dart`, `fr.dart`, `ru.dart`, `tr.dart`, `zh.dart`.
- **در بقیه‌ی `lib/` و `test/` (از جمله `billing_adapter.dart`، `subscription_plans_page.dart`، `fa.dart`، `en.dart`، `cafebazaar_billing_test.dart`، `subscription_tiers_test.dart`):** صفر مورد مرتبط با `monthly` باقی مانده است.

## موارد باز
- برای سبز شدن `test/localization_parity_test.dart` در `.\check.ps1 -SkipPull`، فاز **`BILL-C1b`** (به‌روزرسانی ۸ فایل locale باقی‌مانده و اصلاح کامنت تعداد کلیدها در هدر ۱۰ فایل از `402` به `403`) باید انجام شود.
- پس از تأیید، مالک `.\check.ps1 -SkipPull` را روی Windows اجرا کند.
- فاز بعدی (`BILL-C1b` / `BILL-C2`) شروع نشده و منتظر تأیید مدیر است.
