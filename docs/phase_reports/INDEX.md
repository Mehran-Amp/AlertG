# AlertG Pre-Release Master Plan — Phase Reports Index

| ID | status | commit(s) | server tests (p/s/f) | flutter (p/s/f or NOT RUN) | needs user? |
|---|---|---|---|---|---|
| A1 | DONE | workspace (no local `.git`; ready for owner commit/push) | unittest: 6/0/0; pytest: NOT RUN (no pytest in container) | NOT RUN (no Flutter files changed) | No (run pytest on `server360` at CP1) |
| A2 | NEEDS_USER | report only (`docs/phase_reports/A2.md`) | NOT RUN (report only) | NOT RUN (report only) | Yes — run read-only `du`/`ls` on `server360` for `~/venv_verify` & `~/.trash` |
| A3 | DONE | report only (`docs/phase_reports/A3.md`) | NOT RUN (report only) | NOT RUN (report only) | No (fed directly into A4) |
| A4 | DONE | workspace (no local `.git`; ready for owner commit/push) | NOT RUN (no server files changed) | NOT RUN (no Flutter SDK in container; run `check.ps1`) | Optional veto — default Master Plan decision applied (subscription UI hidden when `ENFORCE_SUBSCRIPTION=false`) |
| B1 | DONE | workspace (no local `.git`; ready for owner commit/push) | NOT RUN (app-only; no server files changed) | NOT RUN (no Flutter SDK in container; run `check.ps1`) | No |
| B2 | DONE | workspace (no local `.git`; ready for owner commit/push) | NOT RUN (app-only; verified `raw_rule` round-trip read-only) | NOT RUN (no Flutter SDK in container; run `check.ps1`) | No |
| B3 | DONE | workspace (no local `.git`; ready for owner commit/push) | NOT RUN (app-only; no server files changed) | NOT RUN (no Flutter SDK in container; Python parity check: 10 locales / 526 keys OK; run `check.ps1`) | No |

> **CHECKPOINT 1 reached** after A1–A4 and B1–B3. Paused awaiting owner's `check.ps1` (PC) and `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests` (`server360`) GREEN summary before starting Group C.
