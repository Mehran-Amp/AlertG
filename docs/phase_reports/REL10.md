# REL10 — Investigation of intermittent `ERROR` in `test_fresh_socket_not_disconnected`

- **Commit verified on `server360`:** `b108dbf`
- **Where tests ran:** **`server360`** (`/home/aisocial/b`, executed directly by the owner — this container has no `.git` or `pytest`).
- **Scope:** Investigation & report only. No files in `tests/` or `app/` were modified.

## 1. Exact `ERROR` / Root Cause Status

- **بازتولید نشد (Not reproduced).**
- No `ERROR` or traceback for `tests/test_ws_stale_cleanup.py::TestStaleCleanup::test_fresh_socket_not_disconnected` appeared in `/tmp/alertg_check_server_test.log`, in 20 consecutive runs of `tests/test_ws_stale_cleanup.py`, or in the full `check_server.sh --skip-pull` run on `server360`.
- `grep -n -A 40 -E "^(ERROR|FAILED) |ERROR at (setup|teardown)" /tmp/alertg_check_server_test.log | head -n 80` returned **empty**.
- Direct code inspection facts (not claimed as the reproduced traceback):
  - `tests/test_ws_stale_cleanup.py` (61 lines) is purely in-memory (`ConnectionManager`, `FakeWS`, `time.time()` with a 90s stale threshold). It has no disk, network, or `catalog.json` access; a failing `assert` would be `FAILED`, not `ERROR`.
  - The `autouse=True` fixture `isolate_test_environment` in `tests/conftest.py` runs for every test and contains the only verified `ERROR`-capable live-file TOCTOU paths:
    - `tests/conftest.py:93-95`: `if os.path.exists(real_cat): shutil.copy2(real_cat, test_cat)` on live `catalog.json` (matches the previously reported `FileNotFoundError` if `catalog.json` disappears or is replaced between `exists()` and `copy2()`).
    - `tests/conftest.py:157-161` and `183-200`: `_read_bytes()` (`exists()` → `open()`) and teardown `sentinel_files` checks on live `catalog.json` and `sync_runs.json`.
  - File timestamps observed on `server360` during this check:
    - `catalog.json`: `383207` bytes, mtime `2026-10-27 17:13:21.263667169 +0100`
    - `sync_runs.json`: `9111` bytes, mtime `2026-10-24 08:00:00.127847852 +0200`

## 2. Code Changes / Diff

- **No code changed (no diff).** Both `tests/` and `app/` were left completely untouched.
- **Reason:** Per REL10 rule ("حدس نزن؛ خطای دقیق را در گزارش بیاور"), because the `ERROR` did not reproduce and no real traceback was available in `/tmp/alertg_check_server_test.log`, making a speculative change to `tests/test_ws_stale_cleanup.py` or `tests/conftest.py` was intentionally avoided.

## 3. Real Acceptance Output (on `server360`, commit `b108dbf`)

### A) 20 consecutive runs of `tests/test_ws_stale_cleanup.py` (on `server360`)
Command:
```bash
for i in $(seq 1 20); do
  echo "--- run $i ---"
  IRAN_BOURSE_ENABLED=0 python3 -m pytest -q --tb=short tests/test_ws_stale_cleanup.py -p no:cacheprovider || break
done
```
Actual output (20/20 passed, 0 errors):
```text
--- run 1 ---
2 passed in 0.18s
--- run 2 ---
2 passed in 0.17s
--- run 3 ---
2 passed in 0.18s
--- run 4 ---
2 passed in 0.39s
--- run 5 ---
2 passed in 0.43s
--- run 6 ---
2 passed in 0.37s
--- run 7 ---
2 passed in 0.37s
--- run 8 ---
2 passed in 0.43s
--- run 9 ---
2 passed in 0.37s
--- run 10 ---
2 passed in 0.45s
--- run 11 ---
2 passed in 0.39s
--- run 12 ---
2 passed in 0.38s
--- run 13 ---
2 passed in 0.37s
--- run 14 ---
2 passed in 0.28s
--- run 15 ---
2 passed in 0.23s
--- run 16 ---
2 passed in 0.38s
--- run 17 ---
2 passed in 0.16s
--- run 18 ---
2 passed in 0.36s
--- run 19 ---
2 passed in 0.17s
--- run 20 ---
2 passed in 0.41s
```

### B) Full `bash scripts/check_server.sh --skip-pull` (on `server360`)
```text
================= SUMMARY =================
commit : b108dbf (pull skipped)
[OK]   test           : 1127 passed, 1 skipped, 8 warnings, 48 subtests passed in 197.58s (0:03:17)
[OK]   secrets        : no secret/key/user-data files tracked
[OK]   single_process : 1 active uvicorn process (PID 2605782)
time   : 3m 20s

logs   : /tmp/alertg_check_server_test.log
         /tmp/alertg_last_check_server.txt
RESULT : GREEN
```
- `[WARN] flaky`: **none**
- `ERROR`/`FAILED` grep on `/tmp/alertg_check_server_test.log`: **empty**

## 4. Follow-up Note

If the `FileNotFoundError` at `tests/conftest.py:95` or `ERROR` in `test_fresh_socket_not_disconnected` ever reappears, capture the full traceback from `/tmp/alertg_check_server_test.log` immediately and then harden `tests/conftest.py` (seed from a static file under `tests/fixtures/` instead of live `catalog.json`, plus `FileNotFoundError`-safe reads in `_read_bytes()`).

---

## Review note (Claude، ۱۹ دسامبر ۲۰۲۶)

- وضعیت پذیرفته‌شده: **OBSERVE** (علت بازتولید نشد؛ کد تغییر نکرد). `check_server.sh --skip-pull` روی `server360`: `1127 passed, 1 skipped` (197.58s)، بدون `[WARN] flaky`.
- فرضیه‌ی اثبات‌نشده: TOCTOU روی `catalog.json` زنده در `tests/conftest.py:93-95` (و خطوط ۱۵۷–۱۶۱ و ۱۸۳–۲۰۰). اگر `[WARN] flaky` یا `ERROR` دوباره دیده شد، fixture به نسخه‌ی ثابت در `tests/fixtures/` منتقل شود.
- نکته‌ی فرایندی: نسخه‌ی اول این گزارش در PR 38 به‌اشتباه نسخه‌ی کامل برنامه‌نویس (`9e628f4`) را بازنویسی کرد؛ این commit نسخه‌ی کامل را بازگردانده است.
