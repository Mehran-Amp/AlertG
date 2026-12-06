# Phase AC4a — Mandatory Session Enforcement for Non-Guest `user_id` (`alerts.py`)

- **وضعیت:** PENDING_SERVER_VERIFY (کد و تست‌ها در کانتینر پیاده‌سازی و با `py_compile`/`unittest`/شبیه‌ساز آفلاین تأیید شدند؛ اجرای `pytest` کامل روی `server360` لازم است. فایل‌های PR-gated: `app/routes/alerts.py`، `app/security.py`)
- **کامیت(ها) / شاخه:** در محیط کانتینر `.git` وجود ندارد. **PR لازم است**. نام شاخه‌ی پیشنهادی: `feat/ac4a-alerts-session-guard` و پیام کامیت: `feat(AC4a): enforce session ownership on non-guest alerts routes`
- **فایل‌های تغییریافته / اضافه‌شده:**
  - `app/config.py` (افزودن `AUTH_ENFORCE` با پیش‌فرض `1` / `True` و پشتیبانی از rollback با `0`)
  - `.env.example` (مستندسازی `AUTH_ENFORCE=1`)
  - `app/security.py` (`resolve_owner(user_id_param, session_acct, fcm_token=None)` — PR لازم)
  - `app/routes/alerts.py` (حفاظت مسیرهای `POST /api/alerts`، `POST /api/alerts/sync`، `DELETE /api/alerts`، `GET /api/alerts/{user_id}`، `DELETE /api/alerts/{alert_id}` و ایزوله‌سازی مالکیت در `mirror`/`merge` — PR لازم)
  - `tests/conftest.py` (تنظیم `AUTH_ENFORCE=False` برای تست‌های قدیمی غیرحساب، طبق تأیید گزینه‌ی ۱ در Q1)
  - `tests/test_alerts_session_guard.py` (جدید — تست‌های مهمان، ۴۰۳ بدون session، ۴۰۳ بین حساب A و B، ۴۰۱ منقضی، حذف، `mirror` بدون آسیب به حساب دیگر، و rollback با `AUTH_ENFORCE=0`)
  - `scripts/audit_user_ids.py` (پیش‌نیاز اجراشده روی `server360` — ۳ آلارم مهمان، ۰ شناسه‌ی قدیمی غیرمهمان)
  - `docs/phase_reports/AC4a.md` (جدید)

## رفتار پیاده‌سازی‌شده
- **تابع واحد `resolve_owner` در `app/security.py`:**
  - مهمان (`user_default` یا رشته‌ی خالی بدون session): رفتار مهمان بدون تغییر حفظ می‌شود.
  - غیرمهمان بدون session: پاسخ `403` با بدنه‌ی `{"detail": {"status": "auth_required"}}`.
  - دارای session معتبر: `user_id` مؤثر همیشه `acct_id` است؛ در صورت ارسال `user_id` غیرهم‌خوان با `acct_id` پاسخ `403` می‌دهد.
  - توکن نامعتبر/منقضی در هدر `Authorization: Bearer ...`: توسط `optional_session` با `401` (`session_invalid`) رد می‌شود.
  - متغیر `AUTH_ENFORCE=0` فقط برای rollback اضطراری، با ثبت یک‌باره‌ی هشدار در لاگ، رفتار قبلی را فعال نگه می‌دارد.
- **ایزوله‌سازی کامل در `alerts.py`:**
  - در `POST /api/alerts/sync` حالت `mirror` برای حساب واردشده فقط آلارم‌های همان `acct_id` را جایگزین می‌کند و آلارم‌های حساب دیگر یا مهمان‌ها (حتی با `fcm_token` یکسان) دست‌نخورده می‌مانند.
  - بازنویسی یا حذف آلارم متعلق به حساب دیگر (با ID یکسان در `POST /api/alerts`، `sync` یا `DELETE /api/alerts/{alert_id}`) با `403` رد می‌شود.
  - تمام اندیس‌های روتر `alerts_router` در `server.py` (`_ep(...)`) بدون تغییر حفظ شدند.

## تست‌های اجراشده (خروجی واقعی)
1. کانتینر (`py_compile` + `unittest` + تست آفلاین بدون `fastapi` نصب‌شده):
```text
$ python3 -m py_compile app/config.py app/security.py app/routes/alerts.py app/routes/auth.py app/routes/user.py app/routes/devices.py tests/conftest.py tests/test_alerts_session_guard.py tests/test_account_claim_rebind.py tests/test_user_device_session_guard.py
$ python3 -m unittest -v tests/test_accounts_store.py tests/test_telegram_login_handler.py tests/test_undefined_names_static_analysis.py
...
Ran 13 tests in 2.565s
OK
...
AC4_OFFLINE_LOGIC_VERIFIED_OK
```
2. پیش‌نیاز ممیزی روی `server360` (`scripts/audit_user_ids.py`):
```text
Alerts file: alerts_data.json (exists=True)
Total alerts: 3
  user_default (guest): 3
  empty user_id:        0
  acct_* accounts:      0 alerts across 0 masked id(s)
  legacy non-guest IDs: 0 alerts across 0 masked id(s)
```
3. `pytest` کامل روی `server360` (در انتظار اجرا در CHECKPOINT-S):
- دستور: `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests/test_alerts_session_guard.py` و کل `tests`.

## تصمیم‌های فنی
- **گزینه‌ی ۱ (تأییدشده توسط مالک در Q1):** پیش‌فرض سرور `AUTH_ENFORCE=1` است؛ در `tests/conftest.py` برای تست‌های قدیمی غیرحساب `AUTH_ENFORCE=False` تنظیم شد تا ۱۰۶۸+ تست قبلی بدون دست‌کاری فایل‌های قدیمی سبز بمانند، در حالی که تست‌های امنیتی جدید صریحاً با `AUTH_ENFORCE=True` اجرا می‌شوند.
- **حفظ `DELETE /api/alerts/{alert_id}` برای مهمان:** چون اپ مهمان هنگام حذف تکی `fcm_token` را در کوئری نمی‌فرستد، حذف آلارم مهمان (`user_default`) برای مهمان همچنان کار می‌کند (و اگر `fcm_token` ارسال شد تطبیق داده می‌شود)، در حالی که حذف آلارم هر حساب واقعی (`acct_*`) الزاماً session مالک را می‌طلبد.

## ریسک‌ها
- بعد از استقرار با `AUTH_ENFORCE=1`، کلاینت‌های قدیمی‌تر از AC5b فقط تا زمانی که به‌روز نشده‌اند در صورت داشتن `user_id` غیرمهمان `403` می‌گیرند (بر اساس ممیزی `server360`، روی دیسک ۰ شناسه‌ی غیرمهمان قدیمی وجود دارد). در صورت نیاز اضطراری می‌توان با `AUTH_ENFORCE=0` در `.env` به حالت قبل برگشت.

## نیاز به تست دستی مالک
1. باز کردن PR جداگانه برای `app/routes/alerts.py` و `app/security.py`.
2. اجرای `pytest` روی `server360` در مرحله‌ی `CHECKPOINT-S`.
