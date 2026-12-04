# Owner Questions & Action Items (Consolidated)

This file tracks all items requiring the project owner's confirmation, verification, or server-side execution across phases.

---

## CHECKPOINT 3 (Required before starting Group E)

1. **PC — Run Flutter analyzer + tests:**
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\check.ps1
   ```
   Paste the `SUMMARY` block (including passed/skipped/failed counts; `test/about_and_delete_data_test.dart` adds 9 new tests).

2. **`server360` — Pull & run server test suite:**
   ```bash
   IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests
   ```
   Paste the final summary line (`tests/test_device_erase.py` adds 3 new tests for `POST /api/device/erase`).
   *(Note: Phase D2 added a new route module `app/routes/device_erase.py` and did **not** touch `app/engine/checker.py`, `app/storage.py`, or `app/routes/alerts.py`.)*

3. **Phase D1 (`NEEDS_USER` when ready for release):**
   - What values should be set for `AppConfig.privacyPolicyUrl`, `AppConfig.termsUrl`, and `AppConfig.supportEmail` in `lib/core/config.dart` (or passed via `--dart-define`)?
   - Until provided, all three values default to `''` and their rows stay hidden in Settings → "درباره و قوانین", while the App Version row (`3.7.0+35`) is displayed.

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
