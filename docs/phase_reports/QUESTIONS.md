# Owner Questions & Action Items (Consolidated)

This file tracks all items requiring the project owner's confirmation, verification, or server-side execution across phases.

---

## CHECKPOINT 4 (Required before starting Group F & Group G)

1. **PC — Run Flutter analyzer + tests:**
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\check.ps1
   ```
   Paste the `SUMMARY` block (`test/phase39_next_open_countdown_test.dart` adds 10 new unit/widget tests for E2–E5).

2. **`server360` — Run server test suite:**
   ```bash
   IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests
   ```
   Paste the final summary line (`tests/test_market_next_open_utc.py` adds 7 new tests for E1).
   *(Note: Phase E1 touches `app/models.py` and `app/routes/alerts.py`, which are PR-gated files under Section 0.2 — keep E1 on a separate PR branch when merging to `main`.)*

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
