# TG-FREE1b — Verification Tests for `TG-FREE1_alerts.diff` & `TG-FREE1_checker.diff`

## Summary
- Added `tests/test_telegram_free_quota.py` covering all 8 required scenarios across both `TG-FREE1_alerts.diff` and `TG-FREE1_checker.diff`.
- Neither patch was applied to `app/`. Both `app/routes/alerts.py` and `app/engine/checker.py` remain unchanged in the workspace.
- Both patches were applied strictly to a temporary scratch copy in `/tmp` for verification.
- Existing tests (including `tests/test_iran_bourse_messages.py`) do **not** require a patch because `TG-FREE1_checker.diff` already includes alerts outside `ALERTS_DB` in quota calculation.

## Files Created & Changed
### Created
- `tests/test_telegram_free_quota.py`
- `docs/phase_reports/TG-FREE1b.md`

### Modified
- None

### Confirmed Untouched
- `app/routes/alerts.py`
- `app/engine/checker.py`
- `tests/test_iran_bourse_messages.py`

## Test Scenarios Covered in `tests/test_telegram_free_quota.py`
- **Routes (`TestTelegramFreeQuotaRoutes`):**
  1. `test_free_first_two_telegram_alerts_succeed_third_returns_403` (also verifies editing an existing alert and creating a 3rd alert without `telegram_chat_id` remain `200`).
  2. `test_user_default_guest_behaves_like_free` (also verifies `get_entitlement` is not called for `user_default`).
  3. `test_plus_and_premium_have_no_telegram_alert_cap`.
  4. `test_allow_telegram_alerts_false_rejects_first_alert` (`403`, `limit: 0`).
  5. `test_get_entitlement_exception_fails_open_on_create`.
- **Checker (`TestTelegramFreeQuotaChecker`):**
  6. `test_free_sends_only_two_oldest_by_created_at_then_id` (covers both `created_at` ordering and `id` tie-breaking).
  7. `test_firing_one_shot_alert_counted_even_when_is_active_false`.
  8. `test_alert_outside_alerts_db_is_counted` (empty `ALERTS_DB`, newer orphan capped, older orphan wins slot).
  9. `test_plus_and_premium_unlimited_delivery`.
  10. `test_user_default_guest_capped_like_free`.
  11. `test_allow_telegram_alerts_false_blocks_all_delivery`.
  12. `test_get_entitlement_exception_fails_open`.

## Test Results (Without Patches vs With Patches)

> **Container environment note:** `fastapi`, `httpx`, `pydantic`, `starlette`, `pytest`, `patch`, and `.git` are not installed in this container. Full `TestClient` execution could not run here; instead, `tests/test_telegram_free_quota.py` was verified with `py_compile`, both unified diffs were applied strictly (exact context matching) to a `/tmp` scratch copy of `app/`, both patched scratch files passed `py_compile`, and all 12 exact scenario checks were executed directly against the extracted patch functions/guards from unpatched vs patched scratch source.

### Without patches (`app/` unmodified) — **2 passed, 10 failed**
- `routes.free_first_two_ok_third_403`: **FAIL** (`expected 403 telegram_alert_limit`)
- `routes.user_default_like_free`: **FAIL** (`expected 403 for guest`)
- `routes.plus_premium_unlimited`: PASS (no cap exists without patches)
- `routes.allow_telegram_false_403`: **FAIL** (`expected 403 when disabled`)
- `routes.entitlement_exception_fail_open`: PASS (no cap exists without patches)
- `checker.free_two_oldest_by_created_at_id`: **FAIL** (`_resolve_telegram_chat_id_for_alert missing`)
- `checker.firing_oneshot_is_active_false`: **FAIL** (`_resolve_telegram_chat_id_for_alert missing`)
- `checker.alert_outside_alerts_db`: **FAIL** (`_resolve_telegram_chat_id_for_alert missing`)
- `checker.plus_premium_unlimited`: **FAIL** (`_resolve_telegram_chat_id_for_alert missing`)
- `checker.user_default_like_free`: **FAIL** (`_resolve_telegram_chat_id_for_alert missing`)
- `checker.allow_telegram_false_blocked`: **FAIL** (`_resolve_telegram_chat_id_for_alert missing`)
- `checker.entitlement_exception_fail_open`: **FAIL** (`_resolve_telegram_chat_id_for_alert missing`)

### With both patches applied to `/tmp` scratch copy — **12 passed, 0 failed**
- All 12 scenarios: **PASS**.

## Observations (Reported Only, Not Changed)
1. `POST /api/alerts/sync` is not gated by `max_telegram_alerts` in `TG-FREE1_alerts.diff`; only `POST /api/alerts` rejects the 3rd Telegram alert with `403`, while `TG-FREE1_checker.diff` enforces the 2-alert delivery cap at trigger time.
2. Creating a 3rd alert with `telegram_chat_id=None` while `USER_PROFILES_DB[uid]` already has a connected `telegram_chat_id` still returns `200` and triggers the registration confirmation message in `app/routes/alerts.py` (trigger-time delivery remains capped by `TG-FREE1_checker.diff`).
3. In `TG-FREE1_checker.diff`, `user_prof.get("telegram_chat_id")` is checked against the firing alert's `user_prof` (safe because candidates are already filtered by `owner_lower`).

## Server Verification Command
Run on `server360` (with both patches applied):
```bash
IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests
```
