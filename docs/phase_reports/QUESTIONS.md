# Owner Questions & Action Items (Consolidated)

This file tracks all items requiring the project owner's confirmation, verification, or server-side execution across phases.

---

## CHECKPOINT 1 (Required before starting Group C)

1. **PC — Run Flutter analyzer + tests:**
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\check.ps1
   ```
   Paste the `SUMMARY` block (including passed/skipped/failed counts).

2. **`server360` — Run server test suite:**
   ```bash
   IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests
   ```
   Paste the final summary line (passed / skipped / failed).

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

Per the Master Plan default decision, `SettingsPage` ("اشتراک و پلن‌ها" + header tier badge) and the home-widget `openSubscriptionPlans` deep link are now hidden when `ENFORCE_SUBSCRIPTION=false` (default release build), while all code and tests remain intact and re-enable cleanly under `--dart-define=ENFORCE_SUBSCRIPTION=true`.
- **Confirm or veto:** Let us know if you want to keep this default (recommended for Play Store / Bazaar review) or revert it.

---

## Upcoming (Group D — not needed until after Checkpoint 2)

- Privacy Policy URL (`privacyPolicyUrl`), Terms of Use URL (`termsUrl`), and Support Email (`supportEmail`) for Phase D1 (`lib/core/config.dart`).
