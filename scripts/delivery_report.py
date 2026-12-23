#!/usr/bin/env python3
"""Read-only delivery health report generator for ANI PriceAlert (NR0/NR0b-1).

Reads delivery_journal.json, fcm_outbox.json, device_health.json, and
device_heartbeat_history.jsonl from a given directory without modifying any file
and without making any network calls.
Never prints raw user_id, chat_id, token, email, or fcm_token_tail.
"""

import argparse
import hashlib
import json
import math
import os
import re
import statistics
import sys
import time
from collections import Counter, defaultdict
from datetime import datetime
from typing import Any, Dict, List, Optional, Tuple

SILENT_DEVICE_AGE_SECONDS = 45 * 60  # matches app/notifier/outbox.py
NIGHT_START_HOUR = 23
NIGHT_END_HOUR = 7

JOURNAL_FILENAME = "delivery_journal.json"
OUTBOX_FILENAME = "fcm_outbox.json"
DEVICE_HEALTH_FILENAME = "device_health.json"
HEARTBEAT_HISTORY_FILENAME = "device_heartbeat_history.jsonl"
_HASH_RE = re.compile(r"^[0-9a-fA-F]{8}$")


def _to_float(value: Any) -> Optional[float]:
    if value is None or isinstance(value, bool):
        return None
    try:
        num = float(value)
    except (TypeError, ValueError):
        return None
    if not math.isfinite(num):
        return None
    return num


def _to_int(value: Any) -> Optional[int]:
    if value is None or isinstance(value, bool):
        return None
    if isinstance(value, int):
        return value
    try:
        num = float(value)
        if not math.isfinite(num):
            return None
        return int(num)
    except (TypeError, ValueError):
        return None


def _hash_user_id(raw_key: str) -> str:
    return hashlib.sha256(raw_key.strip().lower().encode("utf-8")).hexdigest()[:8]


def _load_json_dict(path: str) -> Tuple[Optional[Dict[str, Any]], Optional[str]]:
    """Safely load a JSON object from disk (read-only).

    Returns (data_dict, error_message). Exactly one of the two is non-None.
    """
    if not os.path.exists(path):
        return None, f"missing ({os.path.basename(path)} not found)"
    if not os.path.isfile(path):
        return None, f"not a regular file ({os.path.basename(path)})"
    try:
        with open(path, "r", encoding="utf-8") as f:
            raw = f.read()
    except OSError as exc:
        return None, f"unreadable ({exc.__class__.__name__})"

    if not raw.strip():
        return None, "empty file"

    try:
        parsed = json.loads(raw)
    except json.JSONDecodeError as exc:
        return None, f"corrupted JSON (line {exc.lineno}, col {exc.colno})"

    if not isinstance(parsed, dict):
        return None, f"unexpected JSON root type ({type(parsed).__name__}, expected object)"

    return parsed, None


def _load_heartbeat_history(path: str) -> Tuple[Optional[List[Tuple[str, float]]], int, Optional[str]]:
    """Safely load JSONL heartbeat history records (read-only).

    Returns (records, invalid_line_count, error_message).
    """
    if not os.path.exists(path):
        return None, 0, f"missing ({os.path.basename(path)} not found)"
    if not os.path.isfile(path):
        return None, 0, f"not a regular file ({os.path.basename(path)})"
    try:
        with open(path, "r", encoding="utf-8") as f:
            raw_lines = f.readlines()
    except OSError as exc:
        return None, 0, f"unreadable ({exc.__class__.__name__})"

    non_blank = [line.strip() for line in raw_lines if line.strip()]
    if not non_blank:
        return None, 0, "empty file"

    records: List[Tuple[str, float]] = []
    invalid_lines = 0
    for raw in non_blank:
        try:
            entry = json.loads(raw)
        except json.JSONDecodeError:
            invalid_lines += 1
            continue
        if not isinstance(entry, dict):
            invalid_lines += 1
            continue
        raw_u = entry.get("u")
        ts = _to_float(entry.get("t"))
        if not isinstance(raw_u, str) or not _HASH_RE.match(raw_u.strip()) or ts is None:
            invalid_lines += 1
            continue
        records.append((raw_u.strip().lower(), ts))

    if not records and invalid_lines > 0:
        return None, invalid_lines, f"corrupted JSONL ({invalid_lines} invalid line(s), 0 valid records)"
    return records, invalid_lines, None


def _format_local_time(ts: float) -> str:
    return datetime.fromtimestamp(ts).strftime("%Y-%m-%d %H:%M:%S")


def _is_night_hour(ts: float) -> bool:
    hour = datetime.fromtimestamp(ts).hour
    return hour >= NIGHT_START_HOUR or hour < NIGHT_END_HOUR


def _compute_p95(sorted_values: List[float]) -> float:
    n = len(sorted_values)
    idx = min(int(round(0.95 * (n - 1))), n - 1)
    return sorted_values[idx]


def _format_duration(seconds: Optional[float]) -> str:
    if seconds is None:
        return "unknown"
    sec = max(0.0, seconds)
    if sec < 60:
        return f"{sec:.0f}s"
    if sec < 3600:
        return f"{sec / 60:.1f}m"
    if sec < 86400:
        return f"{sec / 3600:.1f}h"
    return f"{sec / 86400:.1f}d"


def _format_bool_opt(val: Any) -> str:
    if val is None:
        return "n/a"
    if isinstance(val, bool):
        return "true" if val else "false"
    return "n/a"


def summarize_journal_entries(entries: List[Dict[str, Any]]) -> Dict[str, Any]:
    state_counts: Counter = Counter()
    latencies: List[float] = []
    acked_without_latency = 0
    telegram_fallback_count = 0

    for entry in entries:
        raw_state = entry.get("state")
        state = str(raw_state).strip().lower() if isinstance(raw_state, str) and raw_state.strip() else "unknown"
        state_counts[state] += 1

        if bool(entry.get("telegram_fallback_sent")):
            telegram_fallback_count += 1

        if state == "acked":
            sent_at = _to_float(entry.get("sent_at"))
            acked_at = _to_float(entry.get("acked_at"))
            if sent_at is not None and acked_at is not None:
                latencies.append(max(0.0, acked_at - sent_at))
            else:
                acked_without_latency += 1

    latencies.sort()
    lat_count = len(latencies)
    le_10 = sum(1 for x in latencies if x <= 10.0)
    between_10_60 = sum(1 for x in latencies if 10.0 < x <= 60.0)
    le_60_cum = le_10 + between_10_60
    gt_60 = sum(1 for x in latencies if x > 60.0)

    def _pct(part: int) -> float:
        return round((part / lat_count) * 100.0, 1) if lat_count > 0 else 0.0

    return {
        "total": len(entries),
        "states": dict(sorted(state_counts.items())),
        "unacked": state_counts.get("unacked", 0),
        "telegram_fallback_sent": telegram_fallback_count,
        "acked_with_latency": lat_count,
        "acked_without_latency": acked_without_latency,
        "latency_le_10s": le_10,
        "latency_le_10s_pct": _pct(le_10),
        "latency_10s_to_60s": between_10_60,
        "latency_10s_to_60s_pct": _pct(between_10_60),
        "latency_le_60s_cum": le_60_cum,
        "latency_le_60s_cum_pct": _pct(le_60_cum),
        "latency_gt_60s": gt_60,
        "latency_gt_60s_pct": _pct(gt_60),
        "latency_avg_s": round(statistics.mean(latencies), 2) if lat_count > 0 else None,
        "latency_median_s": round(statistics.median(latencies), 2) if lat_count > 0 else None,
        "latency_p95_s": round(_compute_p95(latencies), 2) if lat_count > 0 else None,
    }


def _render_journal_bucket(lines: List[str], title: str, stats: Dict[str, Any]) -> None:
    lines.append(f"  [{title}]")
    lines.append(f"    total                  : {stats['total']}")
    if stats["states"]:
        dist = ", ".join(f"{k}={v}" for k, v in stats["states"].items())
    else:
        dist = "(none)"
    lines.append(f"    states                 : {dist}")
    lines.append(f"    unacked                : {stats['unacked']}")
    lines.append(f"    telegram_fallback_sent : {stats['telegram_fallback_sent']}")

    lat_n = stats["acked_with_latency"]
    no_lat = stats["acked_without_latency"]
    if lat_n > 0:
        lines.append(
            f"    acked latency (n={lat_n}, missing sent_at/acked_at={no_lat}):"
        )
        lines.append(
            f"      <=10s                : {stats['latency_le_10s']} ({stats['latency_le_10s_pct']:.1f}%)"
        )
        lines.append(
            f"      10s-60s              : {stats['latency_10s_to_60s']} ({stats['latency_10s_to_60s_pct']:.1f}%) "
            f"[cumulative <=60s: {stats['latency_le_60s_cum']} ({stats['latency_le_60s_cum_pct']:.1f}%)]"
        )
        lines.append(
            f"      >60s                 : {stats['latency_gt_60s']} ({stats['latency_gt_60s_pct']:.1f}%)"
        )
        lines.append(
            f"      avg / median / p95   : {stats['latency_avg_s']:.2f}s / "
            f"{stats['latency_median_s']:.2f}s / {stats['latency_p95_s']:.2f}s"
        )
    else:
        lines.append(
            f"    acked latency          : no complete samples (missing sent_at/acked_at={no_lat})"
        )


def build_report(
    base_dir: str,
    hours: Optional[float] = None,
    now: Optional[float] = None,
) -> str:
    now_ts = time.time() if now is None else float(now)
    cutoff_ts = (now_ts - hours * 3600.0) if hours is not None else None
    now_local = datetime.fromtimestamp(now_ts).strftime("%Y-%m-%d %H:%M:%S")
    window_label = f"last {hours:g}h" if hours is not None else "all entries in file"

    lines: List[str] = [
        "=== ANI PriceAlert Delivery Report (NR0, read-only) ===",
        f"dir    : {base_dir}",
        f"now    : {now_local} (server local time, epoch {int(now_ts)})",
        f"window : {window_label}",
        "",
    ]

    # --- 1) Delivery Journal ---
    lines.append(f"--- Journal ({JOURNAL_FILENAME}) ---")
    journal_data, journal_err = _load_json_dict(os.path.join(base_dir, JOURNAL_FILENAME))
    if journal_err is not None:
        lines.append(f"  status: {journal_err}")
    elif not journal_data:
        lines.append("  status: empty object (0 entries)")
    else:
        overall_entries: List[Dict[str, Any]] = []
        night_entries: List[Dict[str, Any]] = []
        skipped_invalid = 0
        skipped_out_of_window = 0
        skipped_missing_queued_at = 0

        for entry in journal_data.values():
            if not isinstance(entry, dict):
                skipped_invalid += 1
                continue
            queued_at = _to_float(entry.get("queued_at"))
            if cutoff_ts is not None:
                if queued_at is None:
                    skipped_missing_queued_at += 1
                    continue
                if queued_at < cutoff_ts or queued_at > now_ts:
                    skipped_out_of_window += 1
                    continue
            overall_entries.append(entry)
            if queued_at is not None and _is_night_hour(queued_at):
                night_entries.append(entry)

        if skipped_out_of_window or skipped_missing_queued_at or skipped_invalid:
            lines.append(
                f"  filter: kept={len(overall_entries)}, "
                f"out_of_window={skipped_out_of_window}, "
                f"missing_queued_at={skipped_missing_queued_at}, "
                f"invalid_entries={skipped_invalid}"
            )
        _render_journal_bucket(lines, "Overall", summarize_journal_entries(overall_entries))
        _render_journal_bucket(
            lines,
            f"Night ({NIGHT_START_HOUR:02d}:00-{NIGHT_END_HOUR:02d}:00 server local, by queued_at)",
            summarize_journal_entries(night_entries),
        )
    lines.append("")

    # --- 2) FCM Outbox ---
    lines.append(f"--- Outbox ({OUTBOX_FILENAME}) ---")
    outbox_data, outbox_err = _load_json_dict(os.path.join(base_dir, OUTBOX_FILENAME))
    if outbox_err is not None:
        lines.append(f"  status: {outbox_err}")
    elif not outbox_data:
        lines.append("  active_entries : 0")
        lines.append("  resend_count   : (none)")
    else:
        active_count = 0
        expired_count = 0
        invalid_count = 0
        resend_counts: Counter = Counter()

        for entry in outbox_data.values():
            if not isinstance(entry, dict):
                invalid_count += 1
                continue
            expires_at = _to_float(entry.get("expires_at"))
            if expires_at is not None and expires_at <= now_ts:
                expired_count += 1
                continue
            active_count += 1
            rc = _to_int(entry.get("resend_count"))
            resend_counts[rc if rc is not None else "unknown"] += 1

        lines.append(f"  active_entries : {active_count}")
        if expired_count:
            lines.append(f"  expired_skipped: {expired_count}")
        if invalid_count:
            lines.append(f"  invalid_entries: {invalid_count}")
        if resend_counts:
            def _sort_key(item: Tuple[Any, int]) -> Tuple[int, Any]:
                k = item[0]
                return (0, k) if isinstance(k, int) else (1, str(k))

            dist = ", ".join(f"{k}={v}" for k, v in sorted(resend_counts.items(), key=_sort_key))
        else:
            dist = "(none)"
        lines.append(f"  resend_count   : {dist}")
    lines.append("")

    # --- 3) Device Health ---
    lines.append(f"--- Devices ({DEVICE_HEALTH_FILENAME}) ---")
    devices_data, devices_err = _load_json_dict(os.path.join(base_dir, DEVICE_HEALTH_FILENAME))
    if devices_err is not None:
        lines.append(f"  status: {devices_err}")
    elif not devices_data:
        lines.append("  devices: 0")
    else:
        rows: List[Tuple[float, str]] = []
        silent_count = 0
        invalid_devices = 0

        for raw_key, rec in devices_data.items():
            if not isinstance(rec, dict):
                invalid_devices += 1
                continue
            user_hash = _hash_user_id(str(raw_key))
            received_at = _to_float(rec.get("received_at"))
            age_s = max(0.0, now_ts - received_at) if received_at is not None else None
            is_silent = age_s is not None and age_s > SILENT_DEVICE_AGE_SECONDS
            if is_silent:
                silent_count += 1
            flag = " [SILENT]" if is_silent else ""
            batt = _format_bool_opt(rec.get("battery_unrestricted"))
            fgs = _format_bool_opt(rec.get("fgs_running"))
            notif = _format_bool_opt(rec.get("notifications_enabled"))
            raw_ver = rec.get("app_version")
            app_ver = str(raw_ver).strip()[:32] if isinstance(raw_ver, str) and raw_ver.strip() else "n/a"
            line = (
                f"  {user_hash} | age={_format_duration(age_s)}{flag} | "
                f"batt={batt} | fgs={fgs} | notif={notif} | ver={app_ver}"
            )
            sort_val = age_s if age_s is not None else float("inf")
            rows.append((sort_val, line))

        rows.sort(key=lambda r: (-r[0], r[1]))
        lines.append(f"  devices: {len(rows)} (silent>{SILENT_DEVICE_AGE_SECONDS // 60}m: {silent_count})")
        if invalid_devices:
            lines.append(f"  invalid_entries: {invalid_devices}")
        for _, line in rows:
            lines.append(line)
    lines.append("")

    # --- 4) Heartbeat Gaps (NR0b-1) ---
    lines.append(f"--- Heartbeat Gaps ({HEARTBEAT_HISTORY_FILENAME}) ---")
    history_records, history_invalid, history_err = _load_heartbeat_history(
        os.path.join(base_dir, HEARTBEAT_HISTORY_FILENAME)
    )
    if history_err is not None:
        lines.append(f"  status: {history_err}")
    else:
        by_user: Dict[str, List[float]] = defaultdict(list)
        out_of_window = 0
        assert history_records is not None
        for user_hash, ts in history_records:
            if cutoff_ts is not None and (ts < cutoff_ts or ts > now_ts):
                out_of_window += 1
                continue
            by_user[user_hash].append(ts)

        if history_invalid or out_of_window:
            kept_total = sum(len(v) for v in by_user.values())
            lines.append(
                f"  filter: kept={kept_total}, out_of_window={out_of_window}, "
                f"invalid_lines={history_invalid}"
            )

        if not by_user:
            lines.append("  no heartbeats in window")
        else:
            gap_threshold = SILENT_DEVICE_AGE_SECONDS
            user_blocks: List[Tuple[float, str, List[str]]] = []
            for user_hash, timestamps in by_user.items():
                timestamps.sort()
                max_gap: Optional[float] = None
                big_gaps: List[Tuple[float, float, float]] = []
                for idx in range(1, len(timestamps)):
                    prev_ts = timestamps[idx - 1]
                    curr_ts = timestamps[idx]
                    gap_s = curr_ts - prev_ts
                    if max_gap is None or gap_s > max_gap:
                        max_gap = gap_s
                    if gap_s > gap_threshold:
                        big_gaps.append((prev_ts, curr_ts, gap_s))

                block_lines = [
                    f"  {user_hash} | count={len(timestamps)} | "
                    f"max_gap={_format_duration(max_gap) if max_gap is not None else 'n/a'} | "
                    f"gaps>{gap_threshold // 60}m={len(big_gaps)}"
                ]
                for start_ts, end_ts, gap_s in big_gaps:
                    block_lines.append(
                        f"    gap {_format_duration(gap_s)}: "
                        f"{_format_local_time(start_ts)} -> {_format_local_time(end_ts)}"
                    )
                sort_gap = max_gap if max_gap is not None else -1.0
                user_blocks.append((sort_gap, user_hash, block_lines))

            user_blocks.sort(key=lambda item: (-item[0], item[1]))
            for _, _, block_lines in user_blocks:
                lines.extend(block_lines)

    return "\n".join(lines) + "\n"


def parse_args(argv: Optional[List[str]] = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Generate a read-only ANI PriceAlert delivery & device health report (no PII)."
    )
    parser.add_argument("--dir", required=True, dest="base_dir", help="Directory with JSON state files")
    parser.add_argument(
        "--hours",
        type=float,
        default=None,
        help="Optional lookback window in hours (e.g. 24) based on queued_at",
    )
    parser.add_argument(
        "--now",
        type=float,
        default=None,
        help="Optional reference epoch timestamp in seconds",
    )
    return parser.parse_args(argv)


def main(argv: Optional[List[str]] = None) -> int:
    args = parse_args(argv)
    if not os.path.isdir(args.base_dir):
        print(f"[ERROR] Directory not found: {args.base_dir}", file=sys.stderr)
        return 2
    if args.hours is not None and (not math.isfinite(args.hours) or args.hours <= 0):
        print(f"[ERROR] --hours must be a positive number, got {args.hours}", file=sys.stderr)
        return 2
    if args.now is not None and not math.isfinite(args.now):
        print(f"[ERROR] --now must be a finite epoch timestamp, got {args.now}", file=sys.stderr)
        return 2

    sys.stdout.write(build_report(args.base_dir, hours=args.hours, now=args.now))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
