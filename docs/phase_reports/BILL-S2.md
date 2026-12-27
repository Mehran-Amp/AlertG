# BILL-S2 — قفل نوع محصول روی سمت سرور (پیش‌فرض `consumable`)

- **وضعیت:** انجام‌شده (در انتظار تأیید مدیر برای شروع BILL-S3)
- **commit:** این محیط مخزن `.git` ندارد؛ پس از sync/push در مخزن اصلی ثبت شود.
- **نکته‌ی سند مرجع:** فایل `docs/BILLING_PREPAID_PHASES.md` در این محیط روی دیسک موجود نیست و به‌دلیل نبود `.git` امکان `git pull` از `main` وجود نداشت؛ تغییرات دقیقاً مطابق مشخصات `BILL-S2` در پیام کاربر و نسخه‌ی پیوست‌شده‌ی قبلی اجرا شد.

## فایل‌های تغییرکرده
1. `app/billing_cafebazaar.py`
   - در `load_config_from_env()`: مقدار پیش‌فرض `CAFEBAZAAR_PRODUCT_TYPE` از `"subscription"` به `"consumable"` تغییر کرد. مقدار خالی، دارای فاصله یا نامعتبر نیز به `"consumable"` برمی‌گردد؛ مقادیر معتبر صریح (`"subscription"` و `"consumable"`) همچنان حفظ می‌شوند.
   - در `validate_verify_inputs()`: برای انتخاب `product_type` فقط `default_product_type` (یعنی `cfg.product_type` سرور) استفاده می‌شود و مقدار نامعتبر/خالی آن به `"consumable"` برمی‌گردد.
   - اگر کلاینت `product_type` غیرخالی و متفاوت از مقدار سرور بفرستد، مقدار ارسالی برای جلوگیری از log injection پاک‌سازی می‌شود (فقط کاراکترهای مجاز `[a-zA-Z0-9_-]`، حداکثر ۳۲ کاراکتر، یا `"<invalid>"`) و فقط یک `logger.warning` **بدون `purchase_token`** ثبت می‌شود؛ رفتار و مسیر endpoint تغییر نمی‌کند.
   - مسیر کد `subscription` (و endpoint `/api/applications/<pkg>/subscriptions/<sku>/purchases/<tok>`) دست‌نخورده باقی ماند.
2. `tests/test_billing_cafebazaar.py`
   - `self.cfg_consumable` به `setUp` اضافه شد.
   - `test_load_config_from_env_defaults_to_consumable`: بررسی پیش‌فرض `"consumable"` برای env حذف‌شده، خالی، فاصله، مقدار نامعتبر و `"monthly"`، و حفظ مقادیر صریح `"subscription"` و `"consumable"`.
   - `test_server_product_type_overrides_client_and_warns_without_token`:
     1. کلاینت `"subscription"` و `cfg` سرور `"consumable"` ⇒ فراخوانی URL مصرفی `/api/validate/.../inapp/...`، هشدار ثبت می‌شود و توکن خام در لاگ نیست.
     2. کلاینت `"consumable"` و `cfg` سرور `"subscription"` ⇒ فراخوانی URL اشتراکی `/api/applications/.../subscriptions/...`، هشدار ثبت می‌شود و توکن خام در لاگ نیست.
     3. کلاینت مقدار نامعتبر `"bogus\ntype"` و `cfg` سرور `"consumable"` ⇒ هشدار پاک‌سازی‌شده ثبت می‌شود، توکن خام در لاگ نیست و URL مصرفی صدا زده می‌شود.
   - `test_canceled_consumable_rejected`: به جای تکیه بر `product_type="consumable"` کلاینت، `cfg=self.cfg_consumable` را صریح ارسال می‌کند.
3. `docs/phase_reports/BILL-S2.md` (این گزارش)

هیچ فایل دیگری (به‌ویژه هیچ سندی) حذف، جابه‌جا یا ویرایش نشد.

## بررسی پذیرش
1. پیش‌فرض `load_config_from_env()` روی `"consumable"` (حتی برای env خالی یا نامعتبر): **پاس شد** (`test_load_config_from_env_defaults_to_consumable`).
2. انتخاب endpoint فقط از روی `cfg.product_type`، ثبت `logger.warning` بدون توکن هنگام ارسال مقدار متفاوت از کلاینت، و حفظ مسیر `subscription`: **پاس شد** (`test_server_product_type_overrides_client_and_warns_without_token`).
3. بررسی عدم نشت `purchase_token` در لاگ‌ها: با `grep` تأیید شد هیچ فراخوانی `logger.*` شامل توکن خام نیست.
4. کامپایل نحو پایتون: `python3 -m py_compile app/billing_cafebazaar.py tests/test_billing_cafebazaar.py` → `PY_COMPILE_OK`.
5. اجرای تست‌ها:
   - `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests` در این محیط خطا داد چون ماژول `pytest` نصب نیست (`/usr/bin/python3: No module named pytest`).
   - تست‌های واحد با `IRAN_BOURSE_ENABLED=0 python3 -m unittest tests/test_billing_cafebazaar.py -v` اجرا شدند:

```text
test_all_six_consumable_skus_grant_expected_durations (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_all_six_consumable_skus_grant_expected_durations) ... ok
test_canceled_consumable_rejected (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_canceled_consumable_rejected) ... ok
test_consumable_idempotency_and_should_consume (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_consumable_idempotency_and_should_consume) ... ok
test_invalid_sku_and_store_rejected (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_invalid_sku_and_store_rejected) ... ok
test_load_config_from_env_defaults_to_consumable (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_load_config_from_env_defaults_to_consumable) ... ok
test_monthly_skus_rejected_400_invalid_sku (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_monthly_skus_rejected_400_invalid_sku) ... ok
test_rate_limit_blocks_excess_calls (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_rate_limit_blocks_excess_calls) ... ok
test_replay_across_accounts_rejected_409 (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_replay_across_accounts_rejected_409) ... ok
test_server_product_type_overrides_client_and_warns_without_token (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_server_product_type_overrides_client_and_warns_without_token) ... ok
test_transient_store_error_returns_503_and_preserves_entitlement (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_transient_store_error_returns_503_and_preserves_entitlement) ... ok
test_unconfigured_server_fails_safe_503 (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_unconfigured_server_fails_safe_503) ... ok
test_valid_subscription_persists_hashed_token_and_caches_oauth (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_valid_subscription_persists_hashed_token_and_caches_oauth) ... ok
test_authenticated_entitlement_defaults_free (tests.test_billing_cafebazaar.TestBillingRouterHTTP.test_authenticated_entitlement_defaults_free) ... skipped 'fastapi not installed in this environment'
test_unauthenticated_request_rejected_401 (tests.test_billing_cafebazaar.TestBillingRouterHTTP.test_unauthenticated_request_rejected_401) ... skipped 'fastapi not installed in this environment'
----------------------------------------------------------------------
Ran 14 tests in 0.035s

OK (skipped=2)
```

## موارد باز
- اجرای کامل `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests` در محیط سرور/محلی دارای `pytest` و `fastapi` و ثبت commit در مخزن اصلی لازم است.
- فاز بعدی (`BILL-S3`) شروع نشده و منتظر تأیید مدیر است.
