# AlertG Pre-Release Master Plan — Phase Reports Index

| ID | status | commit(s) | server tests (p/s/f) | flutter (p/s/f or NOT RUN) | needs user? |
|---|---|---|---|---|---|
| A1 | DONE | `20fc523` (CP1 GREEN) | pytest (`server360`): 1041/1/0 (GREEN) | NOT RUN (no Flutter files changed) | No |
| A2 | NEEDS_USER | report only (`docs/phase_reports/A2.md`) | NOT RUN (report only) | NOT RUN (report only) | Yes — run read-only `du`/`ls` on `server360` for `~/venv_verify` & `~/.trash` |
| A3 | DONE | report only (`docs/phase_reports/A3.md`) | NOT RUN (report only) | NOT RUN (report only) | No (fed directly into A4) |
| A4 | DONE | `20fc523` (CP1 GREEN) | NOT RUN (no server files changed) | `check.ps1` (`20fc523`): analyze 0 issues; test 646/0/0 (GREEN) | Optional veto — default Master Plan decision applied (subscription UI hidden when `ENFORCE_SUBSCRIPTION=false`) |
| B1 | DONE | `20fc523` (CP1 GREEN) | NOT RUN (app-only) | `check.ps1` (`20fc523`): analyze 0 issues; test 646/0/0 (GREEN) | No |
| B2 | DONE | `20fc523` (CP1 GREEN) | NOT RUN (app-only; `raw_rule` round-trip verified read-only) | `check.ps1` (`20fc523`): analyze 0 issues; test 646/0/0 (GREEN) | No |
| B3 | DONE | `20fc523` (CP1 GREEN) | NOT RUN (app-only) | `check.ps1` (`20fc523`): analyze 0 issues; test 646/0/0 (GREEN) | No |
| **CP1** | **GREEN** | `20fc523` | **1041/1/0 (GREEN)** | **analyze 0 issues; 646/0/0 (GREEN)** | Completed |
| C1 | DONE (PR) | CP2 GREEN | pytest (`server360`): 1058/1/0 (GREEN) | NOT RUN (server-only) | Completed (CP2 GREEN) |
| C2 | DONE (PR) | CP2 GREEN (touches `app/routes/alerts.py` — PR-only) | pytest (`server360`): 1058/1/0 (GREEN) | NOT RUN (server-only) | Completed (CP2 GREEN) |
| C3 | DONE | CP2 GREEN | NOT RUN (app-only) | `check.ps1`: analyze 0 issues; test 656/0/0 (GREEN) | 2-phone real-device smoke test by owner |
| **CP2** | **GREEN** | CP2 verified | **1058/1/0 (GREEN)** | **analyze 0 issues; 656/0/0 (GREEN)** | Completed |
| D1 | DONE | `55e6318` (CP3 GREEN) | NOT RUN (app-only) | `check.ps1` (`55e6318`): analyze 0 issues; test 665/0/0 (GREEN) | Supply `PRIVACY_POLICY_URL`, `TERMS_URL`, `SUPPORT_EMAIL` when ready (empty by default hides rows) |
| D2 | DONE | `55e6318` (CP3 GREEN) | pytest (`server360`): 1061/1/0 (GREEN) | `check.ps1` (`55e6318`): analyze 0 issues; test 665/0/0 (GREEN) | Completed (CP3 GREEN) |
| D3 | DONE | report only (`docs/STORE_DATA_SAFETY.md`) | NOT RUN (report only) | NOT RUN (report only) | No |
| D4 | DONE | report only (`docs/PLAY_PERMISSIONS.md`) | NOT RUN (report only) | NOT RUN (report only) | No (manifest untouched per spec) |
| **CP3** | **GREEN** | `55e6318` | **1061/1/0 (GREEN)** | **analyze 0 issues; 665/0/0 (GREEN)** | Completed |
| E1 | DONE (PR) | `7edda00` / PR-only (`app/models.py` & `app/routes/alerts.py`) | pytest (`server360`): GREEN (with `tests/test_market_next_open_utc.py`) | NOT RUN (server-only) | Reminder: keep `app/models.py` & `app/routes/alerts.py` on a separate PR |
| E2 | DONE | `7edda00` (CP4 GREEN) | NOT RUN (app-only) | `check.ps1` (`7edda00`): analyze 0 issues; test 675/0/0 (GREEN) | Completed (CP4 GREEN) |
| E3 | DONE | `7edda00` (CP4 GREEN) | NOT RUN (app-only) | `check.ps1` (`7edda00`): analyze 0 issues; test 675/0/0 (GREEN) | Completed (CP4 GREEN) |
| E4 | DONE | `7edda00` (CP4 GREEN) | NOT RUN (app-only) | `check.ps1` (`7edda00`): analyze 0 issues; test 675/0/0 (GREEN) | Completed (CP4 GREEN) |
| E5 | DONE | `7edda00` (CP4 GREEN) | NOT RUN (app-only) | `check.ps1` (`7edda00`): analyze 0 issues; test 675/0/0 (GREEN) | Completed (CP4 GREEN) |
| **CP4** | **GREEN** | `7edda00` | **GREEN (`server360`)** | **analyze 0 issues; 675/0/0 (GREEN, 36s)** | Completed |
| F1 | DONE | report only (`docs/phase_reports/F1.md`) | NOT RUN (report only) | NOT RUN (report only; inherits CP4 `7edda00`) | Optional polish Q: brand/bot handle alignment |
| F2 | DONE (SKIPPED) | skipped (`docs/phase_reports/F2.md`) | NOT RUN (not triggered) | NOT RUN (not triggered) | No |
| G1 | NEEDS_USER | runbook only (`docs/KEY_ROTATION_RUNBOOK.md`) | NOT RUN (runbook only) | NOT RUN (runbook only) | Yes — execute secret rotation + branch protection on `main` |
| G2 | DONE | report only (`docs/IB17B_DECISION.md`) | NOT RUN (report only) | NOT RUN (report only) | No (Option A server-only kept) |
| G3 | NEEDS_USER | report only (`docs/TSETMC_USAGE_NOTES.md`) | NOT RUN (report only) | NOT RUN (report only) | Yes — TSETMC licensing/permission review |
| G4 | NEEDS_USER | report only (`docs/phase_reports/G4.md`) | NOT RUN (report only) | NOT RUN (report only) | Yes — run read-only `server360` log/status check for cutover date |
| G5 | DONE | checklist only (`docs/RELEASE_CHECKLIST.md`) | NOT RUN (docs only) | NOT RUN (docs only) | Pre-build items: keystore, `applicationId`, D1 URLs, rotated `API_KEY` |
| **CP5** | **GREEN** | Docs/reports only since CP4 (`7edda00`) | Owner reported `RESULT : GREEN` (no code changes since CP4) | Owner reported `RESULT : GREEN` (no code changes since CP4 `7edda00`: 675/0/0) | See `NEEDS_USER` pre-release items below |
| **FINAL** | **DONE** | `docs/phase_reports/FINAL_SUMMARY.md` | — | — | Pre-release `NEEDS_USER` checklist consolidated |
| **Group H** | **LOCKED (NOT STARTED)** | — | — | — | Locked until owner says `"start iOS"` |

