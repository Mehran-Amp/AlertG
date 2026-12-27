import json
import os
import stat
import subprocess
import sys
import tempfile
import unittest
from datetime import datetime, timedelta, timezone

import app.billing_cafebazaar as billing
import scripts.backup_entitlements as backup_script


class TestBackupEntitlements(unittest.TestCase):
    def setUp(self):
        self._tmp_dir = tempfile.TemporaryDirectory()
        self.data_dir = self._tmp_dir.name
        self.src_path = os.path.join(self.data_dir, "entitlements.json")
        self.backups_dir = os.path.join(self.data_dir, "backups")
        self.now = datetime(2026, 12, 27, 10, 0, 0, tzinfo=timezone.utc)

    def tearDown(self):
        self._tmp_dir.cleanup()

    def _write_valid_store(self, acct_id: str = "acct_bkp_1", tier: str = "premium") -> dict:
        expires = (self.now + timedelta(days=90)).replace(microsecond=0).isoformat().replace("+00:00", "Z")
        data = {
            "schema_version": 1,
            "entitlements": {
                acct_id: {
                    "tier": tier,
                    "source": "cafebazaar",
                    "sku_id": f"anipricealert_{tier}_quarterly",
                    "product_type": "consumable",
                    "token_hash": "hash_bkp_test",
                    "expires_at": expires,
                    "auto_renewing": False,
                    "updated_at": self.now.replace(microsecond=0).isoformat().replace("+00:00", "Z"),
                }
            },
            "used_tokens": {
                "hash_bkp_test": {
                    "acct_id": acct_id,
                    "tier": tier,
                    "expires_at": expires,
                }
            },
        }
        with open(self.src_path, "w", encoding="utf-8") as f:
            json.dump(data, f, indent=2, sort_keys=True)
        return data

    def test_creates_atomic_chmod_600_backup_with_expected_name_and_one_line_output(self):
        expected = self._write_valid_store()
        code, msg = backup_script.run_backup(data_dir=self.data_dir, now_utc=self.now)
        self.assertEqual(code, 0)
        self.assertEqual(len(msg.splitlines()), 1)
        self.assertIn("kept=1, deleted=0", msg)

        target = os.path.join(self.backups_dir, "entitlements-20261227.json")
        self.assertTrue(os.path.isfile(target))
        self.assertFalse(os.path.exists(f"{target}.tmp"))

        if os.name == "posix":
            mode = stat.S_IMODE(os.stat(target).st_mode)
            self.assertEqual(mode, 0o600)

        with open(target, "r", encoding="utf-8") as f:
            loaded = json.load(f)
        self.assertEqual(loaded, expected)

    def test_rotation_keeps_newest_14_files_and_deletes_older(self):
        self._write_valid_store()
        os.makedirs(self.backups_dir, exist_ok=True)
        # Seed 16 prior daily backups (20261211 .. 20261226) plus an unrelated file.
        for day_offset in range(16, 0, -1):
            d = (self.now - timedelta(days=day_offset)).strftime("%Y%m%d")
            with open(os.path.join(self.backups_dir, f"entitlements-{d}.json"), "w", encoding="utf-8") as f:
                f.write('{"entitlements": {}, "used_tokens": {}}')
        unrelated = os.path.join(self.backups_dir, "entitlements-manual-note.json")
        with open(unrelated, "w", encoding="utf-8") as f:
            f.write("keep me")

        code, msg = backup_script.run_backup(data_dir=self.data_dir, now_utc=self.now)
        self.assertEqual(code, 0)
        self.assertEqual(len(msg.splitlines()), 1)
        self.assertIn("kept=14, deleted=3", msg)

        remaining = sorted(
            name for name in os.listdir(self.backups_dir)
            if name.startswith("entitlements-") and name.endswith(".json") and name != "entitlements-manual-note.json"
        )
        self.assertEqual(len(remaining), 14)
        self.assertEqual(remaining[0], "entitlements-20261214.json")
        self.assertEqual(remaining[-1], "entitlements-20261227.json")
        self.assertTrue(os.path.isfile(unrelated))

    def test_rejects_missing_or_corrupt_source_without_creating_backup(self):
        # Missing source file
        code, msg = backup_script.run_backup(data_dir=self.data_dir, now_utc=self.now)
        self.assertNotEqual(code, 0)
        self.assertEqual(len(msg.splitlines()), 1)
        self.assertFalse(os.path.exists(self.backups_dir))

        # Invalid JSON, non-dict, missing entitlements, missing used_tokens
        bad_payloads = [
            "{not json",
            "[]",
            "null",
            '{"entitlements": {}}',
            '{"used_tokens": {}}',
        ]
        for payload in bad_payloads:
            with self.subTest(payload=payload):
                with open(self.src_path, "w", encoding="utf-8") as f:
                    f.write(payload)
                code, msg = backup_script.run_backup(data_dir=self.data_dir, now_utc=self.now)
                self.assertNotEqual(code, 0)
                self.assertEqual(len(msg.splitlines()), 1)
                self.assertFalse(os.path.exists(self.backups_dir))

    def test_dry_run_writes_and_deletes_nothing(self):
        self._write_valid_store()
        code, msg = backup_script.run_backup(data_dir=self.data_dir, dry_run=True, now_utc=self.now)
        self.assertEqual(code, 0)
        self.assertEqual(len(msg.splitlines()), 1)
        self.assertTrue(msg.startswith("DRY-RUN backup_entitlements:"))
        self.assertFalse(os.path.exists(self.backups_dir))

        # Also test CLI --dry-run with DATA_DIR env when 15 backups exist (no deletions).
        os.makedirs(self.backups_dir, exist_ok=True)
        for day_offset in range(15, 0, -1):
            d = (self.now - timedelta(days=day_offset)).strftime("%Y%m%d")
            with open(os.path.join(self.backups_dir, f"entitlements-{d}.json"), "w", encoding="utf-8") as f:
                f.write('{"entitlements": {}, "used_tokens": {}}')
        before_files = sorted(os.listdir(self.backups_dir))

        env = os.environ.copy()
        env["DATA_DIR"] = self.data_dir
        script_path = os.path.abspath(backup_script.__file__)
        proc = subprocess.run(
            [sys.executable, script_path, "--dry-run"],
            env=env,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(proc.returncode, 0, msg=proc.stderr)
        self.assertEqual(len(proc.stdout.strip().splitlines()), 1)
        self.assertEqual(sorted(os.listdir(self.backups_dir)), before_files)

    def test_integration_load_store_unlocked_recovers_from_script_backup(self):
        self._write_valid_store(acct_id="acct_s4b_recover", tier="premium")
        code, _ = backup_script.run_backup(data_dir=self.data_dir, now_utc=self.now)
        self.assertEqual(code, 0)

        # Corrupt main file with no .prev present -> BILL-S4a must recover from BILL-S4b backup.
        with open(self.src_path, "w", encoding="utf-8") as f:
            f.write("{corrupted_main_file")

        with self.assertLogs("anipricealert.billing", level="ERROR") as cm:
            recovered = billing._load_store_unlocked(self.src_path)

        self.assertIn("acct_s4b_recover", recovered["entitlements"])
        self.assertEqual(recovered["entitlements"]["acct_s4b_recover"]["tier"], "premium")
        self.assertIn("entitlements recovered from entitlements-20261227.json", "\n".join(cm.output))

        # Verify restored main file is valid JSON and original corrupt file was quarantined.
        with open(self.src_path, "r", encoding="utf-8") as f:
            restored_disk = json.load(f)
        self.assertEqual(restored_disk["entitlements"]["acct_s4b_recover"]["tier"], "premium")
        bad_files = [name for name in os.listdir(self.data_dir) if name.startswith("entitlements.json.bad.")]
        self.assertEqual(len(bad_files), 1)
