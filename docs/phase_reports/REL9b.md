# REL9b — Ignore runtime leftovers and guard `transferred_tokens.json` in `check_server.sh`

- **Base commit:** `cf33822` (container has no `.git`; delivered as full replacement files)
- **Changed files (code/config):**
  - `scripts/check_server.sh`
  - `.gitignore`
- **Out of scope / untouched:** All `app/`, `lib/`, `tests/`, `android/`, and line 40 (`fcm_outbox.json`) of `.gitignore`.

## Changes

### 1. `scripts/check_server.sh`
- Confirmed zero process substitutions (`<(...)`, `>(...)`, `/dev/fd`) exist anywhere in the script; `append_timeout_problems()` already reads `tail_out=$(tail -n 5 "$log_file" 2>/dev/null || true)` and loops with `<<< "$tail_out"`.
- Updated step `secrets` (header comment and `grep -E` regex) to flag `transferred_tokens.json` (root or nested path) as `RED` if tracked by git.

### 2. `.gitignore`
Appended (with short comments on preceding lines; no existing line deleted or edited, line 40 `fcm_outbox.json` kept untouched):
- `transferred_tokens.json`
- `iran_bourse_poller.lock`
- `reports/soak_*.json`
- `snapshots/baseline_*.json` + `!snapshots/baseline_phase3_20261011T161047Z.json`
- `catalog_snapshots/snapshot_v2_*.json` + `!catalog_snapshots/snapshot_v2_20261026_145150.json`
- `fcm_outbox.json*`

Negation lines ensure already-tracked files (`snapshots/baseline_phase3_20261011T161047Z.json`, `catalog_snapshots/snapshot_v2_20261026_145150.json`) are not matched even under `git check-ignore --no-index -v`.

## Notes
- `snapshots/golden_phase0.json` and `catalog_snapshots/snapshot_v1_20261012_141747.json` do not match the new patterns.
- `reports/` also contains `soak_test_48h_report.json` and `soak_test_checkpoint.json` in the workspace; if either is tracked on `server360`, git keeps tracked files tracked regardless of `.gitignore`.
- Container environment lacks `.git` and `pytest`; synthetic verification was run in `/tmp` using a temporary git repo and stub `pytest` module. Real `server360` acceptance commands (`a`–`d`) should be run after applying both files.
