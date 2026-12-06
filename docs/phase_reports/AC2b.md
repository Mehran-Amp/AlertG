# Phase AC2b — Session Dependencies, Logout, Account Info & Account Deletion

- **وضعیت:** READY_FOR_SERVER_PYTEST (پیاده‌سازی کامل + `py_compile` + تحلیل ایستا + تست دود آفلاین سبز؛ اجرای نهایی `pytest` روی `server360` با مالک)
- **کامیت(ها) / شاخه:** در محیط کانتینر `.git` وجود ندارد. **PR لازم است** (تغییر در `app/security.py`). نام شاخه‌ی پیشنهادی: `feat/ac2b-session-account` و پیام کامیت: `feat(AC2b): add session dependencies, logout, GET/DELETE account`
- **فایل‌های تغییریافته / اضافه‌شده:**
  - `app/security.py` (افزودن `extract_bearer_token`، `require_session` و `optional_session`)
  - `app/routes/auth.py` (افزودن `POST /api/auth/logout`، `GET /api/account`، `DELETE /api/account` و `mask_email`)
  - `tests/test_auth_session.py` (جدید — تست‌های `pytest` + `TestClient`)
  - `docs/phase_reports/AC2b.md` (جدید)

## رفتار پیاده‌سازی‌شده
- `require_session`: هدر `Authorization: Bearer <token>` را می‌خواند و با `accounts.resolve_session` اعتبارسنجی می‌کند؛ نامعتبر یا غایب ← `401 {"status": "session_invalid"}` (در `detail` FastAPI).
- `optional_session`: در نبود هدر `None` برمی‌گرداند (برای مهمان‌ها در AC4)، ولی اگر هدر نامعتبر فرستاده شود `401` می‌دهد.
- `POST /api/auth/logout`: نشست را با `revoke_session` باطل می‌کند و `{"status": "logged_out"}` با `Cache-Control: no-store` برمی‌گرداند.
- `GET /api/account`: اطلاعات حساب و هویت‌ها را با ایمیل ماسک‌شده (`a***@gmail.com`) برمی‌گرداند.
- `DELETE /api/account`: با رعایت قفل و ذخیره‌سازی بیرون از قفل (`_db_lock` ← ذخیره بیرون قفل، `_prof_lock` ← ذخیره بیرون قفل)، همه‌ی آلارم‌های `acct_id` را بدون تغییر هویت لیست `ALERTS_DB` (`[:]`), پروفایل کاربر در `USER_PROFILES_DB`، ردیف‌های مرتبط در `OUTBOX`/`JOURNAL`/`DEVICE_HEALTH` و نهایتاً هویت‌ها و sessionهای حساب در `accounts.delete_account` را حذف می‌کند؛ داده‌ی سایر کاربران و `user_default` دست‌نخورده می‌ماند.

## تست‌های اجراشده (خروجی واقعی)
1. کامپایل نحوی و تحلیل ایستا:
```text
$ python3 -m py_compile app/security.py app/routes/auth.py tests/test_auth_session.py && echo "PY_COMPILE_OK"
PY_COMPILE_OK

$ python3 -m unittest -v tests/test_undefined_names_static_analysis.py
Ran 1 test ... OK
```
2. تست دود آفلاین توابع `require_session`, `optional_session`, `get_account_info`, و `delete_my_account`:
```text
OFFLINE_AUTH_AND_AUDIT_SMOKE_OK
```
3. اجرای کامل `pytest` (با `TestClient`) نیازمند محیط `server360` است:
```bash
IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests/test_auth_session.py
```

## تصمیم‌های فنی
- خطای `401` در `require_session`/`optional_session` با `HTTPException(status_code=401, detail={"status": "session_invalid"})` برگردانده می‌شود؛ در فاز AC5b سمت اپ باید هم `body["status"]` و هم `body["detail"]["status"]` بررسی شوند.
- پاک‌سازی `OUTBOX`، `JOURNAL` و `DEVICE_HEALTH` در کنار `ALERTS_DB` و `USER_PROFILES_DB` انجام شد تا پس از حذف حساب هیچ اعلان در صفی باقی نماند.

## ریسک‌ها
- بدون ریسک برای مهمان‌ها (`require_session` فقط روی مسیرهای حساب اعمال شده و `optional_session` در نبود هدر `None` برمی‌گرداند).

## نیاز به تست دستی مالک
1. باز کردن PR جداگانه برای `app/security.py` (قانون ۲).
2. اجرای `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests/test_auth_session.py` روی `server360`.
