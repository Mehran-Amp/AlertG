#!/usr/bin/env python3
"""Pre-AC4a read-only audit of user_id values in alerts_data.json.

Prints ONLY counts and masked identifiers (`mask_identifier`); never prints full
emails or raw user IDs and never modifies any file on disk.
"""

from __future__ import annotations

import json
import os
import sys
from collections import Counter
from typing import Dict

PROJECT_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
if PROJECT_ROOT not in sys.path:
    sys.path.insert(0, PROJECT_ROOT)


def _mask(val: str) -> str:
    clean = str(val or "").strip()
    if not clean:
        return "<empty>"
    if len(clean) <= 3:
        return "***" + clean
    return "***" + clean[-3:]


def audit_alerts_file(path: str) -> Dict[str, object]:
    if not os.path.exists(path):
        return {
            "path": path,
            "exists": False,
            "total_alerts": 0,
            "guest_user_default": 0,
            "empty_user_id": 0,
            "acct_ids_masked": {},
            "legacy_non_guest_masked": {},
        }

    with open(path, "r", encoding="utf-8") as f:
        raw = json.load(f)

    if isinstance(raw, dict):
        items = raw.get("alerts") if isinstance(raw.get("alerts"), list) else []
    elif isinstance(raw, list):
        items = raw
    else:
        items = []

    guest_count = 0
    empty_count = 0
    acct_counts: Counter[str] = Counter()
    legacy_counts: Counter[str] = Counter()

    for item in items:
        if not isinstance(item, dict):
            continue
        uid = str(item.get("user_id") or "").strip()
        uid_lower = uid.lower()
        if not uid:
            empty_count += 1
        elif uid_lower == "user_default":
            guest_count += 1
        elif uid_lower.startswith("acct_"):
            acct_counts[_mask(uid)] += 1
        else:
            legacy_counts[_mask(uid)] += 1

    return {
        "path": path,
        "exists": True,
        "total_alerts": len(items),
        "guest_user_default": guest_count,
        "empty_user_id": empty_count,
        "acct_ids_masked": dict(acct_counts),
        "legacy_non_guest_masked": dict(legacy_counts),
    }


def main() -> int:
    if len(sys.argv) > 1:
        alerts_path = sys.argv[1]
    else:
        try:
            import app.config as config
            alerts_path = getattr(config, "ALERTS_DATA_FILE", "alerts_data.json")
        except Exception:
            alerts_path = "alerts_data.json"

    summary = audit_alerts_file(alerts_path)
    print(f"Alerts file: {summary['path']} (exists={summary['exists']})")
    print(f"Total alerts: {summary['total_alerts']}")
    print(f"  user_default (guest): {summary['guest_user_default']}")
    print(f"  empty user_id:        {summary['empty_user_id']}")

    acct_map = summary["acct_ids_masked"]
    print(f"  acct_* accounts:      {sum(acct_map.values())} alerts across {len(acct_map)} masked id(s)")
    for masked, cnt in sorted(acct_map.items()):
        print(f"    acct:{masked} -> {cnt}")

    legacy_map = summary["legacy_non_guest_masked"]
    print(f"  legacy non-guest IDs: {sum(legacy_map.values())} alerts across {len(legacy_map)} masked id(s)")
    for masked, cnt in sorted(legacy_map.items()):
        print(f"    {masked} -> {cnt}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
