# Owner Questions & Action Items (Consolidated)

This file tracks all items requiring the project owner's confirmation, verification, or server-side execution across phases.

---

## CHECKPOINT 5 — Awaiting Owner Verification (After F1–G5 Docs/Reports)
Phases **F1, F2 (skipped), G1, G2, G3, G4, G5** are documentation/audit phases only (zero product code modified since **CP4** commit `7edda00`).
Before writing `docs/phase_reports/FINAL_SUMMARY.md`, please verify CP5:
- PC (`powershell -ExecutionPolicy Bypass -File .\check.ps1`)
- Server (`IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests`)
- Group H (iOS) remains **LOCKED** until you explicitly say `"start iOS"`.

### Group F & G Action Items (`NEEDS_USER` / Pre-Release Decisions)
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
