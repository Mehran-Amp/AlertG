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
| E1 | DONE (PR) | workspace (touches `app/models.py` & `app/routes/alerts.py` — PR-only) | container stdlib `unittest`: 25/0/0 (OK); full `pytest` on `server360` at CP4 | NOT RUN (server-only) | Yes — open separate PR & run `pytest` on `server360` at CP4 |
| E2 | DONE | workspace (ready for CP4) | NOT RUN (app-only) | NOT RUN in container (run `check.ps1` at CP4) | Yes — run `check.ps1` at CP4 |
| E3 | DONE | workspace (ready for CP4) | NOT RUN (app-only) | NOT RUN in container (567-key 10-locale parity OK; run `check.ps1` at CP4) | Yes — run `check.ps1` at CP4 |
| E4 | DONE | workspace (ready for CP4) | NOT RUN (app-only) | NOT RUN in container (567-key 10-locale parity OK; run `check.ps1` at CP4) | Yes — run `check.ps1` at CP4 |
| E5 | DONE | workspace (ready for CP4) | NOT RUN (app-only) | NOT RUN in container (567-key 10-locale parity OK; run `check.ps1` at CP4) | Yes — run `check.ps1` at CP4 |

> **CHECKPOINT 4 reached** after E1–E5. Paused awaiting owner's `check.ps1` (PC) and `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests` (`server360`) before starting Group F (F1–F2) and Group G (G1–G5).
