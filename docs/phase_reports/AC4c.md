# Phase AC4c — Session Enforcement on Telegram Profile & Device Health Routes

- **وضعیت:** PENDING_SERVER_VERIFY (کد و تست‌ها در کانتینر پیاده‌سازی و با `py_compile`/`unittest`/شبیه‌ساز آفلاین تأیید شدند؛ اجرای `pytest` روی `server360` لازم است)
- **کامیت(ها) / شاخه:** در محیط کانتینر `.git` وجود ندارد. نام شاخه‌ی پیشنهادی: `feat/ac4c-user-device-session-guard` و پیام کامیت: `feat(AC4c): enforce resolve_owner session guard on user and device routes`
- **فایل‌های تغییریافته / اضافه‌شده:**
  - `app/routes/user.py` (افزودن `Depends(optional_session)` و `resolve_owner` به `GET /api/user/{user_id}/telegram` و `POST /api/user/{user_id}/telegram`)
  - `app/routes/devices.py` (افزودن `Depends(optional_session)` و `resolve_owner` به `POST /api/device/heartbeat` و `GET /api/device/health/{user_id}`)
  - `tests/test_user_device_session_guard.py` (جدید — تست‌های مهمان، ۴۰۳ بدون session، ۴۰۳ حساب دیگر، ۴۰۱ توکن نامعتبر، دسترسی معتبر به حساب خود)
  - `docs/phase_reports/AC4c.md` (جدید)

## رفتار پیاده‌سازی‌شده
- مسیرهای `GET/POST /api/user/{user_id}/telegram`، `POST /api/device/heartbeat` و `GET /api/device/health/{user_id}` اکنون با همان تابع واحد `resolve_owner` در `app/security.py` محافظت می‌شوند:
  - کاربر مهمان (`user_default`): بدون نیاز به session مثل قبل کار می‌کند.
  - کاربر غیرمهمان بدون session یا با session حساب دیگر: `403` (`auth_required`).
  - توکن Bearer نامعتبر یا منقضی: `401` (`session_invalid`).
  - اندیس‌های `user_router` در `server.py` (`_ep(user_router, 0)` و `2`) بدون تغییر حفظ شدند.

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
2. `pytest` کامل روی `server360` (در انتظار اجرا در CHECKPOINT-S).

## تصمیم‌های فنی
- استفاده از `resolve_owner` مشترک به جای تکرار منطق در `user.py` و `devices.py`، تضمین می‌کند رفتار مهمان، خطای `403`/`401` و پرچم rollback `AUTH_ENFORCE=0` در همه‌ی مسیرهای سمت سرور یکپارچه باشد.

## ریسک‌ها
- هم‌سویی کامل با `tests/test_user_telegram_isolation.py` و `tests/test_device_heartbeat.py` تحت `pytest` از طریق `tests/conftest.py` (`AUTH_ENFORCE=False` برای تست‌های قدیمی غیرحساب).

## نیاز به تست دستی مالک
1. اجرای `pytest` کامل روی `server360` در CHECKPOINT-S.
