#!/usr/bin/env python3
"""Daily atomic backup & rotation utility for CafeBazaar entitlements.json.

Standard-library only. Resolves DATA_DIR and entitlements.json identically to
app/billing_cafebazaar.py (_get_entitlements_path), validates that the source is
a valid JSON dict containing both `entitlements` and `used_tokens` dicts, writes
an atomic chmod-600 copy to `<DATA_DIR>/backups/entitlements-YYYYMMDD.json`, and
retains the newest 14 daily backup files.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
from datetime import datetime, timezone
from typing import List, Optional, Tuple

BACKUP_NAME_RE = re.compile(r"^entitlements-\d{8}\.json$")
DEFAULT_KEEP_COUNT = 14


def resolve_entitlements_path(data_dir: Optional[str] = None) -> Tuple[str, str]:
    """Return (data_dir, entitlements_path) matching app/billing_cafebazaar.py."""
    raw_dir = os.getenv("DATA_DIR", ".") if data_dir is None else data_dir
    resolved_dir = raw_dir or "."
    if resolved_dir == ".":
        return ".", "entitlements.json"
    return resolved_dir, os.path.join(resolved_dir, "entitlements.json")


def _validate_store_bytes(raw: bytes) -> Tuple[bool, str]:
    try:
        parsed = json.loads(raw.decode("utf-8"))
    except UnicodeDecodeError:
        return False, "source file is not valid UTF-8"
    except json.JSONDecodeError as exc:
        return False, f"invalid JSON ({exc.msg})"
    if not isinstance(parsed, dict):
        return False, "JSON root must be an object"
    if not isinstance(parsed.get("entitlements"), dict):
        return False, "missing or invalid 'entitlements' dict"
    if not isinstance(parsed.get("used_tokens"), dict):
        return False, "missing or invalid 'used_tokens' dict"
    return True, ""


def _write_atomic_600(target_path: str, raw: bytes) -> None:
    parent = os.path.dirname(target_path)
    if parent:
        os.makedirs(parent, exist_ok=True)
    tmp_path = f"{target_path}.tmp"
    fd = os.open(tmp_path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(raw)
            f.flush()
            os.fsync(f.fileno())
        os.chmod(tmp_path, 0o600)
        os.replace(tmp_path, target_path)
    except Exception:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        raise


def _list_daily_backups(backups_dir: str) -> List[str]:
    if not os.path.isdir(backups_dir):
        return []
    names = []
    for name in os.listdir(backups_dir):
        if BACKUP_NAME_RE.fullmatch(name):
            full = os.path.join(backups_dir, name)
            if os.path.isfile(full):
                names.append(name)
    return sorted(names)


def run_backup(
    *,
    data_dir: Optional[str] = None,
    keep: int = DEFAULT_KEEP_COUNT,
    dry_run: bool = False,
    now_utc: Optional[datetime] = None,
) -> Tuple[int, str]:
    """Execute backup + rotation and return (exit_code, single_line_message)."""
    if keep < 1:
        return 1, "ERROR backup_entitlements: keep count must be >= 1"

    resolved_dir, src_path = resolve_entitlements_path(data_dir)
    if not os.path.isfile(src_path):
        return 1, f"ERROR backup_entitlements: source file not found: {src_path}"

    try:
        with open(src_path, "rb") as f:
            raw = f.read()
    except OSError as exc:
        return 1, f"ERROR backup_entitlements: failed to read {src_path}: {exc}"

    ok, err_reason = _validate_store_bytes(raw)
    if not ok:
        return 1, f"ERROR backup_entitlements: invalid store file {src_path}: {err_reason}"

    now = now_utc if now_utc is not None else datetime.now(timezone.utc)
    date_tag = now.astimezone(timezone.utc).strftime("%Y%m%d")
    backups_dir = os.path.join(resolved_dir, "backups")
    target_name = f"entitlements-{date_tag}.json"
    target_path = os.path.join(backups_dir, target_name)

    existing = _list_daily_backups(backups_dir)
    planned = sorted(set(existing) | {target_name})
    to_delete = planned[:-keep] if len(planned) > keep else []
    kept_count = len(planned) - len(to_delete)

    if dry_run:
        return (
            0,
            f"DRY-RUN backup_entitlements: would write {target_path} (kept={kept_count}, deleted={len(to_delete)})",
        )

    try:
        _write_atomic_600(target_path, raw)
    except OSError as exc:
        return 1, f"ERROR backup_entitlements: failed to write {target_path}: {exc}"

    deleted_count = 0
    for name in to_delete:
        full = os.path.join(backups_dir, name)
        try:
            os.unlink(full)
            deleted_count += 1
        except OSError as exc:
            return 1, f"ERROR backup_entitlements: failed to prune {full}: {exc}"

    return (
        0,
        f"OK backup_entitlements: wrote {target_path} (kept={kept_count}, deleted={deleted_count})",
    )


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        description="Create a validated daily chmod-600 backup of entitlements.json with 14-day rotation."
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Validate source and report planned backup/rotation without writing or deleting files.",
    )
    args = parser.parse_args(argv)
    code, msg = run_backup(dry_run=bool(args.dry_run))
    stream = sys.stdout if code == 0 else sys.stderr
    print(msg, file=stream)
    return code


if __name__ == "__main__":
    raise SystemExit(main())
