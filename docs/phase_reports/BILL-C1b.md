# BILL-C1b — ترجمه‌ی دوره‌های پیش‌پرداخت در ۸ زبان دیگر

- **وضعیت:** انجام‌شده (در انتظار نتیجه‌ی اجرای `.\check.ps1 -SkipPull` توسط مالک و تأیید مدیر برای `BILL-C2`)
- **commit:** این محیط مخزن `.git` ندارد؛ پس از sync/push در مخزن اصلی ثبت شود.
- **سند مرجع:** `docs/BILLING_PREPAID_PHASES.md` بخش ۴ (`BILL-C1b`).

## فایل‌های تغییرکرده (لیست کامل)
1. `lib/core/localization/locales/ar.dart`
2. `lib/core/localization/locales/ckb.dart`
3. `lib/core/localization/locales/de.dart`
4. `lib/core/localization/locales/es.dart`
5. `lib/core/localization/locales/fr.dart`
6. `lib/core/localization/locales/ru.dart`
7. `lib/core/localization/locales/tr.dart`
8. `lib/core/localization/locales/zh.dart`
9. `docs/phase_reports/BILL-C1b.md` (این گزارش)

هیچ فایل دیگری (از جمله `fa.dart`، `en.dart`، تست‌ها و فایل‌های PR-gated) تغییر، جابه‌جا یا حذف نشد.

## جدول تغییرات کلیدها (در هر ۸ فایل `sub_period_monthly` حذف شد)

| زبان | `sub_period_quarterly` | طول | `sub_period_semiannual` | طول | `sub_period_yearly` (موجود) |
|---|---|---|---|---|---|
| `ar` | `3 أشهر` | 6 | `6 أشهر` | 6 | `سنوي` |
| `ckb` | `3 مانگ` | 6 | `6 مانگ` | 6 | `ساڵانە` |
| `de` | `3 Monate` | 8 | `6 Monate` | 8 | `Jährlich` |
| `es` | `3 meses` | 7 | `6 meses` | 7 | `Anual` |
| `fr` | `3 mois` | 6 | `6 mois` | 6 | `Annuel` |
| `ru` | `3 мес.` | 6 | `6 мес.` | 6 | `Год` |
| `tr` | `3 Ay` | 4 | `6 Ay` | 4 | `Yıllık` |
| `zh` | `3个月` | 3 | `6个月` | 3 | `按年` |

(برای مقایسه: `fa` و `en` از فاز `BILL-C1a` دارای `'۳ ماهه'`/`'۶ ماهه'` و `'3 Months'`/`'6 Months'` هستند.)

## بررسی ایستای انجام‌شده در این محیط
- در این محیط `flutter`، `dart` و `powershell`/`pwsh` نصب نیستند، اما اسکریپت بررسی ایستای پایتون روی هر ۱۰ فایل locale اجرا شد:
  - `ALL_10_LOCALES_100%_PARITY_OK` — هر ۱۰ زبان دقیقاً `706` کلید هم‌تراز دارند (توازن کلید و placeholder ۱۰۰٪، بدون مقدار خالی، بدون `sub_period_monthly`).
  - طول همه‌ی ترجمه‌های جدید بین ۳ تا ۸ نویسه است.
- بررسی `grep -rni 'monthly' lib/ test/`: تنها مورد باقی‌مانده در کل `lib/` و `test/` کلید نامرتبط `delay_monthly` در ۱۰ فایل locale است (صفر مورد مرتبط با اشتراک).

## موارد باز / تست‌های مورد نیاز از مالک
- **روی ویندوز (مخزن اپ):**
  1. `flutter pub get` (اگر هنوز برای `flutter_poolakey` اجرا نشده)
  2. `powershell -ExecutionPolicy Bypass -File .\check.ps1 -SkipPull` (شامل `test/localization_parity_test.dart`, `test/cafebazaar_billing_test.dart`, `test/subscription_tiers_test.dart`, analyze و چک‌های هویت/برند/اسرار)
- **روی سرور `server360` (اختیاری برای بستن پرونده‌ی فازهای سرور S1–S4b):**
  - `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests`
- فاز بعدی (`BILL-C2`) شروع نشده و منتظر تأیید مدیر است.
