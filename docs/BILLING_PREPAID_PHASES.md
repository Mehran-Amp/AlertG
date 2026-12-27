# پرداخت پیش‌پرداخت (Prepaid) — فازهای برنامه‌نویس

> وضعیت: **تأییدشده توسط مالک (Dec 26)**. این سند جایگزین گزینه‌ی «Subscription» در `docs/CAFEBAZAAR_BILLING_DESIGN.md` است. بعد از اتمام فازها، سند طراحی را مدیر پروژه به‌روز می‌کند (نه برنامه‌نویس).

## ۱. تصمیم‌های نهایی (غیرقابل‌بحث در این فازها)

1. **مدل:** پیش‌پرداخت. کاربر مبلغ کامل را همان لحظه از درگاه کافه‌بازار می‌پردازد و پلن برای مدت خریداری‌شده فعال می‌شود. تمدید خودکار نداریم. محصول در پیشخان از نوع **Consumable (مصرفی)** است.
2. **طرح‌ها (ماهانه حذف شد):** ۶ SKU.

   | SKU | tier | duration_days |
   |---|---|---|
   | `anipricealert_plus_quarterly` | plus | 90 |
   | `anipricealert_plus_semiannual` | plus | 180 |
   | `anipricealert_plus_yearly` | plus | 365 |
   | `anipricealert_premium_quarterly` | premium | 90 |
   | `anipricealert_premium_semiannual` | premium | 180 |
   | `anipricealert_premium_yearly` | premium | 365 |

   SKUهای `*_monthly` باید کامل از سرور و اپ حذف شوند (در پیشخان هرگز ساخته نشده‌اند).
3. **قوانین پلن‌ها** (rank: free=0, plus=1, premium=2؛ «فعال» یعنی tier≠free و `expires_at` > اکنون):

   | وضعیت فعلی کاربر | خرید جدید | نتیجه |
   |---|---|---|
   | بدون پلن فعال | هر SKU | از اکنون شروع می‌شود |
   | همان tier فعال | همان tier | `duration_days` به **انتهای مدت فعلی** اضافه می‌شود |
   | tier پایین‌تر فعال (Plus) | tier بالاتر (Premium) | **ارتقای فوری:** tier جدید، مدت از اکنون، روزهای باقی‌مانده‌ی پلن قبلی **سوخت می‌شود** |
   | tier بالاتر فعال (Premium) | tier پایین‌تر (Plus) | **رد می‌شود:** سرور `409 lower_tier_active`، بدون تماس با کافه‌بازار، بدون نوشتن، بدون consume |

4. **ارتقا فقط با تأیید صریح کاربر:** اپ قبل از باز شدن درگاه پیام «N روز باقی‌مانده‌ی Plus جایگزین می‌شود» را با یک **Checkbox تأیید** نشان می‌دهد؛ تا تیک نخورد دکمه‌ی ادامه غیرفعال است.
5. **نوع محصول را سرور تعیین می‌کند** (`CAFEBAZAAR_PRODUCT_TYPE`، پیش‌فرض `consumable`)، نه فیلد `product_type` درخواست کلاینت.
6. **امنیت ثابت:** `purchase_token` هرگز در لاگ، تست‌های واقعی، گزارش یا git نباید بیاید (فقط مقدار ساختگی در تست). فایل‌های PR-gated (`server.py`, `app/config.py`, `pubspec.yaml`, gradle, manifest, …) دست نمی‌خورند؛ اگر لازم شد به‌صورت `docs/patches/*.diff` تحویل بدهید.

## ۲. روش کار

- فازها **به‌ترتیب** و **یکی‌یکی** انجام می‌شوند. بعد از هر فاز: گزارش `docs/phase_reports/<ID>.md` (commit، فایل‌های تغییرکرده، خروجی تست، موارد باز) و منتظر تأیید مدیر.
- سرور: `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests` سبز. اپ: `.\check.ps1 -SkipPull` سبز (شامل brand/identity/secrets).
- هر فاز فقط همان فایل‌هایی را که ذکر شده تغییر می‌دهد. اگر چیز دیگری لازم شد، قبل از تغییر گزارش بدهید.

---

## ۳. فازهای سرور

### BILL-S1 — کاتالوگ SKU (۶ طرح)
**فایل‌ها:** `app/billing_cafebazaar.py`, `tests/test_billing_cafebazaar.py`
- `SKU_CATALOG` را با ۶ SKU جدول بالا جایگزین کنید (فیلد `period`: `quarterly|semiannual|yearly`).
- ثابت `TIER_RANK = {"free": 0, "plus": 1, "premium": 2}` اضافه کنید (در S3 استفاده می‌شود).
- تست‌ها را به SKUهای جدید ببرید.
**پذیرش:** (۱) هر ۶ SKU با خرید Consumable مدت درست (۹۰/۱۸۰/۳۶۵ روز) می‌دهد؛ (۲) `anipricealert_plus_monthly` اکنون `400 invalid_sku` است؛ (۳) pytest سبز.

### BILL-S2 — نوع محصول از تنظیم سرور
**فایل‌ها:** `app/billing_cafebazaar.py`, `tests/test_billing_cafebazaar.py`
- پیش‌فرض `load_config_from_env().product_type` از `subscription` به **`consumable`** تغییر کند (env نامعتبر یا خالی ⇒ `consumable`).
- `validate_verify_inputs` و `verify_and_record_purchase` برای انتخاب endpoint **فقط** `cfg.product_type` را به‌کار ببرند. اگر `product_type` کلاینت فرق داشت: فقط یک `logger.warning` بدون توکن؛ رفتار عوض نشود.
- مسیر `subscription` در کد حفظ شود (برای تست و آینده)، ولی با `cfg` صریح.
**پذیرش:** کلاینت `subscription` بفرستد و cfg `consumable` باشد ⇒ URL مصرفی (`/api/validate/.../inapp/...`) صدا زده می‌شود، و برعکس؛ pytest سبز.

### BILL-S3 — قوانین پلن‌ها (تمدید / ارتقا / رد تنزل)
**فایل‌ها:** `app/billing_cafebazaar.py`, `tests/test_billing_cafebazaar.py`
- بعد از بررسی replay/idempotency و **قبل** از تماس بیرونی: entitlement فعلی را بخوانید. اگر فعال است و `TIER_RANK[new] < TIER_RANK[current]` ⇒ `BillingError(409, "lower_tier_active", ...)` بدون نوشتن/بدون store. همین بررسی باید **زیر قفل و با داده‌ی تازه** پیش از نوشتن هم تکرار شود (race).
- محاسبه‌ی مدت (Consumable): `base = existing_expires` فقط وقتی **همان tier** و فعال است؛ در همه‌ی حالت‌های دیگر `base = now`.
- `VerificationResult.to_dict()` فیلدهای جدید و additive: `previous_tier` (str یا null) و `replaced_days` (int؛ تعداد روز سوخته‌شده در ارتقا، وگرنه 0). کلاینت‌های قدیمی نباید بشکنند.
**پذیرش (تست جدول):**
1. بدون پلن ⇒ Plus 90 روز از اکنون.
2. Plus فعال (۱۰ روز مانده) + Plus ⇒ انقضا = انقضای قبلی + مدت SKU.
3. Plus فعال (۱۰ روز مانده) + Premium ⇒ tier=premium، انقضا = اکنون + مدت SKU، `previous_tier="plus"`, `replaced_days=10`.
4. Premium فعال + Plus ⇒ 409 `lower_tier_active`؛ فایل entitlements تغییر نکرده؛ `get_entitlement` همان premium؛ هیچ `used_tokens` جدیدی ثبت نشده؛ تماس HTTP به کافه‌بازار صفر.
5. Plus منقضی + Plus ⇒ از اکنون.
6. replay همان توکن (همان حساب) بعد از ارتقا ⇒ `already_processed`، بدون تغییر مدت. حساب دیگر ⇒ 409 `token_already_used`.

### BILL-S4a — `.prev` و بازیابی خودکار از خرابی
**فایل‌ها:** `app/billing_cafebazaar.py`, `tests/test_billing_cafebazaar.py`
- `_save_store_atomic_unlocked`: قبل از `os.replace`، اگر فایل فعلی وجود دارد و JSON معتبر است، آن را اتمیک (tmp+replace) به `<path>.prev` کپی کنید.
- `_load_store_unlocked` در حالت خرابی: فایل خراب را به `<path>.bad.<epoch>` تغییر نام دهید (روی `.bad` قدیمی بازنویسی نشود) و **به‌ترتیب** `<path>.prev` سپس جدیدترین `<DATA_DIR>/backups/entitlements-*.json` را امتحان کنید. اگر دیکشنری معتبر با کلیدهای `entitlements` و `used_tokens` بود: همان را (اتمیک) به‌عنوان فایل اصلی بنویسید و `logger.error("🔴 [Billing] entitlements recovered from <نام فایل>")`. اگر چیزی نبود: `logger.error` بلند و شروع از خالی (رفتار فعلی).
**پذیرش:** (۱) اصلی خراب + `.prev` سالم ⇒ پلن کاربران برمی‌گردد و `.bad.<epoch>` می‌ماند؛ (۲) هر دو خراب + بکاپ روزانه سالم ⇒ از بکاپ؛ (۳) همه خراب ⇒ خالی + لاگ خطا؛ (۴) هر ذخیره‌ی موفق `.prev` می‌سازد؛ (۵) pytest سبز.

### BILL-S4b — اسکریپت بکاپ روزانه
**فایل‌ها:** `scripts/backup_entitlements.py` (جدید), `tests/test_backup_entitlements.py` (جدید)
- فقط کتابخانه‌ی استاندارد. مسیر فایل را مثل `_get_entitlements_path()` پیدا کند. اگر فایل نبود یا JSON معتبر نبود ⇒ خروج با کد ≠ 0 و پیام روشن (بکاپ از فایل خراب نگیرد).
- کپی به `<DATA_DIR>/backups/entitlements-YYYYMMDD.json` (اتمیک، `chmod 600`)، نگه‌داشتن **۱۴ فایل آخر**، حذف قدیمی‌تر. آپشن `--dry-run`. خروجی یک خط.
- **cron را برنامه‌نویس نصب نمی‌کند**؛ مدیر روی server360 اضافه می‌کند.
**پذیرش:** تست با دایرکتوری موقت: ساخت بکاپ، چرخش ۱۴ تایی، رد فایل خراب، `--dry-run` بدون نوشتن.

---

## ۴. فازهای اپ (Flutter)

### BILL-C1a — کاتالوگ جدید در اپ
**فایل‌ها:** `lib/features/subscription/services/billing_adapter.dart`, `lib/features/subscription/pages/subscription_plans_page.dart`, `lib/core/localization/locales/fa.dart`, `en.dart`, و تست‌های `test/cafebazaar_billing_test.dart`, `test/subscription_tiers_test.dart` (و هر تست دیگری که به `monthly` اشاره می‌کند)
- `enum BillingPeriod { quarterly, semiannual, yearly }`؛ ۶ ثابت SKU مطابق جدول؛ `canonicalCatalog` با ۶ مورد؛ `forSelection` همان‌طور. یک getter `durationDays` (90/180/365) اضافه کنید.
- صفحه‌ی پلن‌ها: پیش‌فرض `_selectedPeriod = BillingPeriod.quarterly`؛ سوئیچ دوره‌ها ۳ بخشی شود (Keyها: `sub_period_quarterly_btn`, `sub_period_semiannual_btn`, `sub_period_yearly_btn`). کلیدهای متن `sub_period_quarterly` / `sub_period_semiannual` را (حداقل) در fa و en اضافه کنید و `sub_period_monthly` را حذف کنید.
- بررسی کنید `AppStrings.get` برای زبان‌های بدون کلید چه می‌کند؛ نتیجه را در گزارش بنویسید.
**پذیرش:** `.\check.ps1 -SkipPull` سبز؛ هیچ ارجاعی به `monthly` یا `*_monthly` در `lib/`, `test/`, `app/`, `tests/` باقی نماند (`rg -i "monthly"` فقط موارد غیرمرتبط مثل متن‌های راهنما).

### BILL-C1b — ترجمه‌ی بقیه‌ی زبان‌ها
**فایل‌ها:** ۸ فایل locale دیگر (`ar, ckb, de, es, fr, ru, tr, zh`) + تست توازن کلیدها در صورت وجود
- دو کلید جدید `sub_period_quarterly` و `sub_period_semiannual` (و کلیدهای فاز C2 بعد از آن) را در همه‌ی زبان‌ها اضافه کنید؛ حذف `sub_period_monthly` در همه.
**پذیرش:** `check.ps1` سبز؛ اگر تست توازن کلید وجود دارد سبز است.

### BILL-C2 — تأیید ارتقا و جلوگیری از تنزل
**فایل‌ها:** `lib/features/subscription/pages/subscription_plans_page.dart`, `lib/features/subscription/services/billing_verification_client.dart`, `lib/core/localization/locales/fa.dart`, `en.dart`, تست ویجت جدید `test/subscription_upgrade_confirm_test.dart`
- در `_handlePurchase`، **قبل** از هر تماس با `_adapter.purchase`: tier و انقضای فعلی را از `SettingsService` بخوانید.
  - tier انتخابی == tier فعال ⇒ بدون دیالوگ (تمدید).
  - tier انتخابی بالاتر از tier فعال ⇒ دیالوگ: «N روز باقی‌مانده‌ی {tier فعلی} با خرید این طرح جایگزین می‌شود» + **Checkbox** تأیید؛ دکمه‌ی «ادامه» تا تیک‌خوردن غیرفعال؛ «انصراف» ⇒ هیچ تماسی با `purchase` نمی‌شود.
  - tier انتخابی پایین‌تر از tier فعال ⇒ دکمه‌ی خرید آن tier غیرفعال با متن توضیح («تا پایان پلن فعلی امکان خرید پلن پایین‌تر نیست»)؛ بدون تماس با `purchase`.
- `billing_verification_client.dart`: پاسخ `409` با `status: "lower_tier_active"` را به یک وضعیت مشخص (مثلاً `BillingVerifyStatus.lowerTierActive`) نگاشت کنید. پیام snack باید روشن بگوید «خرید اعمال نشد و مصرف نشده؛ با پشتیبانی تماس بگیرید» (چون ممکن است پول کم شده باشد). این حالت فقط در شرایط نادر رخ می‌دهد.
- فیلدهای `previous_tier` و `replaced_days` پاسخ سرور را (اختیاری/nullable) parse کنید؛ نبودنشان نباید خطا بدهد.
**پذیرش (تست ویجت):** (۱) ارتقا: دکمه‌ی ادامه تا تیک غیرفعال؛ بعد از تیک `purchase` صدا زده می‌شود؛ (۲) انصراف ⇒ `purchase` صفر بار؛ (۳) تنزل ⇒ دکمه غیرفعال، `purchase` صفر بار؛ (۴) تمدید همان tier ⇒ بدون دیالوگ؛ (۵) پاسخ 409 ⇒ پیام درست و پلن محلی تغییر نمی‌کند؛ (۶) `check.ps1` سبز؛ هیچ توکنی در لاگ نیست.

(کلیدهای متنی C2 در زبان‌های دیگر با C1b یا یک فاز کوچک جداگانه همراه شوند؛ در گزارش اعلام کنید.)

---

## ۵. کارهای مالک / مدیر (برنامه‌نویس انجام نمی‌دهد)

1. تعیین قیمت ۶ طرح و ساخت ۶ SKU از نوع **Consumable** در پیشخان (شناسه‌ها دقیقاً مطابق جدول). قیمت طرح‌های بلندتر نباید از معادل چندبرابر طرح کوتاه‌تر بیشتر باشد.
2. `.env` سرور: `CAFEBAZAAR_PRODUCT_TYPE=consumable` + اعتبارنامه‌های OAuth کافه‌بازار.
3. بیلد کافه‌بازار: `--dart-define=BAZAAR_PRODUCT_TYPE=consumable` (به‌جای `subscription`).
4. cron روزانه‌ی `scripts/backup_entitlements.py` روی server360 (با diff و تأیید).
5. pull و restart سرور (روتر billing در `main` ثبت شده و روی سرور هنوز نیامده).
6. تست خرید sandbox واقعی با حساب تست کافه‌بازار (اولین تأیید واقعی API)، سپس بازنگری سند طراحی.
