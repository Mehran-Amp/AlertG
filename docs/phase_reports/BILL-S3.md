# BILL-S3 — قوانین پلن‌ها (تمدید / ارتقا / رد تنزل)

- **وضعیت:** انجام‌شده (در انتظار تأیید مدیر برای شروع BILL-S4a)
- **commit:** این محیط مخزن `.git` ندارد؛ پس از sync/push در مخزن اصلی ثبت شود.
- **سند مرجع:** `docs/BILLING_PREPAID_PHASES.md` (روی دیسک موجود بود و بخش‌های ۱، ۲ و ۳ کامل مطالعه شد؛ به‌دلیل نبود `.git` امکان اجرای `git pull` وجود نداشت).

## فایل‌های تغییرکرده
1. `app/billing_cafebazaar.py`
   - فیلدهای جدید و additive به `VerificationResult` و `to_dict()` اضافه شدند: `previous_tier: Optional[str] = None` (در JSON به‌صورت رشته یا `null`) و `replaced_days: int = 0` (تعداد روزهای سوخته‌شده در ارتقا، وگرنه `0`).
   - تابع کمکی `_resolve_active_entitlement(existing_ent, now)` اضافه شد که فقط وقتی `tier != "free"` و `expires_at > now` باشد مقدار `(tier, expires_at)` را برمی‌گرداند.
   - تابع کمکی `_remaining_days(expires_at, now)` اضافه شد تا روزهای باقی‌مانده را بدون خطای ممیز شناور (با سقف صحیح بر حسب میکروثانیه) محاسبه کند (`10` روز دقیق ⇒ `10`).
   - در `verify_and_record_purchase`:
     - **رد تنزل پیش از تماس بیرونی:** بعد از بررسی replay/idempotency و قبل از هر تماس HTTP یا بررسی اعتبارنامه‌ی کافه‌بازار، اگر کاربر پلن فعال دارد و `TIER_RANK[new_tier] < TIER_RANK[active_tier]` ⇒ `BillingError(409, "lower_tier_active", ...)` بدون هیچ نوشتنی و بدون هیچ تماس HTTP.
     - **رد تنزل مجدد زیر قفل (race):** با خواندن داده‌ی تازه از دیسک زیر `_store_lock`، پیش از محاسبه‌ی مدت و نوشتن نهایی، همین شرط دوباره بررسی می‌شود.
     - **محاسبه‌ی مدت (Consumable):** فقط اگر همان tier و فعال باشد (`active_tier == new_tier`)، `active_exp` به‌عنوان `base` به `_parse_consumable_response` داده می‌شود؛ در همه‌ی حالت‌های دیگر (بدون پلن، منقضی، ارتقا) مقدار `None` پاس داده می‌شود تا از `now` شروع شود.
     - **`previous_tier` و `replaced_days`:** در صورت وجود پلن فعال قبلی، `previous_tier = active_tier` و در ارتقا (`TIER_RANK[new_tier] > TIER_RANK[active_tier]`) مقدار `replaced_days = _remaining_days(active_exp, now)` (وگرنه `0`)؛ در حالت بدون پلن فعال (بدون رکورد، `free` یا منقضی)، `previous_tier = None` و `replaced_days = 0`. این دو فیلد در `used_tokens[token_hash]` نیز ذخیره می‌شوند تا replayهای `already_processed` همان مقدار را برگردانند (با مقدار پیش‌فرض ایمن برای رکوردهای قدیمی).
2. `tests/test_billing_cafebazaar.py`
   - متد کمکی `_seed_entitlement` و ۷ تست برای بخش ۳ (`BILL-S3`) اضافه شدند:
     1. `test_s3_1_no_plan_starts_plus_90_days_from_now`: بدون پلن ⇒ Plus ۹۰ روز از اکنون، `previous_tier=None`، `replaced_days=0`.
     2. `test_s3_2_active_plus_renewal_extends_from_existing_expiry`: Plus فعال (۱۰ روز مانده) + Plus ⇒ انقضا = انقضای قبلی + ۹۰ روز، `previous_tier="plus"`، `replaced_days=0`.
     3. `test_s3_3_active_plus_upgrade_to_premium_replaces_10_days`: Plus فعال (۱۰ روز مانده) + Premium ⇒ `tier="premium"`، انقضا = اکنون + ۹۰ روز، `previous_tier="plus"`، `replaced_days=10`.
     4. `test_s3_4_active_premium_downgrade_rejected_409_no_http_no_write`: Premium فعال + Plus ⇒ `409 lower_tier_active`، فایل `entitlements.json` عیناً بدون تغییر، `get_entitlement` همان `premium`، `used_tokens` خالی، و صفر تماس HTTP (`GET`/`POST`).
     5. `test_s3_4b_downgrade_race_under_lock_rejected_409`: شبیه‌سازی ارتقای هم‌زمان حین تماس HTTP ⇒ بررسی دوم زیر قفل درخواست تنزل را با `409 lower_tier_active` رد می‌کند و `premium` و `used_tokens` دست‌نخورده می‌مانند.
     6. `test_s3_5_expired_plus_renewal_starts_from_now`: Plus منقضی + Plus ⇒ ۹۰ روز از اکنون، `previous_tier=None`، `replaced_days=0`.
     7. `test_s3_6_replay_after_upgrade_same_and_other_account`: replay همان توکن بعد از ارتقا روی همان حساب ⇒ `already_processed` بدون تغییر مدت و بدون تماس HTTP مجدد؛ روی حساب دیگر ⇒ `409 token_already_used` بدون تماس HTTP.
3. `docs/phase_reports/BILL-S3.md` (این گزارش)

هیچ فایل یا سند دیگری تغییر، جابه‌جا یا حذف نشد.

## بررسی پذیرش و خروجی تست
- بررسی نحو پایتون: `python3 -m py_compile app/billing_cafebazaar.py tests/test_billing_cafebazaar.py` → `PY_COMPILE_OK`.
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
test_s3_1_no_plan_starts_plus_90_days_from_now (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_s3_1_no_plan_starts_plus_90_days_from_now) ... ok
test_s3_2_active_plus_renewal_extends_from_existing_expiry (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_s3_2_active_plus_renewal_extends_from_existing_expiry) ... ok
test_s3_3_active_plus_upgrade_to_premium_replaces_10_days (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_s3_3_active_plus_upgrade_to_premium_replaces_10_days) ... ok
test_s3_4_active_premium_downgrade_rejected_409_no_http_no_write (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_s3_4_active_premium_downgrade_rejected_409_no_http_no_write) ... ok
test_s3_4b_downgrade_race_under_lock_rejected_409 (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_s3_4b_downgrade_race_under_lock_rejected_409) ... ok
test_s3_5_expired_plus_renewal_starts_from_now (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_s3_5_expired_plus_renewal_starts_from_now) ... ok
test_s3_6_replay_after_upgrade_same_and_other_account (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_s3_6_replay_after_upgrade_same_and_other_account) ... ok
test_server_product_type_overrides_client_and_warns_without_token (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_server_product_type_overrides_client_and_warns_without_token) ... ok
test_transient_store_error_returns_503_and_preserves_entitlement (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_transient_store_error_returns_503_and_preserves_entitlement) ... ok
test_unconfigured_server_fails_safe_503 (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_unconfigured_server_fails_safe_503) ... ok
test_valid_subscription_persists_hashed_token_and_caches_oauth (tests.test_billing_cafebazaar.TestBillingCafeBazaarCore.test_valid_subscription_persists_hashed_token_and_caches_oauth) ... ok
test_authenticated_entitlement_defaults_free (tests.test_billing_cafebazaar.TestBillingRouterHTTP.test_authenticated_entitlement_defaults_free) ... skipped 'fastapi not installed in this environment'
test_unauthenticated_request_rejected_401 (tests.test_billing_cafebazaar.TestBillingRouterHTTP.test_unauthenticated_request_rejected_401) ... skipped 'fastapi not installed in this environment'
----------------------------------------------------------------------
Ran 21 tests in 0.027s

OK (skipped=2)
```

## موارد باز
- اجرای کامل `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests` در محیط دارای `pytest` و `fastapi` و ثبت commit در مخزن اصلی لازم است.
- فاز بعدی (`BILL-S4a`) شروع نشده و منتظر تأیید مدیر است.
