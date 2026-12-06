# Phase AC1 — Accounts, Identities & Hashed Session Store (`app/accounts.py`)

- **وضعیت:** READY_FOR_SERVER_PYTEST (پیاده‌سازی کامل + تست‌های `unittest` و `py_compile` سبز در کانتینر؛ اجرای نهایی `pytest` روی `server360` با مالک)
- **کامیت(ها) / شاخه:** در محیط کانتینر `.git` وجود ندارد. فایل‌ها جدید هستند؛ **نیازی به PR جداگانه ندارد.** پیشنهاد پیام کامیت: `feat(AC1): add atomic accounts, identities, and hashed sessions store`
- **فایل‌های تغییریافته / اضافه‌شده:**
  - `app/accounts.py` (جدید — ۶۱۸ خط)
  - `tests/test_accounts_store.py` (جدید — ۲۰۵ خط، ۸ تست async)
  - `docs/phase_reports/AC1.md` (جدید)

## رفتار پیاده‌سازی‌شده
- مسیر ذخیره‌سازی اتمی `<DATA_DIR>/accounts.json` با قفل دوگانه (`threading.RLock` + `asyncio.Lock` به‌ازای هر event loop در `WeakKeyDictionary`) و نوشتن اتمی temp + `flush` + `os.fsync` + `os.replace` و بازیابی خودکار فایل خراب/خالی با انتقال به `.bak`.
- شناسه‌ی حساب به‌صورت داخلی و تصادفی (`acct_<uuid4hex>`) تولید می‌شود (`new_account_id()`)؛ ایمیل یا شناسه‌ی تلگرام هرگز به‌عنوان شناسه‌ی حساب استفاده نمی‌شود.
- هویت‌ها در کلید `<provider>:<subject>` (`google` | `telegram` | `apple`) ذخیره می‌شوند؛ ایمیل lower-case و رشته‌ها strip می‌شوند؛ `subject` خالی و `provider` نامعتبر با `ValueError` رد می‌شوند.
- توابع async پیاده‌سازی‌شده: `get_or_create_account_for_identity`، `link_identity` (با خطای `IdentityAlreadyLinked` و idempotency روی همان حساب)، `unlink_identity` (با خطای `LastIdentityError` برای آخرین هویت)، `list_identities`، `get_account`، `create_session` (`secrets.token_urlsafe(32)` و ذخیره‌ی فقط `sha256`)، `resolve_session` (مقایسه با `hmac.compare_digest` + تمدید `last_used`/`expires_at` حداکثر ساعتی یک‌بار)، `revoke_session`، `revoke_all_sessions`، `delete_account`، و پاک‌سازی sessionهای منقضی هنگام نوشتن بدون ترد پس‌زمینه.

## تست‌های اجراشده (خروجی واقعی)
1. کامپایل نحوی:
```text
$ python3 -m py_compile app/accounts.py tests/test_accounts_store.py && echo "PY_COMPILE_OK"
PY_COMPILE_OK
```
2. اجرای واقعی `tests/test_accounts_store.py` + تحلیل ایستای نام‌های تعریف‌نشده:
```text
$ python3 -m unittest -v tests/test_accounts_store.py tests/test_telegram_login_handler.py tests/test_undefined_names_static_analysis.py
test_concurrent_get_or_create_creates_single_account ... ok
test_corrupt_and_empty_file_recovers_with_bak_without_crash ... ok
test_create_account_and_idempotency ... ok
test_delete_account_clears_identities_and_sessions ... ok
test_input_validation_rejects_bad_provider_and_empty_subject ... ok
test_link_two_identities_conflict_and_unlink ... ok
test_reload_from_disk_after_cache_reset ... ok
test_session_lifecycle_expiry_revoke_and_no_raw_tokens_on_disk ... ok
...
test_no_undefined_names_across_codebase ... ok
----------------------------------------------------------------------
Ran 13 tests in 2.218s

OK
```
3. `pytest` سرور در کانتینر نصب نیست (`No module named pytest`). روی `server360` اجرا شود:
```bash
IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests/test_accounts_store.py
IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests
```

## تصمیم‌های فنی
- الگوی کش و مسیر داینامیک `<DATA_DIR>/accounts.json` دقیقاً منطبق بر `app/storage_transfer.py` پیاده شد تا ایزوله‌سازی `tmp_path` در `tests/conftest.py` بدون تغییر کار کند.
- `_find_session_hash_locked` با `hmac.compare_digest` روی همه‌ی کلیدهای `sessions` بدون short-circuit انجام می‌شود.

## ریسک‌ها
- بدون ریسک برای مسیرهای مهمان فعلی؛ هیچ route یا فایل موجودی در AC1 لمس نشده است.

## نیاز به تست دستی مالک
- اجرای `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests/test_accounts_store.py` و کل `tests` روی `server360`.
