# BILL-S1 — کاتالوگ SKU (۶ طرح پیش‌پرداخت)

- **وضعیت:** انجام‌شده (در انتظار تأیید مدیر برای شروع BILL-S2)
- **commit:** این محیط مخزن `.git` ندارد؛ پس از sync/push در مخزن اصلی ثبت شود.

## مقایسه‌ی اولیه با فایل‌های پیوست
قبل از اعمال هر تغییری، فایل‌های workspace با پیوست‌های ارسالی با `diff -u --strip-trailing-cr` مقایسه شدند:
- `app/billing_cafebazaar.py` ↔ `billing_cafebazaar_757f82b3.py`: **محتوای کد یکسان** (تنها تفاوت: نبود newline انتهای فایل در نسخه پیوست).
- `tests/test_billing_cafebazaar.py` ↔ `test_billing_cafebazaar_b4056e26.py`: **محتوای کد یکسان** (تنها تفاوت: نبود newline انتهای فایل در نسخه پیوست).

## فایل‌های تغییرکرده
1. `app/billing_cafebazaar.py`
   - `SKU_CATALOG` با ۶ SKU جدید جایگزین شد (`period`: `quarterly` / `semiannual` / `yearly`) و SKUهای `*_monthly` حذف شدند:
     - `anipricealert_plus_quarterly` (`plus`, `90` روز)
     - `anipricealert_plus_semiannual` (`plus`, `180` روز)
     - `anipricealert_plus_yearly` (`plus`, `365` روز)
     - `anipricealert_premium_quarterly` (`premium`, `90` روز)
     - `anipricealert_premium_semiannual` (`premium`, `180` روز)
     - `anipricealert_premium_yearly` (`premium`, `365` روز)
   - ثابت `TIER_RANK: Dict[str, int] = {"free": 0, "plus": 1, "premium": 2}` اضافه شد.
2. `tests/test_billing_cafebazaar.py`
   - همه‌ی تست‌های قبلی از SKUهای `*_monthly` به `*_quarterly` منتقل شدند و مدت‌های مربوطه از `30`/`31` روز به `90`/`91` روز به‌روزرسانی شد.
   - تست `test_all_six_consumable_skus_grant_expected_durations` اضافه شد (بررسی `TIER_RANK`، تعداد ۶ SKU، فیلد `period`، `tier`، `expires_at` دقیق برای ۹۰/۱۸۰/۳۶۵ روز و `should_consume=True`).
   - تست `test_monthly_skus_rejected_400_invalid_sku` اضافه شد (بررسی رد شدن `anipricealert_plus_monthly` و `anipricealert_premium_monthly` با `400 invalid_sku`).
3. `docs/phase_reports/BILL-S1.md` (این گزارش)

هیچ فایل کد دیگری تغییر داده نشد.

## بررسی پذیرش
1. هر ۶ SKU در خرید Consumable مدت درست (`90` / `180` / `365` روز) می‌دهند: **پاس شد** (`test_all_six_consumable_skus_grant_expected_durations`).
2. `anipricealert_plus_monthly` (و `anipricealert_premium_monthly`) اکنون `400 invalid_sku` می‌دهد: **پاس شد** (`test_monthly_skus_rejected_400_invalid_sku`).
3. اجرای `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests`:
   - در این محیط ماژول‌های `pytest` و `fastapi` نصب نیستند (`/usr/bin/python3: No module named pytest`).
   - تست‌های واحد با `python3 -m unittest tests/test_billing_cafebazaar.py -v` اجرا شدند:

```text
test_all_six_consumable_skus_grant_expected_durations (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_all_six_consumable_skus_grant_expected_durations) ... ok
test_canceled_consumable_rejected (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_canceled_consumable_rejected) ... ok
test_consumable_idempotency_and_should_consume (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_consumable_idempotency_and_should_consume) ... ok
test_invalid_sku_and_store_rejected (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_invalid_sku_and_store_rejected) ... ok
test_monthly_skus_rejected_400_invalid_sku (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_monthly_skus_rejected_400_invalid_sku) ... ok
test_rate_limit_blocks_excess_calls (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_rate_limit_blocks_excess_calls) ... ok
test_replay_across_accounts_rejected_409 (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_replay_across_accounts_rejected_409) ... ok
test_transient_store_error_returns_503_and_preserves_entitlement (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_transient_store_error_returns_503_and_preserves_entitlement) ... ok
test_unconfigured_server_fails_safe_503 (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_unconfigured_server_fails_safe_503) ... ok
test_valid_subscription_persists_hashed_token_and_caches_oauth (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_valid_subscription_persists_hashed_token_and_caches_oauth) ... ok
test_authenticated_entitlement_defaults_free (tests.test_billing_cafebazaar.TestBillingRouterHTTP.test_authenticated_entitlement_defaults_free) ... skipped 'fastapi not installed in this environment'
test_unauthenticated_request_rejected_401 (tests.test_billing_cafebazaar.TestBillingRouterHTTP.test_unauthenticated_request_rejected_401) ... skipped 'fastapi not installed in this environment'
----------------------------------------------------------------------
Ran 12 tests in 0.017s

OK (skipped=2)
```

## موارد باز
- اجرای کامل `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests` در محیط سرور/محلی دارای `pytest` و `fastapi` لازم است.
- فاز بعدی (`BILL-S2`) شروع نشده و منتظر تأیید مدیر است.
