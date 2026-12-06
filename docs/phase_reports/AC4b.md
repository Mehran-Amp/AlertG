# Phase AC4b — Secure Session-Bound Claim & New-Device Rebind

- **وضعیت:** PENDING_SERVER_VERIFY (کد و تست‌ها در کانتینر پیاده‌سازی و با `py_compile`/`unittest`/شبیه‌ساز آفلاین تأیید شدند؛ اجرای `pytest` روی `server360` لازم است. فایل PR-gated: `app/routes/alerts.py`)
- **کامیت(ها) / شاخه:** در محیط کانتینر `.git` وجود ندارد. **PR لازم است** (`app/routes/alerts.py`). نام شاخه‌ی پیشنهادی: `feat/ac4b-claim-and-device-rebind` و پیام کامیت: `feat(AC4b): require session on claim and rebind account alerts on login`
- **فایل‌های تغییریافته / اضافه‌شده:**
  - `app/routes/alerts.py` (افزودن `rebind_account_alerts(acct_id, new_fcm_token)` و امن‌سازی `POST /api/alerts/claim` با session — PR لازم)
  - `app/routes/auth.py` (فراخوانی `rebind_account_alerts` هنگام ورود Google و Telegram با `fcm_token` و افزودن فیلد اختیاری `fcm_token` به `TelegramPollRequest`)
  - `tests/test_account_claim_rebind.py` (جدید — claim بدون/با session، FCM نامطابق، انتقال روی گوشی جدید و ۴۰۹ روی گوشی قبلی، بازگشت بدون ping-pong، idempotency، عدم تکرار آلارم/توکن)
  - `docs/phase_reports/AC4b.md` (جدید)
- *(فایل‌های `app/routes/transfer.py` و `app/storage_transfer.py` بدون تغییر باقی ماندند.)*

## رفتار پیاده‌سازی‌شده
- **`POST /api/alerts/claim`:**
  - هنگام `AUTH_ENFORCE=1` فقط با session معتبر قابل اجراست (`403` بدون session و `401` با توکن نامعتبر).
  - `user_id` هدف فقط از `session_acct` گرفته می‌شود (هر `user_id` دیگری در بدنه نادیده گرفته می‌شود؛ فقط `fcm_token` لازم است).
  - منطق قبلی شامل تطابق دقیق `fcm_token`، `existing_target_ids` و حذف ردیف تکراری مهمان دقیقاً حفظ شده است.
- **`rebind_account_alerts(acct_id, new_fcm_token)`:**
  - هنگام ورود موفق از `/api/auth/google` (AC2a) یا `/api/auth/telegram/poll` (AC3a) در صورت ارسال `fcm_token`، همه‌ی آلارم‌های متعلق به `acct_id` که توکن متفاوتی دارند به `new_fcm_token` منتقل می‌شوند.
  - پس از ذخیره‌ی دیسک (بیرون از قفل `_db_lock`)، توکن‌های قبلی با تابع موجود `storage_transfer.record_transfer(old_tok, clean_new)` به عنوان `transferred` ثبت می‌شوند (هم‌زمان خاصیت ضد ping-pong برگشت خودکار در `storage_transfer` توکن مقصد را در صورت نیاز آزاد می‌کند).
  - برای تحویل‌های pending، `outbox.on_alert_token_updated(aid, new_fcm_token)` فراخوانی می‌شود تا نوتیفیکیشن فقط یک‌بار به توکن جدید برود.
  - اگر هیچ آلارمی توکن متفاوتی نداشته باشد، عملیات کاملاً idempotent است (`return 0` بدون نوشتن روی دیسک یا ledger).

## تست‌های اجراشده (خروجی واقعی)
1. کانتینر (`py_compile` + `unittest` + تست آفلاین):
```text
$ python3 -m py_compile app/config.py app/security.py app/routes/alerts.py app/routes/auth.py app/routes/user.py app/routes/devices.py tests/conftest.py tests/test_alerts_session_guard.py tests/test_account_claim_rebind.py tests/test_user_device_session_guard.py
$ python3 -m unittest -v tests/test_accounts_store.py tests/test_telegram_login_handler.py tests/test_undefined_names_static_analysis.py
Ran 13 tests in 2.565s
OK
...
AC4_OFFLINE_LOGIC_VERIFIED_OK
```
2. `pytest` کامل روی `server360` (در انتظار اجرا در CHECKPOINT-S):
- دستور: `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests/test_account_claim_rebind.py tests/test_transfer.py` و کل `tests`.

## تصمیم‌های فنی
- افزودن `fcm_token: Optional[str] = None` به `TelegramPollRequest` باعث شد انتقال دستگاه جدید دقیقاً هم برای ورود با Google و هم برای ورود با Telegram بدون نیاز به مسیر اضافه یا تغییر `transfer.py` انجام شود.

## ریسک‌ها
- ورود با کلاینت‌های قبل از AC5d که در `/api/auth/telegram/poll` فیلد `fcm_token` نمی‌فرستند خطایی نمی‌دهد (اختیاری است؛ `rebind` فقط وقتی توکن غیرخالی بیاید اجرا می‌شود).

## نیاز به تست دستی مالک
1. اجرای `pytest` روی `server360` در CHECKPOINT-S (به همراه `tests/test_transfer.py`).
2. تست انتقال واقعی بین دو گوشی پس از تکمیل بخش B (در `CHECKPOINT-P`).
