#!/usr/bin/env bash
#
# scripts/check_server.sh - one-command health check for the ANI PriceAlert server (server360).
# Server counterpart to check.ps1 (same output shape, same RESULT line, same exit codes).
#
# Run from the ANI PriceAlert repository root (the folder that contains server.py and tests/):
#     bash scripts/check_server.sh
#
# Options:
#     --skip-pull                  do not run git pull; check the tree exactly as it is
#     --only <step>                run exactly one step:
#                                  test | secrets | single_process (also accepts analyze | identity as server-skipped)
#     --list                       print the server step names and exit 0
#     -h, --help                   print this help and exit 0
#
# Steps (in order):
#     0. verify current branch is main + git pull --ff-only origin main (unless --skip-pull)
#     1. test           : IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests
#                         (prints 15s heartbeat with last [NN%] progress; honors CHECK_TEST_TIMEOUT, default 900s;
#                          if only test FAILED/ERROR lines occurred without timeout, retries once with --lf;
#                          if the --lf rerun passes, prints [WARN] flaky: <test> and stays GREEN)
#     2. secrets        : no secret/key/user-data files may be tracked by git (.env, serviceAccountKey.json,
#                         google-services.json, key.properties, accounts.json, transferred_tokens.json, *.jks, *.keystore)
#     3. single_process : exactly 1 active uvicorn process must be running
#
# Environment:
#     CHECK_TEST_TIMEOUT         overall timeout in seconds for each pytest run (default: 900)
#
# Exit codes: 0 = GREEN, 1 = RED, 2 = could not run.
# The short summary is also saved to /tmp/anipricealert_last_check_server.txt.
# This script NEVER restarts the server, NEVER deletes or edits repo/server files,
# and NEVER prints the contents of .env or any secret.

set -u

START_TS=$(date +%s)
LOG_TEST="/tmp/anipricealert_check_server_test.log"
LOG_TEST_LF="/tmp/anipricealert_check_server_test_lf.log"
LOG_SUMMARY="/tmp/anipricealert_last_check_server.txt"

SKIP_PULL=0
ONLY_STEP=""

usage() {
    cat <<'EOF'
Usage: scripts/check_server.sh [--skip-pull] [--only <step>] [--list] [-h|--help]

Options:
  --skip-pull                  Do not run git pull; inspect the tree as-is
  --only <step>                Run one step: test | secrets | single_process (or analyze | identity)
  --list                       Print step names and exit 0
  -h, --help                   Show this help and exit 0
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --skip-pull)
            SKIP_PULL=1
            shift
            ;;
        --only)
            if [ "$#" -lt 2 ] || [ -z "${2:-}" ]; then
                echo "[FAIL] --only requires a step name (test | secrets | single_process | analyze | identity)." >&2
                exit 2
            fi
            ONLY_STEP="$2"
            shift 2
            ;;
        --only=*)
            ONLY_STEP="${1#*=}"
            if [ -z "$ONLY_STEP" ]; then
                echo "[FAIL] --only requires a step name (test | secrets | single_process | analyze | identity)." >&2
                exit 2
            fi
            shift
            ;;
        --list)
            echo "steps: test, secrets, single_process"
            exit 0
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "[FAIL] Unknown option: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

if [ -n "$ONLY_STEP" ]; then
    case "$ONLY_STEP" in
        test|secrets|single_process|analyze|identity) ;;
        *)
            echo "[FAIL] Invalid --only step '$ONLY_STEP'. Valid: test, secrets, single_process, analyze, identity." >&2
            exit 2
            ;;
    esac
fi

TEST_TIMEOUT="${CHECK_TEST_TIMEOUT:-900}"
if ! [[ "$TEST_TIMEOUT" =~ ^[1-9][0-9]*$ ]]; then
    echo "[FAIL] Invalid CHECK_TEST_TIMEOUT='$TEST_TIMEOUT'. Expected positive integer seconds." >&2
    exit 2
fi

if [ ! -f "server.py" ] || [ ! -d "tests" ]; then
    echo "[FAIL] server.py or tests/ not found. Run this from the ANI PriceAlert server repository root."
    exit 2
fi

# Ensure pyenv/miniconda python3 on server360 is discoverable even under non-interactive shells.
MINICONDA_BIN="/home/aisocial/.pyenv/versions/miniconda3-3.11-24.11.1-0/bin"
if ! command -v python3 >/dev/null 2>&1 && [ -d "$MINICONDA_BIN" ]; then
    export PATH="$MINICONDA_BIN:$PATH"
fi

PYTHON_BIN=""
if command -v python3 >/dev/null 2>&1; then
    PYTHON_BIN="$(command -v python3)"
elif command -v python >/dev/null 2>&1; then
    PYTHON_BIN="$(command -v python)"
fi

if [ -z "$PYTHON_BIN" ]; then
    echo "[FAIL] python3 not found in PATH."
    exit 2
fi

should_run() {
    local name="$1"
    if [ -n "$ONLY_STEP" ]; then
        [ "$ONLY_STEP" = "$name" ]
        return $?
    fi
    return 0
}

ALL_GREEN=1
RAN_LF=0
SUMMARY_LINES=()
WARN_LINES=()
PROBLEM_LINES=()

# ---------------- 0) git ----------------
COMMIT_INFO=""
GIT_AVAILABLE=0
if command -v git >/dev/null 2>&1 && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    GIT_AVAILABLE=1
fi

if [ "$SKIP_PULL" -eq 0 ]; then
    if [ "$GIT_AVAILABLE" -ne 1 ]; then
        echo "[FAIL] Not a git repository (or git unavailable). Run with --skip-pull to inspect without git."
        exit 2
    fi

    CURRENT_BRANCH=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")
    if [ "$CURRENT_BRANCH" != "main" ]; then
        echo "[FAIL] Current branch is '${CURRENT_BRANCH:-unknown}', expected 'main'. Switch to main yourself or run with --skip-pull (branch was NOT changed)."
        exit 2
    fi

    DIRTY_TRACKED=$(git status --porcelain --untracked-files=no 2>/dev/null)
    if [ -n "$DIRTY_TRACKED" ]; then
        echo "[STOP] Local changes to tracked files found (not touched):"
        while IFS= read -r line; do
            [ -n "$line" ] && echo "       $line"
        done <<< "$DIRTY_TRACKED"
        echo "       Commit or stash them yourself, or run with --skip-pull."
        exit 2
    fi

    BEFORE_HASH=$(git rev-parse --short HEAD 2>/dev/null || echo "")
    if ! git pull --ff-only origin main >/dev/null 2>&1; then
        echo "[FAIL] git pull --ff-only origin main failed (local main has diverged?). Nothing was changed."
        exit 2
    fi
    AFTER_HASH=$(git rev-parse --short HEAD 2>/dev/null || echo "unknown")
    PULLED_COUNT=0
    if [ -n "$BEFORE_HASH" ] && [ -n "$AFTER_HASH" ] && [ "$BEFORE_HASH" != "$AFTER_HASH" ]; then
        PULLED_COUNT=$(git rev-list --count "${BEFORE_HASH}..${AFTER_HASH}" 2>/dev/null || echo "0")
    fi
    COMMIT_INFO="${AFTER_HASH} (${PULLED_COUNT} new commit(s) pulled)"
else
    if [ "$GIT_AVAILABLE" -eq 1 ]; then
        HEAD_HASH=$(git rev-parse --short HEAD 2>/dev/null || echo "unknown")
        COMMIT_INFO="${HEAD_HASH} (pull skipped)"
    else
        COMMIT_INFO="unknown (pull skipped; no .git)"
    fi
fi

# Handle client-only step names gracefully when passed via --only analyze | --only identity
if [ "$ONLY_STEP" = "analyze" ] || [ "$ONLY_STEP" = "identity" ]; then
    SUMMARY_LINES+=("[SKIP] ${ONLY_STEP} : client/Flutter-only step (not applicable on server)")
fi

# ---------------- 1) test (quiet, with 15s heartbeat, timeout, and single --lf flaky retry) ----------------
ACTIVE_PYTEST_PID=""
ACTIVE_PYTEST_PGID=0
PYTEST_TIMED_OUT=0
PYTEST_LAST_PROGRESS=""

kill_pytest_tree() {
    local pid="$1"
    local has_pgid="$2"
    [ -z "$pid" ] && return 0

    if [ "$has_pgid" -eq 1 ]; then
        kill -TERM -- "-$pid" 2>/dev/null || true
    fi
    kill -TERM "$pid" 2>/dev/null || true

    local g=0
    while [ "$g" -lt 2 ]; do
        if ! kill -0 "$pid" 2>/dev/null; then
            break
        fi
        sleep 1
        g=$((g + 1))
    done

    if [ "$has_pgid" -eq 1 ]; then
        kill -KILL -- "-$pid" 2>/dev/null || true
    fi
    kill -KILL "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
}

cleanup_active_pytest() {
    if [ -n "$ACTIVE_PYTEST_PID" ]; then
        kill_pytest_tree "$ACTIVE_PYTEST_PID" "$ACTIVE_PYTEST_PGID"
        ACTIVE_PYTEST_PID=""
        ACTIVE_PYTEST_PGID=0
    fi
}

trap 'cleanup_active_pytest; exit 130' INT TERM

extract_last_progress() {
    local log_file="$1"
    [ -f "$log_file" ] || return 0
    tail -c 16384 "$log_file" 2>/dev/null \
        | grep -oE '\[[[:space:]]*[0-9]{1,3}%\]' \
        | tail -n 1 \
        || true
}

append_timeout_problems() {
    local log_file="$1"
    PROBLEM_LINES+=("")
    PROBLEM_LINES+=("--- last 5 lines of ${log_file} (timeout after ${TEST_TIMEOUT} s) ---")
    if [ -f "$log_file" ]; then
        local tail_out
        tail_out=$(tail -n 5 "$log_file" 2>/dev/null || true)
        if [ -n "$tail_out" ]; then
            while IFS= read -r tail_ln || [ -n "$tail_ln" ]; do
                PROBLEM_LINES+=("  $tail_ln")
            done <<< "$tail_out"
        else
            PROBLEM_LINES+=("  (log is empty)")
        fi
    fi
}

run_pytest_with_heartbeat() {
    local log_file="$1"
    shift

    PYTEST_TIMED_OUT=0
    PYTEST_LAST_PROGRESS=""
    : >"$log_file"

    if command -v setsid >/dev/null 2>&1; then
        setsid env PYTHONUNBUFFERED=1 IRAN_BOURSE_ENABLED=0 "$PYTHON_BIN" -m pytest "$@" >"$log_file" 2>&1 &
        ACTIVE_PYTEST_PGID=1
    else
        PYTHONUNBUFFERED=1 IRAN_BOURSE_ENABLED=0 "$PYTHON_BIN" -m pytest "$@" >"$log_file" 2>&1 &
        ACTIVE_PYTEST_PGID=0
    fi
    ACTIVE_PYTEST_PID=$!

    local run_start
    run_start=$(date +%s)
    local next_heartbeat=15

    while kill -0 "$ACTIVE_PYTEST_PID" 2>/dev/null; do
        local now elapsed pct
        now=$(date +%s)
        elapsed=$((now - run_start))

        if [ "$elapsed" -ge "$TEST_TIMEOUT" ]; then
            pct=$(extract_last_progress "$log_file")
            PYTEST_LAST_PROGRESS=$(printf '%s' "$pct" | tr -d '[][:space:]')
            PYTEST_TIMED_OUT=1
            kill_pytest_tree "$ACTIVE_PYTEST_PID" "$ACTIVE_PYTEST_PGID"
            ACTIVE_PYTEST_PID=""
            ACTIVE_PYTEST_PGID=0
            return 124
        fi

        if [ "$elapsed" -ge "$next_heartbeat" ]; then
            pct=$(extract_last_progress "$log_file")
            if [ -n "$pct" ]; then
                printf '  ... test running %ss  %s\n' "$elapsed" "$pct"
            else
                printf '  ... test running %ss\n' "$elapsed"
            fi
            next_heartbeat=$((next_heartbeat + 15))
        fi

        sleep 1
    done

    local exit_code=0
    wait "$ACTIVE_PYTEST_PID" || exit_code=$?
    ACTIVE_PYTEST_PID=""
    ACTIVE_PYTEST_PGID=0
    return "$exit_code"
}

if should_run "test"; then
    if ! "$PYTHON_BIN" -m pytest --version >/dev/null 2>&1; then
        echo "[FAIL] pytest is not available for $PYTHON_BIN."
        exit 2
    fi

    echo "Running server pytest suite (IRAN_BOURSE_ENABLED=0) ... (this can take a minute)"
    run_pytest_with_heartbeat "$LOG_TEST" -q tests
    TEST_EXIT=$?

    if [ "$PYTEST_TIMED_OUT" -eq 1 ]; then
        ALL_GREEN=0
        PROGRESS_NOTE="${PYTEST_LAST_PROGRESS:-none}"
        SUMMARY_LINES+=("[FAIL] test : timeout after ${TEST_TIMEOUT} s (last progress ${PROGRESS_NOTE})")
        append_timeout_problems "$LOG_TEST"
    else
        # Parse pytest output safely using Python (read-only on /tmp log; never inspects repo secrets)
        PARSE_OUT=$("$PYTHON_BIN" - "$LOG_TEST" "$TEST_EXIT" <<'PYEOF'
import re
import sys

log_path = sys.argv[1]
exit_code = int(sys.argv[2])

try:
    with open(log_path, "r", encoding="utf-8", errors="replace") as f:
        text = f.read()
except OSError:
    text = ""

lines = text.splitlines()
summary_line = ""
for ln in reversed(lines):
    s = ln.strip().strip("=").strip()
    if re.search(r'\b(passed|failed|error|errors|skipped|xfailed|xpassed|deselected|no tests ran)\b', s):
        if re.search(r'\bin\s+\d+(\.\d+)?s\b', s) or "no tests ran" in s:
            summary_line = s
            break

has_internal_err = any(ln.startswith("INTERNALERROR>") for ln in lines)
has_collection_err = any(re.match(r'^ERROR\s+collecting\b', ln) for ln in lines)

test_failures = []
seen = set()
for ln in lines:
    m = re.match(r'^(FAILED|ERROR)\s+(\S+)', ln)
    if m:
        kind, target = m.group(1), m.group(2)
        if target == "collecting":
            continue
        if "::" in target and target not in seen:
            seen.add(target)
            test_failures.append((kind, target))

eligible_lf = (
    exit_code == 1
    and not has_internal_err
    and not has_collection_err
    and len(test_failures) > 0
)

print(f"SUMMARY\t{summary_line}")
print(f"ELIGIBLE_LF\t{1 if eligible_lf else 0}")
print(f"FAIL_COUNT\t{len(test_failures)}")
for kind, target in test_failures:
    print(f"FAIL_ITEM\t{kind} {target}")
PYEOF
)

        RUN1_SUMMARY=""
        ELIGIBLE_LF=0
        FAILED_NAMES=()
        while IFS=$'\t' read -r tag val; do
            case "$tag" in
                SUMMARY)     RUN1_SUMMARY="$val" ;;
                ELIGIBLE_LF) ELIGIBLE_LF="${val:-0}" ;;
                FAIL_ITEM)   FAILED_NAMES+=("$val") ;;
            esac
        done <<< "$PARSE_OUT"

        if [ "$TEST_EXIT" -eq 0 ]; then
            SUMMARY_LINES+=("[OK]   test           : ${RUN1_SUMMARY:-all tests passed}")
        elif [ "$ELIGIBLE_LF" -eq 1 ]; then
            echo "Initial pytest had only test FAILED/ERROR entries; retrying failed tests once with --lf ..."
            RAN_LF=1
            run_pytest_with_heartbeat "$LOG_TEST_LF" -q --lf
            LF_EXIT=$?
            if [ "$PYTEST_TIMED_OUT" -eq 1 ]; then
                ALL_GREEN=0
                PROGRESS_NOTE="${PYTEST_LAST_PROGRESS:-none}"
                SUMMARY_LINES+=("[FAIL] test : timeout after ${TEST_TIMEOUT} s (last progress ${PROGRESS_NOTE})")
                append_timeout_problems "$LOG_TEST_LF"
            elif [ "$LF_EXIT" -eq 0 ]; then
                FLAKY_COUNT="${#FAILED_NAMES[@]}"
                SUMMARY_LINES+=("[OK]   test           : ${RUN1_SUMMARY:-failed on 1st run} (--lf rerun passed for ${FLAKY_COUNT} flaky test(s))")
                for item in "${FAILED_NAMES[@]}"; do
                    test_name="${item#* }"
                    WARN_LINES+=("[WARN] flaky: ${test_name}")
                done
            else
                ALL_GREEN=0
                SUMMARY_LINES+=("[FAIL] test           : ${RUN1_SUMMARY:-pytest failed} (--lf rerun also failed, exit ${LF_EXIT})")
                PROBLEM_LINES+=("")
                PROBLEM_LINES+=("--- failed/error tests (after --lf retry) ---")
                LF_FAILS=$("$PYTHON_BIN" - "$LOG_TEST_LF" <<'PYEOF'
import re, sys
try:
    with open(sys.argv[1], "r", encoding="utf-8", errors="replace") as f:
        for ln in f:
            m = re.match(r'^(FAILED|ERROR)\s+(\S+)', ln)
            if m:
                print(f"{m.group(1)} {m.group(2)}")
except OSError:
    pass
PYEOF
)
                COUNT_SHOWN=0
                if [ -n "$LF_FAILS" ]; then
                    while IFS= read -r fl; do
                        [ -z "$fl" ] && continue
                        PROBLEM_LINES+=("  $fl")
                        COUNT_SHOWN=$((COUNT_SHOWN + 1))
                        [ "$COUNT_SHOWN" -ge 15 ] && break
                    done <<< "$LF_FAILS"
                else
                    for fl in "${FAILED_NAMES[@]}"; do
                        PROBLEM_LINES+=("  $fl")
                        COUNT_SHOWN=$((COUNT_SHOWN + 1))
                        [ "$COUNT_SHOWN" -ge 15 ] && break
                    done
                fi
            fi
        else
            ALL_GREEN=0
            SUMMARY_LINES+=("[FAIL] test           : ${RUN1_SUMMARY:-pytest failed} (exit ${TEST_EXIT})")
            PROBLEM_LINES+=("")
            PROBLEM_LINES+=("--- pytest failure excerpt (see $LOG_TEST) ---")
            EXCERPT=$("$PYTHON_BIN" - "$LOG_TEST" <<'PYEOF'
import re, sys
try:
    with open(sys.argv[1], "r", encoding="utf-8", errors="replace") as f:
        lines = [ln.rstrip("\r\n") for ln in f if ln.strip()]
    picked = [ln for ln in lines if re.match(r'^(FAILED|ERROR|INTERNALERROR>)', ln)]
    if not picked:
        picked = lines[-10:]
    for ln in picked[:15]:
        print(ln)
except OSError:
    pass
PYEOF
)
            while IFS= read -r ex; do
                [ -n "$ex" ] && PROBLEM_LINES+=("  $ex")
            done <<< "$EXCERPT"
        fi
    fi
else
    SUMMARY_LINES+=("[SKIP] test           : not selected")
fi

# ---------------- 2) secrets (git ls-files names only; never read contents) ----------------
if should_run "secrets"; then
    if [ "$GIT_AVAILABLE" -ne 1 ]; then
        SUMMARY_LINES+=("[SKIP] secrets        : git ls-files unavailable")
    else
        TRACKED_FILES=$(git ls-files 2>/dev/null || true)
        if [ -z "$TRACKED_FILES" ]; then
            SUMMARY_LINES+=("[SKIP] secrets        : git ls-files returned empty")
        else
            BAD_SECRETS=$(printf '%s\n' "$TRACKED_FILES" | grep -E '(^|/)(google-services\.json|serviceAccountKey\.json|key\.properties|\.env|accounts\.json(\..*)?|transferred_tokens\.json)$|\.(jks|keystore)$' || true)
            if [ -n "$BAD_SECRETS" ]; then
                ALL_GREEN=0
                BAD_COUNT=$(printf '%s\n' "$BAD_SECRETS" | grep -c .)
                SUMMARY_LINES+=("[FAIL] secrets        : ${BAD_COUNT} secret/key/user-data file(s) tracked by git")
                PROBLEM_LINES+=("")
                PROBLEM_LINES+=("--- tracked secret/key/user-data files (names only) ---")
                while IFS= read -r b; do
                    [ -n "$b" ] && PROBLEM_LINES+=("  $b")
                done <<< "$BAD_SECRETS"
            else
                SUMMARY_LINES+=("[OK]   secrets        : no secret/key/user-data files tracked")
            fi
        fi
    fi
else
    SUMMARY_LINES+=("[SKIP] secrets        : not selected")
fi

# ---------------- 3) single_process (exactly 1 active uvicorn process) ----------------
if should_run "single_process"; then
    if ! command -v ps >/dev/null 2>&1; then
        ALL_GREEN=0
        SUMMARY_LINES+=("[FAIL] single_process : ps command unavailable")
    else
        PS_OUT=$(ps -eo pid=,ppid=,args= 2>/dev/null)
        PS_EXIT=$?
        if [ "$PS_EXIT" -ne 0 ]; then
            ALL_GREEN=0
            SUMMARY_LINES+=("[FAIL] single_process : failed to inspect active processes (ps exit ${PS_EXIT})")
        else
            UVICORN_INFO=$("$PYTHON_BIN" -c '
import os
import re
import sys

shell_pid = int(sys.argv[1])
self_pid = os.getpid()
parent_pid = os.getppid()

pids = []
for raw in sys.stdin:
    line = raw.strip()
    if not line:
        continue
    parts = line.split(None, 2)
    if len(parts) < 3:
        continue
    try:
        pid = int(parts[0])
    except ValueError:
        continue
    args = parts[2]
    if pid in (shell_pid, self_pid, parent_pid):
        continue
    if "check_server.sh" in args:
        continue
    first_tok = args.split()[0].rsplit("/", 1)[-1]
    if first_tok in ("grep", "egrep", "fgrep", "pgrep", "awk", "sed"):
        continue
    if re.search(r"(?:^|\s)(?:/\S*/)?uvicorn(?:\s|$)", args) or re.search(r"\s-m\s+uvicorn(?:\s|$)", args):
        pids.append(str(pid))

print("COUNT\t" + str(len(pids)))
print("PIDS\t" + ", ".join(pids))
' "$$" <<<"$PS_OUT")
            UV_COUNT=0
            UV_PIDS=""
            while IFS=$'\t' read -r tag val; do
                case "$tag" in
                    COUNT) UV_COUNT="${val:-0}" ;;
                    PIDS)  UV_PIDS="$val" ;;
                esac
            done <<< "$UVICORN_INFO"

            if [ "$UV_COUNT" -eq 1 ]; then
                SUMMARY_LINES+=("[OK]   single_process : 1 active uvicorn process (PID ${UV_PIDS})")
            elif [ "$UV_COUNT" -eq 0 ]; then
                ALL_GREEN=0
                SUMMARY_LINES+=("[FAIL] single_process : 0 active uvicorn processes (expected 1)")
            else
                ALL_GREEN=0
                SUMMARY_LINES+=("[FAIL] single_process : ${UV_COUNT} active uvicorn processes found (expected 1; PIDs: ${UV_PIDS})")
            fi
        fi
    fi
else
    SUMMARY_LINES+=("[SKIP] single_process : not selected")
fi

# ---------------- 4) summary ----------------
END_TS=$(date +%s)
ELAPSED=$((END_TS - START_TS))
MINS=$((ELAPSED / 60))
SECS=$((ELAPSED % 60))

RESULT="RED"
if [ "$ALL_GREEN" -eq 1 ]; then
    RESULT="GREEN"
fi

echo ""
echo "================= SUMMARY ================="
echo "commit : $COMMIT_INFO"
for line in "${SUMMARY_LINES[@]}"; do
    echo "$line"
done
for w in "${WARN_LINES[@]}"; do
    echo "$w"
done
echo "time   : ${MINS}m ${SECS}s"
if [ "${#PROBLEM_LINES[@]}" -gt 0 ]; then
    for p in "${PROBLEM_LINES[@]}"; do
        echo "$p"
    done
fi
echo ""
echo "logs   : $LOG_TEST"
if [ "$RAN_LF" -eq 1 ] && [ -f "$LOG_TEST_LF" ]; then
    echo "         $LOG_TEST_LF"
fi
echo "         $LOG_SUMMARY"
echo "RESULT : $RESULT"

# Save the short summary (no secrets, no .env contents) to /tmp/anipricealert_last_check_server.txt
{
    echo "commit : $COMMIT_INFO"
    for line in "${SUMMARY_LINES[@]}"; do
        echo "$line"
    done
    for w in "${WARN_LINES[@]}"; do
        echo "$w"
    done
    echo "RESULT : $RESULT"
} >"$LOG_SUMMARY" 2>/dev/null || true

if [ "$ALL_GREEN" -eq 1 ]; then
    exit 0
else
    exit 1
fi
