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
| C1 | DONE (PR) | workspace (open separate PR — do not direct-push) | NOT RUN (`pytest` missing in container; `py_compile` + `storage_transfer` script OK) | NOT RUN (server-only) | Yes — open separate PR & run `pytest` on `server360` |
| C2 | DONE (PR) | workspace (touches `app/routes/alerts.py` — PR-only!) | NOT RUN (`pytest` missing in container; `py_compile` OK) | NOT RUN (server-only) | Yes — open separate PR & run `pytest` on `server360` |
| C3 | DONE | workspace (ready after CP2 checks) | NOT RUN (app-only) | NOT RUN (Flutter SDK missing in container; 10-locale parity 548 keys & Dart import checks OK) | Yes — run `check.ps1` + 2-phone real-device test |

> **CHECKPOINT 2 reached** after C1–C3. Paused awaiting owner's `check.ps1` (PC), `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests` (`server360`), PR review for C1+C2 (`app/routes/alerts.py`), and 2-phone transfer confirmation before starting Group D.
