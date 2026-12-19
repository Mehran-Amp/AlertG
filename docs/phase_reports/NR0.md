# NR0 — Read-only Delivery & Device Health Report (`scripts/delivery_report.py`)

- **New files only (no changes to `app/` or `INDEX.md`):**
  - `scripts/delivery_report.py`
  - `tests/test_delivery_report.py`
  - `docs/phase_reports/NR0.md`
- **Dependencies:** Python standard library only; strictly read-only; zero network calls.
- **Git / `git diff --stat`:** This container has no `.git`, so `git diff --stat` and `git pull origin main` cannot be run here. Expected commit contains only the 3 new files above.

## Summary of Implementation

### 1. `scripts/delivery_report.py`
CLI: `python3 scripts/delivery_report.py --dir <path> [--hours N] [--now <epoch>]`
- **Journal (`delivery_journal.json`):**
  - Matches `app/notifier/journal.py` schema (`state`, `queued_at`, `sent_at`, `acked_at`, `telegram_fallback_sent`).
  - Reports **Overall** and **Night (23:00–07:00 server local time, by `queued_at`)**: total count, `state` distribution, `unacked`, `telegram_fallback_sent`, and for `acked` entries with valid numeric `sent_at` and `acked_at`: `<=10s`, `10s-60s` (with cumulative `<=60s`), `>60s` counts & percentages, plus `avg`, `median`, and `p95` (nearest-rank matching `journal.py`).
  - Skips entries outside `[now - hours*3600, now]`, missing `queued_at`, or non-dict entries with clear filter counts.
- **Outbox (`fcm_outbox.json`):**
  - Matches `app/notifier/outbox.py` schema (`resend_count`, `expires_at`).
  - Counts active entries (skipping entries with `expires_at <= now` and non-dict entries) and prints `resend_count` distribution.
- **Devices (`device_health.json`):**
  - Matches `app/routes/devices.py` schema (`received_at`, `battery_unrestricted`, `fgs_running`, `notifications_enabled`, `app_version`).
  - Identifies each device solely by the first 8 hex chars of `sha256(user_id.strip().lower())`.
  - Labels devices with heartbeat age `> 45m` (`SILENT_DEVICE_AGE_SECONDS = 2700`) as `[SILENT]`.
- **Privacy & Safety:**
  - Never prints raw `user_id`, `chat_id`, token, email, or `fcm_token_tail` (even in error messages; JSON errors print only `lineno`/`colno`).
  - Missing, empty, unreadable, corrupted JSON, or non-object root files print a clear status line and exit cleanly (`0`). Invalid `--dir`, `--hours <= 0`, or non-finite `--now` exit with code `2`.

### 2. `tests/test_delivery_report.py`
Covers 7 test cases (`unittest.TestCase`, compatible with `pytest`):
- Missing files do not crash
- Empty, corrupted JSON, and non-object root files do not crash
- Empty `{}` JSON objects
- Journal stats with `--hours 24`, night bucket (`23:00–07:00`), `null` fields, missing `sent_at`, out-of-window entries, missing `queued_at`, and non-dict entries
- Outbox active count, expired/invalid skipping, `resend_count` distribution, and no PII leak
- Device hashing (`sha256[:8]`), `[SILENT]` threshold (`>45m`), `null` fields, and strict PII redaction (`user_id`, email, `fcm_token_tail`)
- Invalid CLI arguments return exit code `2`

## Verification

- **Container (`python3 -m py_compile` + `python3 -m unittest` — `pytest` and `.git` are not installed in this container):**
  - `Ran 7 tests in 0.014s` — `OK`
- **To run on `server360` after commit/push from PC:**
  ```bash
  cd /home/aisocial/b
  git pull origin main
  pytest -q tests/test_delivery_report.py
  python3 scripts/delivery_report.py --dir /home/aisocial/b --hours 24
  ```
- **Operational note:** Because `delivery_journal.json` has a 24h TTL, run the report the morning after the overnight test (and save a copy: `cp delivery_journal.json ~/journal_YYYYMMDD.json`).
