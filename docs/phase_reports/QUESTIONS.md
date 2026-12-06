# Owner Questions & Action Items (Consolidated)

This file tracks all items requiring the project owner's confirmation, verification, or server-side execution across phases.

---

## Account System (Section A: AC1–AC3b → توقف پیش از AC4a مطابق قانون ۱۰)

فازهای **AC1، AC2a، AC2b، AC3a و AC3b** به‌همراه اسکریپت فقط‌خواندنی `scripts/audit_user_ids.py` پیاده‌سازی و با `py_compile`، `unittest` (`13/13 OK`)، تحلیل ایستای نام‌های تعریف‌نشده و تست دود آفلاین بررسی شدند. قبل از شروع **AC4a** و برای نهایی کردن **AC1–AC3b** روی `server360`، موارد زیر نیاز به اقدام/تصمیم مالک دارد:

### Q1 (BLOCKER برای AC4a و AC4c) — تست‌های موجود با `user_id` غیرمهمان بدون session
با `grep` در `tests/` مشخص شد چند فایل تست قدیمی‌تر بدون ارسال توکن `Authorization: Bearer` از `user_id`های غیرمهمان (مثل `u1`, `vip`, `user_alpha`, `user_beta`, `trader_active`, `merge_user`, `merge_user2`, `owner@example.com`, `p25_route@example.com`) روی مسیرها و توابع `alerts.py`، `user.py` و `devices.py` استفاده می‌کنند — از جمله:
- از طریق HTTP `TestClient`: `tests/test_iran_bourse_api.py`، `tests/test_iran_bourse_validation_guard.py`، `tests/test_device_heartbeat.py`
- از طریق فراخوانی مستقیم توابع route: `tests/test_user_telegram_isolation.py`، `tests/test_sync_mode.py`، `tests/test_duplicate_uuid_sync.py`، `tests/test_phase25_volume_progress.py` (و تست‌های همسان دیگری در `tests/`)

وقتی `AUTH_ENFORCE=1` در AC4a و AC4c پیش‌فرض شود، اجرای کل `pytest` با این تست‌های قدیمی شکست می‌خورد مگر فایلی **خارج از لیست AC4a/AC4c** تغییر کند:
- **گزینه‌ی ۱ (پیشنهادی — حداقل تغییر):** پیش‌فرض اجرای سرور و تنظیمات همچنان `AUTH_ENFORCE=1` بماند، و در `tests/conftest.py` (موقتی یا برای تست‌های غیرحساب) `AUTH_ENFORCE="0"` ست شود و هم‌زمان در `test_alerts_session_guard.py`، `test_account_claim_rebind.py` و `test_user_device_session_guard.py` صریحاً `AUTH_ENFORCE="1"` تست شود.
- **گزینه‌ی ۲ (بازنویسی تست‌های قدیمی):** مجوز تغییر آن فایل‌های تست قدیمی داده شود تا برای `user_id` غیرمهمان، نشست بسازند/بفرستند یا از `user_default` استفاده کنند.

**لطفاً انتخاب کنید: گزینه‌ی ۱ یا گزینه‌ی ۲؟**

### Q2 (پیش‌نیاز AC4a) — اجرای `scripts/audit_user_ids.py` روی `server360`
چون داده‌ی واقعی `alerts_data.json` سرور در کانتینر وجود ندارد، لطفاً این دستور فقط‌خواندنی را روی `server360` اجرا کنید و خروجی (ماسک‌شده) را بفرستید تا قبل از AC4a تصمیم بگیرید شناسه‌های قدیمی (اگر وجود دارند) حذف شوند یا به `user_default` منتقل شوند:
```bash
python3 scripts/audit_user_ids.py
```

### Q3 (تأیید طراحی لینک روش دوم — بند ۳.۳ و AC6b)
برای اتصال روش ورود دوم روی همان endpointهای `/api/auth/google` و `/api/auth/telegram/poll`، هدر اختیاری `Authorization: Bearer <session>` پشتیبانی شده است (اگر ارسال شود هویت به حساب جاری وصل می‌شود و در تعارض `409 {"status": "already_linked"}` برمی‌گرداند؛ اگر ارسال نشود ورود عادی انجام می‌شود). لطفاً تأیید کنید این طراحی مورد تأیید است.

### اجرای `pytest` و PRهای لازم برای AC1–AC3b روی `server360`
1. **فایل‌های PR-gated تغییریافته تا اینجا** (باید روی برنچ جدا و PR باشند، مستقیم روی `main` نه):
   - AC2a: `requirements.txt`، `server.py`
   - AC2b: `app/security.py`
   - AC3b: `app/notifier/telegram.py`
2. **دستورهای اجرا روی `server360`:**
```bash
pip install -r requirements.txt
IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests/test_accounts_store.py tests/test_auth_google.py tests/test_auth_session.py tests/test_auth_telegram.py tests/test_telegram_login_handler.py
IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests
```

---

## CHECKPOINT 5 — COMPLETED (GREEN)
Owner confirmed `RESULT : GREEN` at CHECKPOINT 5 after documentation/audit phases **F1, F2 (skipped), G1, G2, G3, G4, G5** (zero product code modified since **CP4** commit `7edda00`, where PC Flutter passed `675/0/0` with 0 analyzer issues and `server360` pytest passed GREEN).
- `docs/phase_reports/FINAL_SUMMARY.md` is now complete.
- Group H (iOS) remains **LOCKED / NOT STARTED** until you explicitly say `"start iOS"`.

### Pre-Release Owner Action Items (`NEEDS_USER` / Before Store Release)
1. **Phase G1 (`NEEDS_USER`) — Pre-Release Key Rotation (`docs/KEY_ROTATION_RUNBOOK.md`):**
   - Execute the runbook on `server360`, `aegkala.com`, Firebase/Telegram, and GitHub (plus enable branch protection on `main`) before cutting the public store build.
2. **Phase G3 (`NEEDS_USER`) — TSETMC Licensing Review (`docs/TSETMC_USAGE_NOTES.md`):**
   - Review the factual endpoints/cadence/caching/redistribution sheet to resolve any TSETMC permission/licensing requirement before wide launch.
3. **Phase G4 (`NEEDS_USER`) — Live Crypto Soak Date Check on `server360` (`docs/phase_reports/G4.md`):**
   - Because this container has no `.git` history or live `server360` logs, run the read-only `git log` / `grep '^CRYPTO_' .env` / `zgrep server.log*` / `/api/status` commands in `docs/phase_reports/G4.md` on `server360` to confirm exact `T_cutover + 14d` / `28d` eligibility before removing any legacy crypto fallbacks.
4. **Phase G5 (`docs/RELEASE_CHECKLIST.md`) — Release Build Decisions & Blockers:**
   - Replace `signingConfigs.debug` in `android/app/build.gradle` with a release `.jks` keystore (+ 2 offline backups).
   - Confirm final `applicationId` (`com.example.bitcoin_checker` vs custom domain package ID) before generating release Firebase config.
   - Supply live `API_KEY`, `PRIVACY_POLICY_URL`, `TERMS_URL`, and `SUPPORT_EMAIL` via `--dart-define` when running `flutter build appbundle --release`.
5. **Phase F1 (Optional non-blocking polish):**
   - Confirm whether Share Studio cards should unify `"Alarmer"` vs `"AlertG"` and `@aegkalair_bot` vs `@Profi_car_bot`.

---

## CHECKPOINT 4 — COMPLETED (GREEN)
- PC Flutter (`check.ps1`, commit `7edda00`): `analyze: No issues found`, `test: +675 passed, 0 skipped, 0 failed` (36s) — **GREEN**
- Server (`server360`): **GREEN** (`tests/test_market_next_open_utc.py` passed)
- Reminder: Phase E1 touched `app/models.py` and `app/routes/alerts.py` (PR-only files under Section 0.2 — keep on a separate PR branch when merging to `main`).

---

## CHECKPOINT 3 — COMPLETED (GREEN)
- PC Flutter (`check.ps1`, commit `55e6318`): `analyze: No issues found`, `test: +665 passed, 0 skipped, 0 failed` (39s) — **GREEN**
- Server (`server360`): `1061 passed, 1 skipped, 0 failed` — **GREEN**
- Phase D1 (`NEEDS_USER` when ready for release): `AppConfig.privacyPolicyUrl`, `AppConfig.termsUrl`, and `AppConfig.supportEmail` in `lib/core/config.dart` remain `''` by default (hiding those rows) until you supply the production URLs and support email.

---

## CHECKPOINT 2 — COMPLETED (GREEN)
- Server (`server360`): `1058 passed, 1 skipped, 0 failed` — **GREEN**
- PC Flutter (`check.ps1`): `analyze: No issues found`, `test: +656 passed, 0 skipped, 0 failed` — **GREEN**
- Reminder: C1+C2 touched `app/routes/alerts.py` (PR-only file) and Owner 2-phone transfer smoke test remains in checklist.

---

## CHECKPOINT 1 — COMPLETED (GREEN)
- Server (`server360`): `1041 passed, 1 skipped, 8 warnings, 48 subtests passed in 80.01s` — **GREEN**
- PC Flutter (`check.ps1`, commit `20fc523`): `analyze: No issues found`, `test: +646 passed, 0 skipped, 0 failed` (36s) — **GREEN**

---

## Phase A2 (`NEEDS_USER`) — Read-only inspection of `~/venv_verify` and `~/.trash` on `server360`

Neither path is referenced anywhere in the repository (`run_server.sh` uses system `python3`). Because they exist only on `server360` outside the repo, please run these read-only commands on `server360` and share the output before deciding whether to remove them:

```bash
du -sh ~/venv_verify ~/.trash 2>/dev/null || true
ls -la ~/venv_verify ~/.trash 2>/dev/null | head -n 40
ps aux | grep -E 'venv_verify|python' | grep -v grep
crontab -l 2>/dev/null | grep -E 'venv_verify|trash' || true
```

---

## Phase A4 (Optional veto) — Subscription UI hidden behind `ENFORCE_SUBSCRIPTION`

Per the Master Plan default decision, `SettingsPage` ("اشتراک و پلن‌ها" + header tier badge) and the home-widget `openSubscriptionPlans` deep link are hidden when `ENFORCE_SUBSCRIPTION=false` (default release build), while all code and tests remain intact and re-enable cleanly under `--dart-define=ENFORCE_SUBSCRIPTION=true`.
- **Confirm or veto:** Let us know if you want to keep this default (recommended for Play Store / Bazaar review) or revert it.
