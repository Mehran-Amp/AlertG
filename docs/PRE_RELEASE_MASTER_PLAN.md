# ANI PriceAlert — Master Plan before public release (Phases 39–45, 28)

Owner: project manager (Persian speaker). Reviewer: Claude (reads the reports at the end).
Executor: the programmer. Read this whole file once, then work phase by phase **in the order below**.

---------------------------------------------------------------------

## 0. Working rules (apply to every phase)

### 0.1 Scope and isolation
1. Do **only** what the current phase says. Anything extra (new features, refactors, UI changes, new packages) is forbidden unless the phase allows it. If you find something worth doing, write it under "Surprises / follow-ups" in the phase report and do NOT do it.
2. Markets stay isolated. Never change code that belongs to another market (crypto, global stocks, forex/Bonbast, Iranian Bourse) unless the phase explicitly names that file and that branch of the code.
3. Never change behavior of existing alerts, prices, notifications or sync unless the phase says so. Every phase that touches shared code needs a "pin test" proving the old behavior is unchanged.

### 0.2 Files that require a Pull Request (no direct push to main)
`app/engine/checker.py`, `app/storage.py`, `app/routes/alerts.py`, `app/models.py`, and any change to authentication, keys, or the sync protocol. Everything else may be pushed directly to `main` **after the tests below pass**.

### 0.3 Tests before every push (mandatory, real output only)
- Server: `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests` — paste the final line (passed / skipped / failed). If skipped is higher than 1, explain why (baseline is: 1 intentional skip).
- Flutter: `flutter analyze --no-pub lib test` and `flutter test --no-pub`.
  If Flutter is not installed in your environment, write **NOT RUN** (never invent a result) and list the two commands for the owner. The owner runs `check.ps1` on the PC.
- Never write "will pass on the server" or "should be green". Only what you actually ran.

### 0.4 Secrets (absolute rule)
Never write, print, log, commit or paste any real secret: API keys, admin key, gateway key, bridge token, GitHub token, SSH password, FCM service account, Telegram bot token, DeepSeek key, FCM device tokens, user chat ids. In docs, commands and tests use placeholders: `000000`=API_KEY, `111111`=ADMIN_KEY, `222222`=gateway key, `333333`=TSETMC_API_KEY, `444444`=bridge token. On servers read keys from `.env`, e.g. `K=$(grep '^API_KEY=' .env | cut -d= -f2-)`. FCM tokens may be stored only hashed (`sha256`) in new files/logs.

### 0.5 Localization
Every user-visible string must exist in all 10 locale files under `lib/core/localization/locales/` (fa, en, ar, ckb, de, es, fr, ru, tr, zh). `test/localization_parity_test.dart` must stay green. Persian text uses Persian wording; keep Latin tech terms (FCM, Telegram) as is.

### 0.6 Commit style
Small commits, one concern each, message `type(phase-ID): summary`. Trailer lines as in the existing history (Co-Authored-By + Claude-Session).

### 0.7 Stop conditions (STOP and write `NEEDS_USER` in the report, then continue with the NEXT independent phase)
- The phase needs something only the owner has (URL, email address, account, key, device, decision).
- A test fails and you cannot explain it after two honest attempts.
- The change would touch forbidden files/markets or a secret.
- Anything touching the production server, real keys or the live database. (The owner runs those steps; you only prepare scripts/runbooks.)

### 0.8 CHECKPOINTS
At every `CHECKPOINT` line below, stop and ask the owner to run: `check.ps1` on the PC (Flutter analyze + tests) and `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests` on the server, and to paste the SUMMARY. Do not continue to the next group before the owner confirms GREEN (or lists failures to fix). This prevents errors from compounding.

---------------------------------------------------------------------

## 1. Reporting protocol (so Claude can review everything at the end)

After **each** phase, push a file `docs/phase_reports/<PHASE-ID>.md` (create the folder on first use) using exactly this template, and add/update one line in `docs/phase_reports/INDEX.md`.

```
# Phase <ID> — <title>
- UTC date:
- Status: DONE | PARTIAL | BLOCKED | NEEDS_USER
- Branch / PR / commits (short SHA + subject):
- Files changed:
- Files deliberately NOT touched (that one might expect):
- What was implemented (bullets):
- Decisions and assumptions (and alternatives rejected, with reason):
- Tests added (file::name):
- Commands actually run + REAL result lines (passed/skipped/failed) — or NOT RUN (reason) + exact commands for the owner:
- How the owner can verify (commands / screens / expected result):
- Risks, known gaps, follow-ups:
- Surprises found in the code (bugs, dead code, security smells):
- Questions for the owner:
```

`INDEX.md` line format: `| ID | status | commit(s) | server tests (p/s/f) | flutter (p/s/f or NOT RUN) | needs user? |`

At the very end write `docs/phase_reports/FINAL_SUMMARY.md`: (1) table of all phases and statuses, (2) every decision taken on the owner's behalf, (3) every `NEEDS_USER` item in one list, (4) every deviation from this plan, (5) every file outside the plan that was changed, (6) a list of things you believe are still risky before release. Be honest: unknown = say unknown.

---------------------------------------------------------------------

## 2. Owner decisions already taken (do not ask again)

- Quiet hours are **app-only** (device clock), no server involvement. Telegram messages are unaffected (the app cannot control Telegram) — document this in the UI note.
- Behavior during quiet hours: the notification is **shown silently** (no sound, vibration, TTS, flash), written to history, delivery ACK still sent. Optional setting "show nothing" is NOT part of v1.
- Account sign-in (Google/Apple/email) is **not** built now. Moving to a new phone uses a **transfer code**.
- One-tap alert templates: dropped (percent-change alerts already exist).
- Technical-indicator alerts: dropped.
- Portfolio: after release. iOS: last step. Share-image: keep and verify.
- International open-time display: countdown + device-local time for global markets; countdown + Tehran time for the Tehran Bourse; countdown formatted compactly (`5h 20m`, `2d 5h`, `10d`).
- The subscription system stays **disabled** in the first release (`kSubscriptionPaywallEnforced=false`).

---------------------------------------------------------------------

## 3. The phases

### GROUP A — Safety nets and audits (no user dependency)

**A1 — real disk-quota alert (phase 32c)**
- Problem: the shared hosting quota (~2.9 GB) is not visible in `df`; it already caused `Errno 122` once.
- Do: a small module that measures real usage of the project home directory (`du`-style walk of the configured path, cached, never blocking the event loop) against `DISK_QUOTA_BYTES` (env, default 2_900_000_000). Log `[Ops][disk] used=… quota=… pct=…` every 10 minutes; at ≥85 % send the existing admin Telegram alert (same throttling style as the Bourse outage alert); at ≥95 % repeat hourly. No deletion logic.
- Files: new `app/ops/disk_quota.py` (+ one hook line where the Bourse monitor is started), new `tests/test_disk_quota.py`.
- Acceptance: unit tests with a fake directory tree and fake clock; alert throttled; module never raises; default env works with no config.

**A2 — report on `venv_verify` and `.trash` (phase 32d, report only)**
- Report sizes, who creates them, whether anything references them, and a recommendation. Do not delete anything.

**A3 — recent-feature safety audit (report only)**
- For the recently added Bento widget, Persian-digit option, daily alert interval, silent mode and subscription code: list what is reachable by users in the release build. Specifically confirm that no UI path shows prices/paywall/"buy" buttons while `kSubscriptionPaywallEnforced=false`. If the subscription plans page is reachable, report exactly how (menu, widget deep link). **Do not change it** — decision is below (A4).

**A4 — hide the subscription surface (default decision; the owner may veto)**
- If A3 shows the plans page is reachable while billing is unavailable, make it unreachable in release builds (feature flag), keeping all code. Pin test: with the flag off, no navigation route/entry shows the plans page; with `ENFORCE_SUBSCRIPTION=true` the old behavior returns.
- Reason: store reviewers reject pages that show prices for purchases that cannot be completed.

---------------------------------------------------------------------

### GROUP B — Scheduled quiet hours (phase 40; app-only)

The existing "silent mode" (`silentModeUntilUtc`, central gate `NotificationService.enqueueCriticalAlert`) stays unchanged. Add a **scheduled** window that uses the same gate.

**B1 — model + pure logic (Dart only, no UI)**
- `AppSettings`: `quietHoursEnabled` (bool, default false), `quietStartMinutes` (0–1439, default 23:00), `quietEndMinutes` (default 07:00), `quietDaysMask` (7 bits, default all days). JSON keys written only when non-default (backward compatible, same style as other optional fields).
- Pure function `bool isQuietNow(AppSettings s, DateTime nowLocal)` in a small new file: overnight windows (start > end) supported; start inclusive, end exclusive; start == end means disabled; day-of-week refers to the day the window **starts**; uses the device's local wall clock (so DST is automatic).
- Combine with manual silent mode in one function `isSilentNow(now)` used by `enqueueCriticalAlert`. Nothing else changes.
- Tests with fake clock: same-day window, overnight window across midnight, boundaries, day mask (e.g. window starts Friday 23:00, still active Saturday 02:00), disabled, invalid values, DST jump dates (use `DateTime` values; document how you simulated the zone).

**B2 — exception for important alerts**
- `AlertRule.breakThroughQuiet` (bool, default false; JSON key only when true). The exception applies **only to scheduled quiet hours**, never to the manual silent mode (the user asked for silence explicitly).
- When a notification arrives, resolve the local rule by `alert_id` from the payload. If the id is missing or the rule is not found, treat as a normal alert (not exempt) and mention this in the report.
- Verify that the field survives the server round-trip (`raw_rule` in sync/restore). If the server drops unknown keys, report it — do NOT change `alerts.py` in this phase.
- Tests: exempt alert sounds during quiet hours; not exempt during manual silent mode; missing rule → silent.

**B3 — UI**
- In the existing sound settings page (`alarm_sound_settings_page.dart` area): section "ساعت سکوت" with enable switch, start/end time pickers, day chips, and a one-line note that Telegram messages are not affected. A switch "هشدار مهم" on the alert edit screen (`breakThroughQuiet`).
- All 10 locales; widget tests for the switch, pickers, and that settings persist.
- Respect the existing "Persian digits" option.

**CHECKPOINT 1**

---------------------------------------------------------------------

### GROUP C — Moving to a new phone with a transfer code (phase 41)

Background (verified in code): guests are `user_default`; alerts are bound to the device FCM token; on app start the guest restore (`SYNC-4`, `restoreUserAlertsFromCloud(userEmail:'user_default')`) fetches alerts by token. Google sign-in is intentionally disabled (`AUTH-OFF-1`) because the server does not verify ID tokens — do **not** re-enable it.

Danger to design against: after a transfer the old phone must not push its local alerts back (that would re-bind the alerts to the old token or create duplicates → double notifications; see the earlier duplicate-id bug).

**C1 — server: create and redeem a code (PR)**
- New route module `app/routes/transfer.py` (register with the minimum one-line change; do not edit `alerts.py` logic). Endpoints (API key protected like the others):
  - `POST /api/transfer/create` `{fcm_token}` → proves possession (the token must own ≥1 alert, else 404-style "nothing to transfer") → returns `{code, expires_in}`. Code: 8 chars from an unambiguous alphabet (no 0/O/1/I/L), single-use, TTL 10 minutes, held in memory only (a restart invalidates codes — acceptable, document it). At most one active code per token.
  - `POST /api/transfer/redeem` `{code, new_fcm_token}` → re-binds **all** alerts of the old token to the new token (same lock object the alert routes use; save to disk outside the lock as the existing code does; never leave two records with the same alert id; if the new token already has alerts, keep both). Telegram chat ids stay on the alerts so Telegram keeps working. Returns `{moved_count}`.
  - Abuse protection: max 5 wrong attempts per code and per client IP per 10 minutes (then the code is invalidated); constant-time comparison; generic error messages (do not reveal whether a code exists).
- Persist only `sha256(old_token) → {new_hash, ts}` in a new small file (new module `app/storage_transfer.py`; do not edit `storage.py`). Never store raw tokens in the new file or logs.
- Tests: happy path; expired; wrong-code lockout; reuse; two alerts with the same id; new token already has alerts; Telegram chat id preserved; tokens never appear in logs (capture logs); `/api/alerts/sync` behavior unchanged for non-transferred tokens (pin test).

**C2 — server: stop the ping-pong (PR)**
- Requests from a transferred (old) token: `POST /api/alerts/sync` and `POST /api/alerts` must answer a clear `409` with `{"status":"transferred"}` and change nothing. Implement the check in the smallest possible hook in `alerts.py` (this is why it is a PR) and cover it with tests, including: old phone mirror-sync after transfer does not re-bind or duplicate; no double notifications (count outbound sends in a fake notifier).

**C3 — app: screens and flow**
- Settings → "انتقال به گوشی جدید": button "ساخت کد" (shows the code large + countdown + copy button) and "دریافت با کد" (input field, uppercase, ignores spaces/dashes).
- After a successful redeem: call the existing guest restore, reload the repository, show "N هشدار منتقل شد". Because the new device has no baseline, the first sync must be `merge` (existing logic) — add a test that proves it.
- Old phone: when sync returns `transferred`, clear local rules, delete the sync baseline, show a one-time dialog explaining the alerts moved, and stop pushing. Never delete anything on a network error or unknown status.
- Errors: wrong/expired code, offline, rate-limited — each with its own message. 10 locales. Widget tests with a fake server client.

**CHECKPOINT 2**  (the owner also tests on two real phones — see section 5)

---------------------------------------------------------------------

### GROUP D — App store requirements (phase 42)

**D1 — "About" section**
- Add rows: Privacy Policy, Terms of Use, Support email, App version (+build).
- URLs and email come from constants in `lib/core/config.dart` (`privacyPolicyUrl`, `termsUrl`, `supportEmail`), **empty by default**; an empty value hides the row. Do not invent URLs. The owner supplies them (NEEDS_USER).
- Opening a URL: use what the project already has; if no URL-launcher exists, report instead of adding a package silently (a package addition needs the owner's OK — pinned version, state it in the report).

**D2 — "Delete all my data" (button + server endpoint)**
- Server (new route module, no edits to `storage.py`/`alerts.py` logic): `POST /api/device/erase` `{fcm_token}` removes all alerts bound to that token, any pending outbox/journal rows for that token (if there is an API for it; otherwise report precisely which files hold token data), and its transfer records. Returns counts. Idempotent. Guests share `user_default`, so never delete by user id — token only. Pin test: another device's alerts are untouched.
- App: Settings → "حذف همه‌ی داده‌های من": two-step confirmation (explains: alerts on the server, Telegram link, local data); calls the endpoint (reuse `purgeAllServerAlerts` only if it is token-scoped; otherwise the new endpoint), then wipes local rules/history/settings files, resets the FCM token and returns to first-launch onboarding. If the server is unreachable: do NOT wipe local data; show a retry message.
- 10 locales; tests for success, offline, cancel.

**D3 — `docs/STORE_DATA_SAFETY.md`**
- From a code audit (not memory): every kind of user data the app/server collects or stores (FCM token, alerts, Telegram chat id, optional email, logs, crash data), where it is stored, retention, who can access, whether sent to third parties (Firebase, Telegram, price providers), and how deletion works. This sheet feeds the Google Play "Data safety" form and the privacy policy.

**D4 — `docs/PLAY_PERMISSIONS.md`**
- List every permission and service type in `AndroidManifest.xml` with: why it is needed, which feature uses it, and whether Google Play restricts it (battery-optimization exemption, exact alarms, full-screen intents, foreground-service types, notification permission). Mark anything that may need a Play declaration form or removal. Report only; do not change the manifest.

**CHECKPOINT 3**

---------------------------------------------------------------------

### GROUP E — International "next open" and countdown (phase 39)

Owner decisions are in section 2. Rules: `market_open` stays the server's decision; the countdown is display-only; unknown or past timestamp → hide the countdown (never guess).

**E1 — server field (PR; `alerts.py` + `models.py`)**
- Add optional `market_next_open_utc: Optional[int]` (unix seconds) and `server_now_utc: Optional[int]` to `AlertPublic` only (no change to the stored Alert model, `storage.py` or `checker.py`).
- Source: Tehran Bourse → the bridge status cache already used for `next_open_fa` (same freshness rule, 900 s); other markets → `app/engine/calendar.py` helper that returns the next opening as an aware UTC datetime. Unknown/past → `None`. Old clients ignore the new fields.
- Tests: fixed timestamps across US and EU daylight-saving changes (compute both sides of each change); Tehran Bourse correct and unchanged when the cache is stale; Iranian free market (24/7) → `None`; crypto → `None`; "Iranian market unchanged" pin test; JSON output keys.

**E2 — app model + sync**
- `AlertRule.serverMarketNextOpenUtc` and `serverNowUtc` (+ clock offset = `serverNow − deviceNow` stored in memory); read in `refreshServerAlertStatuses` and restore.

**E3 — pure formatter**
- `formatCountdown(Duration)`: `<1h` → `45m`; `<24h` → `5h 20m`; `≤7d` → `2d 5h`; `>7d` → `10d`. Digits follow the Persian-digit setting. Tests for every boundary, negative/zero, large values. Unit labels localized in 10 locales (short forms).

**E4 — display**
- "Check now" message and the card line: global markets → "در ۲d ۵h دیگر · دوشنبه ۰۹:۳۰" (device local); Tehran Bourse → "… · شنبه ۰۹:۰۰ تهران". Remaining time is computed from `market_next_open_utc − (deviceNow + clockOffset)`. Missing field → the existing text.
- Widget tests with a fake clock including a wrong device clock.

**E5 — events**
- Same formatter for the market-events countdown (replace "10 روز دیگر" with `10d 6h` up to 7 days).

**CHECKPOINT 4**

---------------------------------------------------------------------

### GROUP F — Share image (phase 43)

**F1 — verification report (no code change)**
- Trace "share studio" (alert card and event card) end to end: how the PNG is produced (`toImage`), where it is saved, and the exact Android mechanism that hands it to other apps (intent / plugin / package). Answer: does it work today on a real device path? Which files/packages are involved? Is there a FileProvider config? Any privacy leak (price, symbol names, user ids in the image)?

**F2 — fix only if F1 shows it is broken or missing**
- Smallest possible change. A new dependency requires stating the package, pinned version and reason in the report, and the owner's approval (NEEDS_USER) before merging.

---------------------------------------------------------------------

### GROUP G — Release gates (phase 28)

**G1 — `docs/KEY_ROTATION_RUNBOOK.md` (phase 28a, runbook only)**
- Inventory every secret in the system (names only): API_KEY, ADMIN_KEY, gateway key, bridge token, GitHub token, SSH password, Firebase service account, Telegram bot token, DeepSeek key, probe tokens. For each: where it lives (file/env/host), what breaks when it changes, safe rotation order (zero downtime: add new → deploy → switch clients → remove old), and verification commands with placeholders. No real values anywhere. The owner executes it before any public release.

**G2 — `docs/IB17B_DECISION.md` (report only)**
- Today the app never evaluates `tsetmc` rules locally (server-only). Document the options (keep / add offline fallback), the user-visible effect when the server or bridge is down, and a recommendation.

**G3 — `docs/TSETMC_USAGE_NOTES.md` (facts only)**
- What data is taken from TSETMC, request rates, caching, what is redistributed to users, where it is cached. The owner handles the licence/permission question with this document.

**G4 — crypto soak evidence (28d, report only)**
- Check the logs/health lines since the last crypto cutover; if at least 14 days have passed, list safe cleanup candidates (fallbacks, old adapters) without deleting. Otherwise write the date when it becomes eligible.

**G5 — `docs/RELEASE_CHECKLIST.md`**
- Build/signing steps (release keystore, backup of the keystore, version bump), `ENFORCE_SUBSCRIPTION` value, `flutter build appbundle --release` command for the owner, minify/shrink (R8) and Firebase keep-rule check, crash-reporting options (privacy impact, data-safety form), Iranian store distribution notes (Cafe Bazaar/Myket: devices without Google Play Services and FCM reliability; the Telegram channel as fallback), and a final smoke test list that references `check.ps1`.

**CHECKPOINT 5**

---------------------------------------------------------------------

### GROUP H — iOS (phase 44) — **DO NOT START** until the owner says "start iOS"

When started: first **44a-0**, a report only: what is missing for an iOS build (no `ios/` folder in the repository today), Apple Developer account, Firebase iOS app + APNs key, notification sound/limits on iOS (no foreground service, no custom alarm behavior; "critical alerts" needs an Apple entitlement), the `apns` section in server FCM payloads, background-notification differences, and a TestFlight plan.

---------------------------------------------------------------------

## 4. Execution order

A1 → A2 → A3 → A4 → B1 → B2 → B3 → **CP1** → C1 → C2 → C3 → **CP2** → D1 → D2 → D3 → D4 → **CP3** → E1 → E2 → E3 → E4 → E5 → **CP4** → F1 → (F2) → G1 → G2 → G3 → G4 → G5 → **CP5** → write `FINAL_SUMMARY.md`.

Independent phases may be reordered only if a phase is blocked by `NEEDS_USER`; record it in the report.

---------------------------------------------------------------------

## 5. What the owner does (not the programmer)

- Saturday market-hours phone test (checklist B): dots, last-checked line, Check now, duplicate-notification count (phone X / Telegram Y), 10 palettes, dot turning "closed" after 12:30 Tehran.
- Merge PR #30; close PRs #21, #22; delete merged branches; weekly `~/tmp` cron (done by the reviewer on the owner's word).
- Supply: privacy-policy URL, terms URL, support email; confirm A4 (hide subscription surface); confirm Group C testing on two phones.
- Key rotation (G1) and TSETMC licence (G3) before release; protect `main` against force-push/deletion in GitHub settings.
- Run `check.ps1` at every CHECKPOINT.

---------------------------------------------------------------------

## 6. Out of scope (do not build, do not "improve")

Account sign-in, portfolio, technical-indicator alerts, bubble alerts, one-tap templates, buy/sell price split (37d), Telegram quiet hours, any iOS work before Group H is released, new payment/billing code, changes to Bonbast/Bourse/crypto fetching, new UI themes.
