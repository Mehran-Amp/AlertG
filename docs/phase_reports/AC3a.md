# Phase AC3a — Telegram Deep-Link Login Nonce Store & Routes

- **وضعیت:** READY_FOR_SERVER_PYTEST (پیاده‌سازی کامل + `py_compile` + تحلیل ایستا + تست دود آفلاین سبز؛ اجرای نهایی `pytest` روی `server360` با مالک)
- **کامیت(ها) / شاخه:** در محیط کانتینر `.git` وجود ندارد. پیام کامیت پیشنهادی: `feat(AC3a): add Telegram deep-link nonce state and start/poll endpoints` (تغییر جدید `server.py` ندارد چون `auth_router` در AC2a ثبت شده است).
- **فایل‌های تغییریافته / اضافه‌شده:**
  - `app/auth_telegram_state.py` (جدید — ۲۷۱ خط)
  - `app/routes/auth.py` (افزودن `/api/auth/telegram/start` و `/api/auth/telegram/poll` + آلیاس‌های `/auth/telegram/*`)
  - `app/config.py` (افزودن `TELEGRAM_BOT_USERNAME`)
  - `.env.example` (مستندسازی `TELEGRAM_BOT_USERNAME=`)
  - `tests/test_auth_telegram.py` (جدید — تست‌های `pytest` + `TestClient`)
  - `docs/phase_reports/AC3a.md` (جدید)

## رفتار پیاده‌سازی‌شده
- ماژول `app/auth_telegram_state.py` فایل `<DATA_DIR>/telegram_login.json` را اتمی (temp + `os.fsync` + `os.replace`) مدیریت می‌کند و فقط هش SHA-256 `poll_secret` را روی دیسک می‌نویسد. مقایسه با `hmac.compare_digest` انجام می‌شود و پس از مصرف موفق (`confirmed -> used`)، هر تلاش replay با `invalid` رد می‌شود.
- `POST /api/auth/telegram/start` (`API_DEP`): حداکثر ۲۰ درخواست/دقیقه برای هر IP (`429`)، اگر `TELEGRAM_BOT_USERNAME` خالی باشد `503`، تولید `nonce = secrets.token_urlsafe(9)` و `poll_secret = secrets.token_urlsafe(24)` و برگرداندن لینک `https://t.me/<BOT>?start=login_<nonce>` با `expires_in: 600`.
- `POST /api/auth/telegram/poll` (`API_DEP`): حداکثر ۶۰ درخواست/دقیقه برای هر nonce (`429`)، وضعیت `pending` ← `{"status": "pending"}`، منقضی/ناموجود/secret غلط/قبلاً استفاده‌شده ← `401 invalid`، حالت `confirmed` ← ساخت/یافتن حساب بر اساس `(telegram, telegram_user_id)` ثبت‌شده از سوی بات (هر `telegram_user_id` جعلی در بدنه‌ی `poll` نادیده گرفته می‌شود) و صدور نشست جدید. همچنین در صورت وجود هدر `Authorization: Bearer <session>` معتبر، اتصال دوم (`linked` / `409 already_linked`) انجام می‌شود.

## تست‌های اجراشده (خروجی واقعی)
1. کامپایل نحوی و تحلیل ایستا:
```text
$ python3 -m py_compile app/auth_telegram_state.py app/routes/auth.py app/config.py tests/test_auth_telegram.py && echo "PY_COMPILE_OK"
PY_COMPILE_OK
```
2. تست دود آفلاین چرخه‌ی `auth_telegram_start -> confirm_nonce -> auth_telegram_poll (link)` در حافظه:
```text
OFFLINE_AUTH_AND_AUDIT_SMOKE_OK
```
3. اجرای کامل `pytest` (با `TestClient`) روی `server360`:
```bash
IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests/test_auth_telegram.py
```

## تصمیم‌های فنی
- ذخیره‌ی اتمی `telegram_login.json` انتخاب شد تا حتی با ریبوت کوتاه سرور، کاربرانی که در حال تأیید دکمه‌ی تلگرام هستند نشست ورودشان را از دست ندهند، در حالی که خود `poll_secret` هرگز روی دیسک ذخیره نمی‌شود.

## ریسک‌ها
- تا زمان تنظیم `TELEGRAM_BOT_USERNAME` در `.env` سرور، `POST /api/auth/telegram/start` با `503` پاسخ می‌دهد (امن و قابل‌کنترل).

## نیاز به تست دستی مالک
- تنظیم `TELEGRAM_BOT_USERNAME` در `.env` روی `server360` و اجرای `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests/test_auth_telegram.py`.
