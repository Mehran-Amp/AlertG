# REL14c — Revert Session Revocation on Sign-In

## Scope Completed
- Removed both `await accounts.revoke_all_sessions(acct_id)` calls from `app/routes/auth.py` (one in `auth_google` and one in `auth_telegram_poll`, immediately before `accounts.create_session(...)`).
- Restored previous session behavior in the tests touched by commit `1b5f2e0`:
  - `tests/test_account_claim_rebind.py`: restored old Phone A sync assertion to `409 {"status": "transferred"}` (removed the extra guest `FCM_A` assertion added in `1b5f2e0`).
  - `tests/test_auth_google.py`: verified the previous session token still returns `200` (not `401`) on `GET /api/account` after a second Google sign-in.
  - `tests/test_auth_telegram.py`: renamed `test_second_telegram_login_revokes_previous_session` to `test_second_telegram_login_keeps_previous_session_valid` and asserted `200` (not `401`) on `GET /api/account` for the previous session token after a second Telegram sign-in.
- Did **not** modify `app/routes/alerts.py`, `app/engine/checker.py`, or any other file.

## Changed Files
### Modified
- `app/routes/auth.py`
- `tests/test_account_claim_rebind.py`
- `tests/test_auth_google.py`
- `tests/test_auth_telegram.py`

### Created
- `docs/phase_reports/REL14c.md`

### Untouched (Verified)
- `app/routes/alerts.py`
- `app/engine/checker.py`

## Verification Performed in Container
- `python3 -m py_compile` passed on all 4 modified Python files.
- Confirmed `revoke_all_sessions` no longer appears in `app/routes/auth.py`.

## Environment Limits & Command to Run on Server
This container does not have `.git`, `fastapi`, or `pytest` installed, so `git pull origin main` and the full pytest suite could not be executed here. Run on `server360`:

```bash
git pull origin main
IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests
```

## Follow-Up Notes (Not Performed)
- **Legal/policy alignment:** Because new logins no longer revoke previous device sessions (only `is_token_transferred` returns `409` on alert sync for the old FCM token), review `docs/privacy_policy.html` and `docs/terms.html` (section 3) and `docs/DATA_SAFETY_AUDIT.md` to ensure wording matches multi-session behavior rather than promising automatic sign-out on a second device.
- **Prior phase note:** `docs/phase_reports/TG-FREE1_AND_UI_CMP.md` still reflects commit `1b5f2e0`'s earlier single-device login note; leave as historical record or note superseded by `REL14c`.
