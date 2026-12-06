# CHECKPOINT-S — Server Security & Account System Gate (AC1–AC4c)

- **وضعیت:** PENDING_USER (پیاده‌سازی AC1 تا AC4c کامل شد؛ متوقف در `CHECKPOINT-S` در انتظار اجرای `pytest` کامل و بررسی `curl` توسط مالک روی `server360` پیش از شروع بخش B)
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
```
```bash
IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests
```

### ۲. بررسی امنیتی `curl` (درخواست غیرمهمان بدون session باید `403` بدهد و مهمان باید کار کند)
*(روی `server360` پس از بالا آوردن سرور با کد جدید و داشتن `API_KEY` از `.env`):*
```bash
API_KEY=$(grep '^API_KEY=' .env | cut -d= -f2- | tr -d '"' | tr -d "'")
curl -i -H "X-API-Key: $API_KEY" http://127.0.0.1:8000/api/alerts/acct_fake_victim_123
```
**نتیجه‌ی مورد انتظار:** HTTP `403 Forbidden` با `{"detail":{"status":"auth_required"}}`.

```bash
curl -i -H "X-API-Key: $API_KEY" "http://127.0.0.1:8000/api/alerts/user_default?fcm_token=nonexistent_guest_probe_token_12345"
```
**نتیجه‌ی مورد انتظار:** HTTP `200 OK` با `[]` (مهمان بدون اختلال).

```bash
curl -i -H "X-API-Key: $API_KEY" http://127.0.0.1:8000/api/user/acct_fake_victim_123/telegram
curl -i -H "X-API-Key: $API_KEY" http://127.0.0.1:8000/api/device/health/acct_fake_victim_123
```
**نتیجه‌ی مورد انتظار:** هر دو HTTP `403 Forbidden`.

---

## یادآوری PRهای جداگانه (قانون ۰.۲ / فایل‌های PR-gated)
پیش از push مستقیم روی `main`، برای فایل‌های زیر شاخه و PR جداگانه باز شود:
- `requirements.txt` و `server.py` (AC2a)
- `app/security.py` (AC2b, AC4a)
- `app/notifier/telegram.py` (AC3b)
- `app/routes/alerts.py` (AC4a, AC4b)

## خروجی واقعی تست مالک (پس از اجرا پر می‌شود)
- `pytest` زیرمجموعه‌ی AC1–AC4c: *(در انتظار خروجی مالک)*
- `pytest` کامل: *(در انتظار خروجی مالک)*
- `curl` `403` / `200`: *(در انتظار خروجی مالک)*
