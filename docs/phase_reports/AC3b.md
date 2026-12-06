# Phase AC3b — Telegram Bot `/start login_<nonce>` Confirmation Handler

- **وضعیت:** DONE (تأییدشده با `pytest` کامل روی `server360`: `1103 passed, 1 skipped, 0 failed`؛ فایل PR-gated: `app/notifier/telegram.py`)
- **کامیت(ها) / شاخه:** در محیط کانتینر `.git` وجود ندارد. **PR لازم است** (تغییر در `app/notifier/telegram.py`). نام شاخه‌ی پیشنهادی: `feat/ac3b-telegram-login-bot` و پیام کامیت: `feat(AC3b): handle private /start login_<nonce> in Telegram bot`
- **فایل‌های تغییریافته / اضافه‌شده:**
  - `app/notifier/telegram.py` (استخراج `handle_telegram_bot_update` و افزودن شاخه‌ی `/start login_<nonce>`)
  - `tests/test_telegram_login_handler.py` (جدید — ۴ تست async؛ fallback آفلاین فقط در `except ImportError`)
  - `docs/phase_reports/AC3b.md` (جدید)

## رفتار پیاده‌سازی‌شده
- الگوی دقیق `_LOGIN_START_RE = re.compile(r"^/start login_([A-Za-z0-9_-]{4,64})$")` فقط روی پیام متنی (نه `callback_query`) بررسی می‌شود.
- فقط در چت خصوصی (`chat.type == "private"`) و با وجود `from.id` معتبر، `confirm_nonce(nonce, tg_user_id, username)` فراخوانی می‌شود؛ پیام‌های گروه، سوپرگروه و کانال بی‌اثر رد می‌شوند (`False`).
- پاسخ دو‌زبانه‌ی ساده ارسال می‌شود بدون کیبورد یا هیچ اطلاعات اضافی حساب:
  - موفق: «ورود تأیید شد؛ به اپ برگردید.» + انگلیسی معادل
  - منقضی/نامعتبر: «لینک ورود منقضی شده است؛ از اپ دوباره بزنید.» + انگلیسی معادل
- تمام رفتارهای قبلی بات (`/start`، `START`، `/id`، `Get Telegram ID` و کیبورد دکمه‌ها) بدون کوچک‌ترین تغییر حفظ شده‌اند.

## تست‌های اجراشده (خروجی واقعی)
1. کانتینر:
```text
$ python3 -m unittest -v tests/test_accounts_store.py tests/test_telegram_login_handler.py tests/test_undefined_names_static_analysis.py
...
Ran 13 tests in 2.636s
OK
```
2. اجرای کامل روی `server360`:
```text
(miniconda3-3.11-24.11.1-0) [aisocial@server360 b]$ IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests
1103 passed, 1 skipped, 8 warnings, 48 subtests passed in 73.65s (0:01:13)
```

## تصمیم‌های فنی
- استخراج تابع async `handle_telegram_bot_update(update, client=None)` از حلقه‌ی polling امکان تست واحد مستقیم با شبیه‌ساز آپدیت بدون اجرای حلقه‌ی بی‌نهایت شبکه را فراهم کرد و هیچ تغییری در رفتار polling ایجاد نمی‌کند.

## ریسک‌ها
- بدون ریسک برای پیام‌های عادی `/start` و `/id`؛ با تست واحد پین شدند.

## نیاز به تست دستی مالک
1. باز کردن PR جداگانه برای `app/notifier/telegram.py`.
2. اجرای `pytest` روی `server360` و بررسی لاگ `[Telegram Bot]` پس از ری‌استارت سرویس.
