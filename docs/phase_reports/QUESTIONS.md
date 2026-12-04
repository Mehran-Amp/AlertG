# Owner Questions & Action Items (Consolidated)

This file tracks all items requiring the project owner's confirmation, verification, or server-side execution across phases.

---

## CHECKPOINT 2 (Required before starting Group D)

1. **Separate PR for Server C1 + C2 (PR-ONLY rule):**
   - Because Phase C2 adds a minimal 409 hook to `app/routes/alerts.py`, please put these server files in a **separate PR** (do NOT push directly to `main`):
     - `app/storage_transfer.py`
     - `app/routes/transfer.py`
     - `app/routes/alerts.py`
     - `server.py`
     - `tests/test_transfer.py`

2. **`server360` — Run server test suite:**
   ```bash
   IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests
   ```
   Paste the final summary line (passed / skipped / failed).

3. **PC — Run Flutter analyzer + tests:**
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\check.ps1
   ```
   Paste the `SUMMARY` block (including passed/skipped/failed counts).

4. **Two real phones smoke test (after deploying C1+C2 to `server360`):**
   - Phone A (old): has ≥1 active alert (optionally with Telegram linked) → Settings → «انتقال به گوشی جدید» → «ساخت کد» → verify 8-char code (`XXXX-XXXX`), 10-minute countdown, and Copy button.
   - Phone B (new): Settings → «انتقال به گوشی جدید» → enter code (try lowercase/spaces/dashes) → «دریافت با کد» → verify «N هشدار منتقل شد» and alerts appear immediately (any existing alert on Phone B stays intact, and Telegram link on moved alerts still works).
   - Phone A (old): resume/trigger sync → verify local rules are cleared, one-time dialog «هشدارها به گوشی جدید منتقل شدند» appears once, and triggering an alert sends **1 notification only** (to Phone B, zero to Phone A).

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

---

## Upcoming (Group D — needed after Checkpoint 2 is GREEN)

- Privacy Policy URL (`privacyPolicyUrl`), Terms of Use URL (`termsUrl`), and Support Email (`supportEmail`) for Phase D1 (`lib/core/config.dart`). (Empty by default hides those rows until supplied.)
