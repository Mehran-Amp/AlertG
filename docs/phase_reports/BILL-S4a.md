# BILL-S4a — `.prev` و بازیابی خودکار از خرابی

- **وضعیت:** انجام‌شده (در انتظار تأیید مدیر برای شروع BILL-S4b)
- **commit:** این محیط مخزن `.git` ندارد؛ پس از sync/push در مخزن اصلی ثبت شود.
- **سند مرجع:** `docs/BILLING_PREPAID_PHASES.md` بخش ۳ (`BILL-S4a`)؛ به‌دلیل نبود `.git` امکان اجرای `git pull` وجود نداشت.

## فایل‌های تغییرکرده
1. `app/billing_cafebazaar.py`
   - `_parse_valid_store_bytes(raw)`: بررسی معتبر بودن UTF-8، JSON و دیکشنری دارای کلیدهای `entitlements` (dict) و `used_tokens` (dict).
   - `_write_bytes_atomic(target_path, raw)`: نوشتن اتمیک با `<target>.tmp` + `flush` + `os.fsync` + `os.replace`.
   - `_quarantine_corrupt_file(path)`: تغییر نام فایل خراب به `<path>.bad.<epoch>` و در صورت تداخل در همان ثانیه، افزودن پسوند `.1`, `.2`, ... تا هیچ فایل `.bad` قدیمی بازنویسی نشود.
   - `_list_backup_candidates(path)`: ترتیب بازیابی را به صورت `<path>.prev` و سپس جدیدترین فایل‌های `<DATA_DIR>/backups/entitlements-*.json` (مرتب‌شده نزولی بر اساس نام فایل) تولید می‌کند (نسبت به `os.path.dirname(path)` تا هم در سرور و هم با override تستی `ENTITLEMENTS_FILE` درست کار کند).
   - `_save_store_atomic_unlocked(path, data)`: قبل از `os.replace` فایل اصلی، اگر فایل فعلی وجود داشته باشد و JSON معتبر با ساختار فروشگاه باشد، آن را اتمیک به `<path>.prev` کپی می‌کند؛ اگر فایل فعلی خراب باشد `.prev` سالم قبلی بازنویسی نمی‌شود.
   - `_load_store_unlocked(path)`: در صورت خرابی فایل اصلی (خطای خواندن، JSON نامعتبر یا نبود `entitlements`/`used_tokens`) آن را به `<path>.bad.<epoch>` قرنطینه می‌کند، به ترتیب `.prev` و سپس جدیدترین بکاپ‌های روزانه را بررسی می‌کند و اولین مورد معتبر را اتمیک به‌عنوان فایل اصلی بازنویسی کرده و `logger.error("🔴 [Billing] entitlements recovered from <نام فایل>")` ثبت می‌کند. اگر هیچ منبع سالمی نبود، `logger.error` بحرانی ثبت کرده و `_empty_store()` برمی‌گرداند.
2. `tests/test_billing_cafebazaar.py`
   - متد کمکی `_make_store_dict` و ۵ تست اضافه شدند:
     1. `test_s4a_1_corrupt_main_recovers_from_prev_and_keeps_bad_epoch`: اصلی خراب + `.prev` سالم ⇒ پلن برمی‌گردد، فایل اصلی اتمیک بازیابی می‌شود، `.bad.<epoch>` با محتوای اصلی می‌ماند، و لاگ `entitlements recovered from entitlements.json.prev` ثبت می‌شود.
     2. `test_s4a_2_main_and_prev_corrupt_recovers_from_newest_daily_backup`: اصلی و `.prev` خراب + جدیدترین بکاپ (`20261227`) خراب ⇒ از جدیدترین بکاپ سالم (`entitlements-20261226.json`) بازیابی می‌شود و لاگ مربوطه ثبت می‌شود.
     3. `test_s4a_3_all_corrupt_returns_empty_and_logs_error`: همه‌ی منابع خراب ⇒ برگرداندن فروشگاه خالی (`free`) + ثبت `logger.error` بحرانی + قرنطینه‌شدن فایل خراب.
     4. `test_s4a_4_successful_save_creates_and_updates_prev_atomically`: ذخیره‌ی اول فایل اصلی را می‌سازد (بدون `.prev` چون قبلاً فایلی نبوده)، ذخیره‌ی دوم `.prev` را اتمیک از نسخه‌ی اول می‌سازد (بدون باقی ماندن `.tmp`)، و خراب‌شدن فایل اصلی باعث بازنویسی `.prev` سالم نمی‌شود.
     5. `test_s4a_5_quarantine_never_overwrites_existing_bad_file`: دو خرابی پشت‌سرهم در همان ثانیه ⇒ هر دو فایل `.bad.*` با محتوای جداگانه حفظ می‌شوند.
3. `docs/phase_reports/BILL-S4a.md` (این گزارش)

هیچ فایل یا سند دیگری تغییر، جابه‌جا یا حذف نشد.

## بررسی پذیرش و خروجی تست
- بررسی نحو پایتون: `python3 -m py_compile app/billing_cafebazaar.py tests/test_billing_cafebazaar.py` → `PY_COMPILE_OK`.
- `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests` در این محیط خطا داد چون ماژول `pytest` نصب نیست (`/usr/bin/python3: No module named pytest`).
- تست‌های واحد با `IRAN_BOURSE_ENABLED=0 python3 -m unittest tests/test_billing_cafebazaar.py -v` اجرا شدند (بدون هیچ `ResourceWarning`):

```text
test_all_six_consumable_skus_grant_expected_durations (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_all_six_consumable_skus_grant_expected_durations) ... ok
test_canceled_consumable_rejected (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_canceled_consumable_rejected) ... ok
test_consumable_idempotency_and_should_consume (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_consumable_idempotency_and_should_consume) ... ok
test_invalid_sku_and_store_rejected (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_invalid_sku_and_store_rejected) ... ok
test_load_config_from_env_defaults_to_consumable (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_load_config_from_env_defaults_to_consumable) ... ok
test_monthly_skus_rejected_400_invalid_sku (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_monthly_skus_rejected_400_invalid_sku) ... ok
test_rate_limit_blocks_excess_calls (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_rate_limit_blocks_excess_calls) ... ok
test_replay_across_accounts_rejected_409 (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_replay_across_accounts_rejected_409) ... ok
test_s3_1_no_plan_starts_plus_90_days_from_now (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_s3_1_no_plan_starts_plus_90_days_from_now) ... ok
test_s3_2_active_plus_renewal_extends_from_existing_expiry (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_s3_2_active_plus_renewal_extends_from_existing_expiry) ... ok
test_s3_3_active_plus_upgrade_to_premium_replaces_10_days (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_s3_3_active_plus_upgrade_to_premium_replaces_10_days) ... ok
test_s3_4_active_premium_downgrade_rejected_409_no_http_no_write (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_s3_4_active_premium_downgrade_rejected_409_no_http_no_write) ... ok
test_s3_4b_downgrade_race_under_lock_rejected_409 (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_s3_4b_downgrade_race_under_lock_rejected_409) ... ok
test_s3_5_expired_plus_renewal_starts_from_now (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_s3_5_expired_plus_renewal_starts_from_now) ... ok
test_s3_6_replay_after_upgrade_same_and_other_account (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_s3_6_replay_after_upgrade_same_and_other_account) ... ok
test_s4a_1_corrupt_main_recovers_from_prev_and_keeps_bad_epoch (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_s4a_1_corrupt_main_recovers_from_prev_and_keeps_bad_epoch) ... ok
test_s4a_2_main_and_prev_corrupt_recovers_from_newest_daily_backup (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_s4a_2_main_and_prev_corrupt_recovers_from_newest_daily_backup) ... ok
test_s4a_3_all_corrupt_returns_empty_and_logs_error (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_s4a_3_all_corrupt_returns_empty_and_logs_error) ... ok
test_s4a_4_successful_save_creates_and_updates_prev_atomically (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_s4a_4_successful_save_creates_and_updates_prev_atomically) ... ok
test_s4a_5_quarantine_never_overwrites_existing_bad_file (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_s4a_5_quarantine_never_overwrites_existing_bad_file) ... ok
test_server_product_type_overrides_client_and_warns_without_token (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_server_product_type_overrides_client_and_warns_without_token) ... ok
test_transient_store_error_returns_503_and_preserves_entitlement (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_transient_store_error_returns_503_and_preserves_entitlement) ... ok
test_unconfigured_server_fails_safe_503 (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_unconfigured_server_fails_safe_503) ... ok
test_valid_subscription_persists_hashed_token_and_caches_oauth (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_valid_subscription_persists_hashed_token_and_caches_oauth) ... ok
test_authenticated_entitlement_defaults_free (tests.test_billing_cafebazaar.TestBillingRouterHTTP.test_authenticated_entitlement_defaults_free) ... skipped 'fastapi not installed in this environment'
test_unauthenticated_request_rejected_401 (tests.test_billing_cafebazaar.TestBillingRouterHTTP.test_unauthenticated_request_rejected_401) ... skipped 'fastapi not installed in this environment'
----------------------------------------------------------------------
Ran 26 tests in 0.049s

OK (skipped=2)
```

## موارد باز
- اجرای کامل `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests` در محیط دارای `pytest` و `fastapi` و ثبت commit در مخزن اصلی لازم است.
- فاز بعدی (`BILL-S4b`) شروع نشده و منتظر تأیید مدیر است.
