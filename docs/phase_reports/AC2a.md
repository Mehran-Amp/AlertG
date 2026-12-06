# Phase AC2a — Google Sign-In Route & Token Verification

- **وضعیت:** READY_FOR_SERVER_PYTEST (پیاده‌سازی کامل + `py_compile` + تحلیل ایستا + تست دود آفلاین سبز؛ اجرای نهایی `pytest` با `TestClient` روی `server360` با مالک)
- **کامیت(ها) / شاخه:** در محیط کانتینر `.git` وجود ندارد. **PR لازم است** (تغییر در `requirements.txt` و `server.py`). نام شاخه‌ی پیشنهادی: `feat/ac2a-google-auth` و پیام کامیت: `feat(AC2a): add Google id_token verification and POST /api/auth/google`
- **فایل‌های تغییریافته / اضافه‌شده:**
  - `app/routes/auth.py` (جدید — بخشی از AC2a شامل `POST /api/auth/google` + `/auth/google`)
  - `app/config.py` (افزودن `GOOGLE_CLIENT_IDS` خوانده‌شده از env)
  - `requirements.txt` (افزودن `google-auth>=2.0.0`)
  - `.env.example` (مستندسازی `GOOGLE_CLIENT_IDS=`)
  - `server.py` (ثبت `auth_router` در ۲ خط؛ بدون دستکاری شاخص‌های `_ep(...)`)
  - `tests/test_auth_google.py` (جدید — تست‌های `pytest` + `TestClient`)
  - `docs/phase_reports/AC2a.md` (جدید)

## رفتار پیاده‌سازی‌شده
- `POST /api/auth/google` (تحت `API_DEP`) بدنه‌ی `{id_token, fcm_token}` را می‌گیرد:
  - اگر `GOOGLE_CLIENT_IDS` خالی باشد ← `503` (هرگز بدون پیکربندی مجاز نمی‌شود).
  - بررسی امضا از طریق `_verify_google_token` (`google.oauth2.id_token.verify_oauth2_token(..., audience=None)`) داخل `run_in_threadpool` تا event loop مسدود نشود، و سپس اعتبارسنجی دقیق `aud ∈ GOOGLE_CLIENT_IDS`، `iss ∈ {"accounts.google.com", "https://accounts.google.com"}`، `exp > now`، `email_verified is True` و `sub` غیرخالی.
  - همه‌ی خطاهای نامعتبر بودن توکن با پاسخ یکسان `401 invalid_token` برمی‌گردند (بدون افشای علت).
  - محدودیت نرخ در حافظه: حداکثر ۱۰ تلاش در دقیقه به‌ازای هر IP (`429 rate_limited`).
  - ایجاد/یافتن حساب با `get_or_create_account_for_identity("google", sub, email)` + ساخت session و برگرداندن `{session_token, acct_id, providers, created}` با هدر `Cache-Control: no-store`.
  - در حالت وجود `Authorization: Bearer <session>` معتبر (`optional_session`)، هویت گوگل به حساب فعلی متصل می‌شود (`status: "linked"`) یا در تعارض با حساب دیگر `409 {"status": "already_linked"}` می‌دهد.

## تست‌های اجراشده (خروجی واقعی)
1. کامپایل نحوی و تحلیل ایستا:
```text
$ python3 -m py_compile app/accounts.py app/auth_telegram_state.py app/config.py app/security.py app/routes/auth.py app/notifier/telegram.py server.py scripts/audit_user_ids.py tests/test_accounts_store.py tests/test_auth_google.py tests/test_auth_session.py tests/test_auth_telegram.py tests/test_telegram_login_handler.py && echo "PY_COMPILE_OK"
PY_COMPILE_OK

$ python3 -m unittest -v tests/test_undefined_names_static_analysis.py
test_no_undefined_names_across_codebase ... ok
Ran 1 test ... OK
```
2. تست دود آفلاین مسیر `auth_google` (شبیه‌سازی `fastapi` در حافظه + monkeypatch `_verify_google_token`):
```text
OFFLINE_AUTH_AND_AUDIT_SMOKE_OK
```
3. `tests/test_auth_google.py` با `fastapi.testclient.TestClient` نوشته شده و چون `pytest`/`fastapi`/`google-auth` در کانتینر نصب نیست، اجرای آن باید روی `server360` انجام شود:
```bash
pip install -r requirements.txt
IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests/test_auth_google.py
```

## تصمیم‌های فنی
- برای پشتیبانی از اتصال روش ورود دوم (بند ۳.۳ طراحی و AC6b)، `POST /api/auth/google` از وابستگی `optional_session` پشتیبانی می‌کند تا اگر کاربر نشست معتبر فرستاد، همان endpoint در حالت link کار کند و `409 already_linked` برگرداند.

## ریسک‌ها
- روی `server360` اجرای `pip install -r requirements.txt` برای نصب `google-auth>=2.0.0` الزامی است.
- تا پیش از تنظیم `GOOGLE_CLIENT_IDS` در `.env` سرور، این مسیر با `503` غیرفعال می‌ماند (امن به صورت پیش‌فرض).

## نیاز به تست دستی مالک
1. باز کردن PR جداگانه برای `requirements.txt` و `server.py` (قانون ۲).
2. اجرای `pip install -r requirements.txt` و `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests/test_auth_google.py` روی `server360`.
