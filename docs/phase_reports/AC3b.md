# Phase AC3b — Telegram Bot `/start login_<nonce>` Confirmation Handler

- **وضعیت:** READY_FOR_SERVER_PYTEST (پیاده‌سازی کامل + `unittest` و تحلیل ایستا سبز در کانتینر؛ اجرای نهایی `pytest` روی `server360` با مالک)
- **کامیت(ها) / شاخه:** در محیط کانتینر `.git` وجود ندارد. **PR لازم است** (تغییر در `app/notifier/telegram.py`). نام شاخه‌ی پیشنهادی: `feat/ac3b-telegram-login-bot` و پیام کامیت: `feat(AC3b): handle private /start login_<nonce> in Telegram bot`
- **فایل‌های تغییریافته / اضافه‌شده:**
  - `app/notifier/telegram.py` (استخراج `handle_telegram_bot_update` و افزودن شاخه‌ی `/start login_<nonce>`)
  - `tests/test_telegram_login_handler.py` (جدید — ۴ تست async)
  - `docs/phase_reports/AC3b.md` (جدید)

## رفتار پیاده‌سازی‌شده
- الگوی دقیق `_LOGIN_START_RE = re.compile(r"^/start login_([A-Za-z0-9_-]{4,64})$")` فقط روی پیام متنی (نه `callback_query`) بررسی می‌شود.
- فقط در چت خصوصی (`chat.type == "private"`) و با وجود `from.id` معتبر، `confirm_nonce(nonce, tg_user_id, username)` فراخوانی می‌شود؛ پیام‌های گروه، سوپرگروه و کانال بی‌اثر رد می‌شوند (`False`).
- پاسخ دو‌زبانه‌ی ساده ارسال می‌شود بدون کیبورد یا هیچ اطلاعات اضافی حساب:
  - موفق: «ورود تأیید شد؛ به اپ برگردید.» + انگلیسی معادل
  - منقضی/نامعتبر: «لینک ورود منقضی شده است؛ از اپ دوباره بزنید.» + انگلیسی معادل
- تمام رفتارهای قبلی بات (`/start`، `START`، `/id`، `Get Telegram ID` و کیبورد دکمه‌ها) بدون کوچک‌ترین تغییر حفظ شده‌اند.

## تست‌های اجراشده (خروجی واقعی)
1. کامپایل نحوی و تست واقعی `tests/test_telegram_login_handler.py`:
```text
$ python3 -m unittest -v tests/test_accounts_store.py tests/test_telegram_login_handler.py tests/test_undefined_names_static_analysis.py
...
test_group_and_channel_start_login_nonce_are_rejected ... ok
test_invalid_or_expired_nonce_sends_expired_message ... ok
test_plain_start_and_id_commands_keep_existing_behavior ... ok
test_private_start_login_nonce_confirms_and_replies_cleanly ... ok
test_no_undefined_names_across_codebase ... ok
----------------------------------------------------------------------
Ran 13 tests in 2.218s

OK
```
2. اجرای روی `server360` همراه کل suite:
```bash
IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests/test_telegram_login_handler.py tests
```

## تصمیم‌های فنی
- استخراج تابع async `handle_telegram_bot_update(update, client=None)` از حلقه‌ی polling امکان تست واحد مستقیم با شبیه‌ساز آپدیت بدون اجرای حلقه‌ی بی‌نهایت شبکه را فراهم کرد و هیچ تغییری در رفتار polling ایجاد نمی‌کند.

## ریسک‌ها
- بدون ریسک برای پیام‌های عادی `/start` و `/id`؛ با تست واحد پین شدند.

## نیاز به تست دستی مالک
1. باز کردن PR جداگانه برای `app/notifier/telegram.py`.
2. اجرای `pytest` روی `server360` و بررسی لاگ `[Telegram Bot]` پس از ری‌استارت سرویس.
