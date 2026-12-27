# BILL-S4b — اسکریپت بکاپ روزانه‌ی `entitlements.json`

- **وضعیت:** انجام‌شده (در انتظار تأیید مدیر برای فازهای اپ / `BILL-C1a`)
- **commit:** این محیط مخزن `.git` ندارد؛ پس از sync/push در مخزن اصلی ثبت شود.
- **سند مرجع:** `docs/BILLING_PREPAID_PHASES.md` بخش ۳ (`BILL-S4b`)؛ به‌دلیل نبود `.git` امکان اجرای `git pull` وجود نداشت.
- **cron:** نصب **نشده** (مطابق سند، مدیر روی `server360` اضافه می‌کند).

## فایل‌های جدید (لیست کامل فایل‌های تغییرکرده)
1. `scripts/backup_entitlements.py`
   - فقط با کتابخانه‌ی استاندارد پایتون (`argparse`, `json`, `os`, `re`, `sys`, `datetime`, `typing`).
   - مسیر فایل را دقیقاً مطابق `_get_entitlements_path()` در `app/billing_cafebazaar.py` از `os.getenv("DATA_DIR", ".")` پیدا می‌کند (`entitlements.json` وقتی `DATA_DIR == "."`، در غیر این صورت `<DATA_DIR>/entitlements.json`).
   - قبل از هر نوشتن یا ساخت پوشه، فایل مبدأ را بررسی می‌کند: در صورت نبود فایل، خطای خواندن، UTF-8/JSON نامعتبر، نبود ریشه‌ی `dict` یا نبود کلیدهای `entitlements` (dict) و `used_tokens` (dict) با کد خروج `1` و یک خط پیام روشن در `stderr` متوقف می‌شود و بکاپ نمی‌گیرد.
   - نوشتن اتمیک با `<target>.tmp` (`os.open` با مد اولیه `0o600` + `flush` + `os.fsync` + `os.chmod(..., 0o600)` + `os.replace`) در مسیر `<DATA_DIR>/backups/entitlements-YYYYMMDD.json` (مطابق الگوی `entitlements-*.json` مورد نیاز `BILL-S4a`).
   - چرخش خودکار: دقیقاً ۱۴ فایل روزانه‌ی آخر (`^entitlements-\d{8}\.json$`) نگه داشته می‌شوند و قدیمی‌ترها حذف می‌شوند (فایل‌های دستی غیرمطابق با الگو حذف نمی‌شوند).
   - گزینه‌ی `--dry-run`: مبدأ را اعتبارسنجی می‌کند و فقط یک خط گزارش می‌دهد بدون اینکه پوشه/فایلی بسازد یا فایلی حذف کند.
   - خروجی همیشه دقیقاً یک خط است.
2. `tests/test_backup_entitlements.py`
   - `test_creates_atomic_chmod_600_backup_with_expected_name_and_one_line_output`: ساخت بکاپ `entitlements-YYYYMMDD.json` با مجوز `0o600`، بدون `.tmp` باقی‌مانده، محتوای یکسان و خروجی تک‌خطی.
   - `test_rotation_keeps_newest_14_files_and_deletes_older`: بذر ۱۶ فایل قبلی + ۱ فایل دستی؛ نگه‌داشتن ۱۴ فایل جدیدتر (`20261214` تا `20261227`)، حذف ۳ فایل قدیمی‌تر و دست‌نخورده ماندن فایل دستی.
   - `test_rejects_missing_or_corrupt_source_without_creating_backup`: رد فایل ناموجود و ۵ ورودی خراب (`{not json`, `[]`, `null`, نبود `entitlements`، نبود `used_tokens`) با کد خروج ≠ ۰ بدون ساخت `backups/`.
   - `test_dry_run_writes_and_deletes_nothing`: تست هم API و هم اجرای CLI با `DATA_DIR` و `--dry-run` بدون ساخت فایل یا حذف بکاپ‌های قدیمی.
   - `test_integration_load_store_unlocked_recovers_from_script_backup`: ساخت بکاپ با `backup_entitlements.py`، خراب‌کردن فایل اصلی (بدون `.prev`)، و اثبات بازیابی کامل توسط `billing._load_store_unlocked` همراه با ثبت لاگ بازیابی و قرنطینه‌شدن فایل خراب به `.bad.<epoch>`.
3. `docs/phase_reports/BILL-S4b.md` (این گزارش)

هیچ فایل دیگری تغییر، جابه‌جا یا حذف نشد و cron نصب نشد.

## بررسی پذیرش و خروجی تست
- بررسی نحو پایتون: `python3 -m py_compile scripts/backup_entitlements.py tests/test_backup_entitlements.py` → `PY_COMPILE_OK`.
- `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests` در این محیط خطا داد چون ماژول `pytest` نصب نیست (`/usr/bin/python3: No module named pytest`).
- اجرای کامل تست‌های `backup_entitlements` و `billing_cafebazaar` با `IRAN_BOURSE_ENABLED=0 python3 -m unittest tests/test_backup_entitlements.py tests/test_billing_cafebazaar.py -v`:

```text
test_creates_atomic_chmod_600_backup_with_expected_name_and_one_line_output (tests.test_backup_entitlements.TestBackupEntitlements.test_creates_atomic_chmod_600_backup_with_expected_name_and_one_line_output) ... ok
test_dry_run_writes_and_deletes_nothing (tests.test_backup_entitlements.TestBackupEntitlements.test_dry_run_writes_and_deletes_nothing) ... ok
test_integration_load_store_unlocked_recovers_from_script_backup (tests.test_backup_entitlements.TestBackupEntitlements.test_integration_load_store_unlocked_recovers_from_script_backup) ... ok
test_rejects_missing_or_corrupt_source_without_creating_backup (tests.test_backup_entitlements.TestBackupEntitlements.test_rejects_missing_or_corrupt_source_without_creating_backup) ... ok
test_rotation_keeps_newest_14_files_and_deletes_older (tests.test_backup_entitlements.TestBackupEntitlements.test_rotation_keeps_newest_14_files_and_deletes_older) ... ok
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
Ran 31 tests in 0.165s

OK (skipped=2)
```

## موارد باز
- اجرای کامل `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests` در محیط دارای `pytest` و `fastapi` و ثبت commit در مخزن اصلی لازم است.
- افزودن cron روزانه‌ی `scripts/backup_entitlements.py` روی `server360` بر عهده‌ی مدیر است (در این فاز نصب نشده).
- فاز بعدی (`BILL-C1a`) شروع نشده و منتظر تأیید مدیر است.
