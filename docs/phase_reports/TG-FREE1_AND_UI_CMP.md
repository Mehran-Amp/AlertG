# TG-FREE1, Single-Device Login, & UI-CMP Phase Report

## Scope Completed
1. **Single-Device Login Enforcement (`REL14a` finding #2)**
   - `app/routes/auth.py`: calls `await accounts.revoke_all_sessions(acct_id)` immediately before `await accounts.create_session(acct_id, fcm_token=clean_fcm)` on the **non-linking sign-in paths** of both `auth_google` and `auth_telegram_poll`.
   - Identity-linking requests (`active_session_acct` set) return early before revocation so the active device session stays valid.
   - No raw `session_token` or `purchase_token` values are logged.

2. **`TG-FREE1`: Up to 2 Telegram Alerts on Free Tier**
   - `app/plans_config.py`: set `free.allow_telegram_alerts = True`, added `max_telegram_alerts` (`free: 2`, `plus: None`, `premium: None`), and added validation in `validate_tier_patch` (`None` or int `0..500`, rejects booleans and out-of-range ints).
   - `lib/features/subscription/models/subscription_tier.dart`: added `maxTelegramAlerts` (`int?`), `hasUnlimitedTelegramAlerts`, `fromJson`/`toJson` support, and updated defaults (`free`: `allowTelegramAlerts: true, maxTelegramAlerts: 2`; `plus`/`premium`: `null`).
   - `lib/features/subscription/services/subscription_policy.dart`: added optional `int? currentTelegramAlertCount` to `SubscriptionPolicy.checkTelegram(...)` and enforced `ent.maxTelegramAlerts` when non-null.
   - **PR-gated patches delivered (source files NOT modified):**
     - `docs/patches/TG-FREE1_alerts.diff` (for `app/routes/alerts.py` — returns HTTP `403 {"status": "telegram_alert_limit", "limit": N}` when active Telegram alerts exceed tier quota).
     - `docs/patches/TG-FREE1_checker.diff` (for `app/engine/checker.py` — caps Telegram delivery to the earliest `N` active alerts per user on both market and macro trigger paths).

3. **`UI-CMP`: Quick Compare Card & Free Telegram Row**
   - `lib/features/subscription/pages/subscription_plans_page.dart`:
     - Added `_buildQuickCompareCard` (`Key('sub_quick_compare_card')`) at the top above the hero and full 11-row spec table, dynamically comparing **Plus vs Premium** on active alerts (`25` vs `50`), Bourse queue alerts, and crypto speed (`30s` vs `2s`).
     - Updated `telegramLabel` to display `sub_val_tg_free` (`{count}`) when `ent.maxTelegramAlerts != null`.
   - Added 5 new localization keys (`sub_val_tg_free`, `sub_cmp_title`, `sub_cmp_alerts`, `sub_cmp_bourse_queue`, `sub_cmp_crypto_speed`) across all 10 locale files (**719 keys total**, 100% parity).

## Changed Files
### Modified (non-PR-gated)
- `app/routes/auth.py`
- `app/plans_config.py`
- `lib/features/subscription/models/subscription_tier.dart`
- `lib/features/subscription/services/subscription_policy.dart`
- `lib/features/subscription/pages/subscription_plans_page.dart`
- `lib/core/localization/locales/{ar,ckb,de,en,es,fa,fr,ru,tr,zh}.dart`
- `tests/test_auth_google.py`
- `tests/test_auth_telegram.py`
- `tests/test_account_claim_rebind.py`
- `tests/test_plans_config.py`
- `test/subscription_tiers_test.dart`
- `test/subscription_policy_account_test.dart`
- `test/telegram_auth_alerts_policy_test.dart`
- `test/plan_config_service_test.dart`

### Created
- `docs/patches/TG-FREE1_alerts.diff`
- `docs/patches/TG-FREE1_checker.diff`
- `docs/phase_reports/TG-FREE1_AND_UI_CMP.md`

### PR-Gated Files Confirmed Untouched
- `app/routes/alerts.py`
- `app/engine/checker.py`

## Verification Performed in Container
- `python3 -m py_compile` passed on all 6 modified Python files (and on temp patched copies of `alerts.py` and `checker.py`).
- Direct unit test of `_resolve_telegram_chat_id_for_alert` passed for firing One-Shot Free alerts (1st & 2nd delivered, 3rd blocked on Free, 3rd delivered on Plus).
- `IRAN_BOURSE_ENABLED=0 python3 -m unittest tests/test_plans_config.py` passed (`6 tests, OK, skipped=1`).
- 10-locale parity script passed (`10 files × 719 keys`, 0 duplicates, 0 empty values, exact placeholder match).
- Brace/paren/bracket balance scanner passed on all modified Dart files.

## Environment Limits & Owner Verification Commands
This container does not have `.git`, `flutter`, `dart`, `pwsh`/`powershell`, `fastapi`, or `pytest` installed. Run these checks before merging:

- **Windows PC (Flutter):**
  ```powershell
  .\check.ps1 -SkipPull
  ```
- **Server / Python backend:**
  ```bash
  IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests
  ```
- **Optional PR-gated patch application (after review):**
  ```bash
  git apply --check docs/patches/TG-FREE1_alerts.diff docs/patches/TG-FREE1_checker.diff
  git apply docs/patches/TG-FREE1_alerts.diff docs/patches/TG-FREE1_checker.diff
  ```

## Notes
- In `tests/test_account_claim_rebind.py`, old Phone A's sync now expects `401 {"detail": {"status": "session_invalid"}}` because single-device login revokes the previous session token before `is_token_transferred` runs; a separate unauthenticated assertion confirms `FCM_A` still triggers `409 {"status": "transferred"}`.
- Double-check fixes applied:
  - `test/plan_config_service_test.dart`: updated `find.text('30')` from `findsOneWidget` to `findsWidgets` (now shown in both quick compare card and hero metric pill).
  - `docs/patches/TG-FREE1_checker.diff`: included the currently firing alert even after One-Shot logic sets `is_active = False` earlier in the trigger handler.
  - `docs/patches/TG-FREE1_alerts.diff`: moved `_max_telegram_alerts_for_user` cleanly above `create_alert`.
  - `lib/features/subscription/pages/subscription_plans_page.dart`: treated `maxTelegramAlerts == 0` as `sub_val_none` (`included: false`).
