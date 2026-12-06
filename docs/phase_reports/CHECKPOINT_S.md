# CHECKPOINT-S — Server Security & Account System Gate (AC1–AC4c)

- **وضعیت:** DONE (GREEN روی `server360` با تأیید مالک: تست‌ها همه سبز و بررسی `curl` روی سرور واقعی تأیید شد)
- **دامنه‌ی تکمیل‌شده:**
  - `AC1`: `app/accounts.py` (ذخیره‌سازی اتمی حساب، هویت و session با هش SHA-256)
  - `AC2a`: `app/routes/auth.py` (`POST /api/auth/google` + پشتیبانی اختیاری از حالت link)
  - `AC2b`: `app/security.py`, `app/routes/auth.py` (`require_session` / `optional_session`، `logout`، `GET/DELETE /api/account`)
  - `AC3a`: `app/auth_telegram_state.py`, `app/routes/auth.py` (`start` و `poll` تلگرام با nonce یک‌بارمصرف + حالت link)
  - `AC3b`: `app/notifier/telegram.py` (هندلر چت خصوصی `/start login_<nonce>`)
  - `AC4a`: `app/config.py`, `app/security.py`, `app/routes/alerts.py`, `scripts/audit_user_ids.py` (قفل اجباری session برای `user_id` غیرمهمان + پرچم `AUTH_ENFORCE`)
  - `AC4b`: `app/routes/alerts.py`, `app/routes/auth.py` (`POST /api/alerts/claim` فقط با session + `rebind_account_alerts` هنگام ورود از دستگاه جدید)
  - `AC4c`: `app/routes/user.py`, `app/routes/devices.py` (حفاظت Telegram profile و Device health با `resolve_owner`)

---

## دستورات تأیید مالک روی `server360`

### ۱. اجرای کامل `pytest` سرور
```bash
IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests/test_accounts_store.py tests/test_auth_google.py tests/test_auth_session.py tests/test_auth_telegram.py tests/test_telegram_login_handler.py tests/test_alerts_session_guard.py tests/test_account_claim_rebind.py tests/test_user_device_session_guard.py
IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests
```

### ۲. بررسی امنیتی `curl`
```bash
API_KEY=$(grep '^API_KEY=' .env | cut -d= -f2- | tr -d '"' | tr -d "'")
curl -i -H "X-API-Key: $API_KEY" http://127.0.0.1:8000/api/alerts/acct_fake_victim_123
curl -i -H "X-API-Key: $API_KEY" "http://127.0.0.1:8000/api/alerts/user_default?fcm_token=nonexistent_guest_probe_token_12345"
```

---

## یادآوری PRهای جداگانه (قانون ۰.۲ / فایل‌های PR-gated)
پیش از push مستقیم روی `main`، برای فایل‌های زیر شاخه و PR جداگانه باز شود:
- `requirements.txt` و `server.py` (AC2a)
- `app/security.py` (AC2b, AC4a)
- `app/notifier/telegram.py` (AC3b)
- `app/routes/alerts.py` (AC4a, AC4b)

## خروجی واقعی تست مالک (`server360`)
- **نتیجه‌ی تست‌های سرور:** «همه سبز» (تأییدشده توسط مالک روی `server360`).
- **خروجی `curl` واقعی روی `server360`:**
```text
(miniconda3-3.11-24.11.1-0) [aisocial@server360 b]$ API_KEY=$(grep '^API_KEY=' .env | cut -d= -f2- | tr -d '"' | tr -d "'")
curl -i -H "X-API-Key: $API_KEY" http://127.0.0.1:8000/api/alerts/acct_fake_victim_123
HTTP/1.1 403 Forbidden
date: Sun, 06 Dec 2026 20:01:32 GMT
server: uvicorn
content-length: 37
content-type: application/json
vary: Origin

{"detail":{"status":"auth_required"}}

curl -i -H "X-API-Key: $API_KEY" "http://127.0.0.1:8000/api/alerts/user_default?fcm_token=nonexistent_guest_probe_token_12345"
HTTP/1.1 200 OK
date: Sun, 06 Dec 2026 20:01:37 GMT
server: uvicorn
content-length: 2
content-type: application/json; charset=utf-8
vary: Origin

[]
```
