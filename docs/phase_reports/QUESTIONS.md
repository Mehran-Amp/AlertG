# Owner Questions & Action Items (Consolidated)

This file tracks all items requiring the project owner's confirmation, verification, or server-side execution across phases.

---

## Account System (Section A: AC1–AC4c تکمیل و CHECKPOINT-S GREEN — شروع بخش B از AC5a)

- **نتیجه‌ی نهایی Section A روی `server360` (تأیید مالک):** همه‌ی تست‌های سرور سبز؛ و `curl` با تنها `X-API-Key` برای مسیر غیرمهمان `403 {"detail":{"status":"auth_required"}}` و برای مسیر مهمان `200 []` برگرداند (ثبت‌شده در `CHECKPOINT_S.md`).
- **نتیجه‌ی PC فلاتر (`e55dbe3`):** `check.ps1 -SkipPull` ← **`analyze: No issues found`, `+725 passed, 0 skipped, 0 failed`** (**GREEN**).

### Q1 — تست‌های موجود با `user_id` غیرمهمان بدون session (**RESOLVED — Option 1 accepted**)
مالک گزینه‌ی ۱ را تأیید کرد: `AUTH_ENFORCE=1` در سرور پیش‌فرض است و `tests/conftest.py` برای تست‌های قدیمی غیرحساب `AUTH_ENFORCE=False` تنظیم می‌کند، در حالی که `test_alerts_session_guard.py`، `test_account_claim_rebind.py` و `test_user_device_session_guard.py` با `AUTH_ENFORCE=True` اجرا می‌شوند.

### Q2 — ممیزی `scripts/audit_user_ids.py` روی `server360` (**DONE**)
خروجی واقعی روی `server360`: `Total alerts: 3, guest: 3, legacy non-guest IDs: 0`. هیچ شناسه‌ی قدیمی غیرمهمانی روی دیسک نیست.

### Q3 — حالت لینک روش دوم روی `/api/auth/google` و `/api/auth/telegram/poll` (**APPROVED & READY**)
تأییدشده توسط مالک و در بخش A (`app/routes/auth.py`) پیاده‌سازی شده است: وقتی هدر `Authorization: Bearer <session_token>` ارسال شود، روش جدید به حساب جاری لینک می‌شود (`200 {"status": "linked", ...}`) یا در صورت تعلق به حساب دیگر `409 {"status": "already_linked"}` برمی‌گرداند.
- **یادداشت `AC6b` (حذف روش ورود دوم):** در `AC6b` حذف آخرین روش ورود هم در UI و هم در `AuthService.unlinkProvider` غیرفعال است. در سرور، تابع `accounts.unlink_identity` از `AC1` وجود دارد اما مسیر HTTP `DELETE /api/account/providers/{provider}` در `AC2b` تعریف نشده بود؛ برای رعایت مرز فازها، در `AC6b` به فایل‌های سرور دست زده نشد و اگر مالک بخواهد جداکردن روش دوم از طریق سرور هم فعال شود، با اجازه‌ی مالک در یک کامیت کوچک سرور به `app/routes/auth.py` اضافه خواهد شد.

### Q4 — ارسال‌نشدن پیام آلارم در ربات تلگرام پس از ورود با Telegram (مشاهده‌ی واقعی در `CHECKPOINT-P`) — **RESOLVED**
- **تصمیم مالک:** ورود با تلگرام برای همه‌ی کاربران (از جمله مهمان/رایگان) آزاد می‌ماند، اما ارسال هشدارهای قیمتی از طریق ربات تلگرام فقط در صورتی هنگام ورود با تلگرام خودکار فعال می‌شود که پلن اشتراک کاربر اجازه‌ی اعلان تلگرام داشته باشد (`SubscriptionPolicy.checkTelegram` / در بتای فعلی برای تمام کاربران واردشده مجاز و پس از فعال‌شدن paywall برای پلن `Free` مسدود).
- **پیاده‌سازی انجام‌شده:** در `app/routes/auth.py`، `app/routes/user.py`، `AuthService`، `SettingsService`، `TelegramSettingsPage`، `ServerAlertService` و `lib/main.dart` بدون تغییر فایل‌های PR-gated پیاده‌سازی و با `test/telegram_auth_alerts_policy_test.dart` و `tests/test_auth_telegram.py` پوشش داده شد.

### Q5 — توقف طبق قانون ۱۰ برای بخش C (`AC7a` و `AC7b`) — **RESOLVED**
- **تصمیم مالک:** تأیید اجرای کامل بخش C (`AC7a` و `AC7b`).
- **پیاده‌سازی انجام‌شده:** فایل‌های دوزبانه‌ی مستقل `docs/privacy_policy.html`، `docs/terms.html` و `docs/delete_account.html` ایجاد و `docs/STORE_DATA_SAFETY.md` به‌روزرسانی شدند؛ همچنین `AppConfig.supportEmail = 'mehran.aminpoor@gmail.com'` و `AppConfig.deleteAccountUrl` (خالی تا دریافت آدرس `aegkala.com`) به بخش «درباره» و `test/about_links_test.dart` متصل شدند.

### یادآوری‌های پیش از AC5c / بخش C
- برای بخش A روی شاخه‌های جداگانه (PR-gated): `requirements.txt`، `server.py`، `app/security.py`، `app/notifier/telegram.py`، `app/routes/alerts.py`.
- برای بخش B روی شاخه‌های جداگانه (PR-gated): `pubspec.yaml` (`flutter_secure_storage` در AC5a، `google_sign_in` در AC5c، و در صورت نیاز `url_launcher` در AC5d).
- مقادیر واقعی پیش از فعال‌سازی نهایی AC5c / بخش C از مالک لازم خواهد بود: `GOOGLE_CLIENT_IDS` / `GOOGLE_SERVER_CLIENT_ID`، `TELEGRAM_BOT_USERNAME`، نام نهایی `applicationId` + SHA-1 کیستور release، و آدرس‌های `aegkala.com` برای حقوقی.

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
