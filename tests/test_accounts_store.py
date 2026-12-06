"""Phase AC1 tests: app/accounts.py account, identity, and session store."""

from __future__ import annotations

import asyncio
import json
import os
import tempfile
import unittest

import app.accounts as accounts
import app.config as config


class TestAccountsStore(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self._orig_data_dir = config.DATA_DIR
        self._orig_now_fn = accounts._now_fn
        config.DATA_DIR = self._tmp.name
        accounts.reset_cache_for_testing()

    def tearDown(self):
        accounts._now_fn = self._orig_now_fn
        accounts.reset_cache_for_testing()
        config.DATA_DIR = self._orig_data_dir
        self._tmp.cleanup()

    async def test_create_account_and_idempotency(self):
        acct_id, created = await accounts.get_or_create_account_for_identity(
            "google",
            "  sub_12345  ",
            email="  User.Example@Gmail.COM ",
        )
        self.assertTrue(created)
        self.assertTrue(acct_id.startswith("acct_"))
        self.assertEqual(len(acct_id), 5 + 32)

        acct_id2, created2 = await accounts.get_or_create_account_for_identity(
            "google",
            "sub_12345",
            email="user.example@gmail.com",
        )
        self.assertFalse(created2)
        self.assertEqual(acct_id2, acct_id)

        idents = await accounts.list_identities(acct_id)
        self.assertEqual(len(idents), 1)
        self.assertEqual(idents[0]["provider"], "google")
        self.assertEqual(idents[0]["subject"], "sub_12345")
        self.assertEqual(idents[0]["email"], "user.example@gmail.com")

    async def test_input_validation_rejects_bad_provider_and_empty_subject(self):
        with self.assertRaises(ValueError):
            await accounts.get_or_create_account_for_identity("facebook", "123")
        with self.assertRaises(ValueError):
            await accounts.get_or_create_account_for_identity("google", "   ")

    async def test_link_two_identities_conflict_and_unlink(self):
        acct_a, _ = await accounts.get_or_create_account_for_identity(
            "google", "g_sub_1", email="a@example.com"
        )
        acct_b, _ = await accounts.get_or_create_account_for_identity(
            "google", "g_sub_2", email="b@example.com"
        )

        # Cannot unlink the last remaining identity
        with self.assertRaises(accounts.LastIdentityError):
            await accounts.unlink_identity(acct_a, "google")

        # Link Telegram to acct_a
        await accounts.link_identity(acct_a, "telegram", "99887766", username="trader_ali")
        # Re-linking same identity to same account is idempotent
        await accounts.link_identity(acct_a, "telegram", "99887766", username="trader_ali")

        idents_a = await accounts.list_identities(acct_a)
        self.assertEqual({i["provider"] for i in idents_a}, {"google", "telegram"})

        # Linking acct_a's telegram identity to acct_b must raise IdentityAlreadyLinked
        with self.assertRaises(accounts.IdentityAlreadyLinked):
            await accounts.link_identity(acct_b, "telegram", "99887766")

        # Now unlinking one of two identities succeeds, and unlinking the remaining one fails
        self.assertTrue(await accounts.unlink_identity(acct_a, "google"))
        with self.assertRaises(accounts.LastIdentityError):
            await accounts.unlink_identity(acct_a, "telegram")

    async def test_session_lifecycle_expiry_revoke_and_no_raw_tokens_on_disk(self):
        fake_now = [1_750_000_000]
        accounts._now_fn = lambda: fake_now[0]

        acct_id, _ = await accounts.get_or_create_account_for_identity("telegram", "55443322")
        raw_fcm = "fcm_secret_device_token_999999999999"
        raw_tok = await accounts.create_session(acct_id, fcm_token=raw_fcm, ttl_days=180)
        raw_tok2 = await accounts.create_session(acct_id, ttl_days=10)

        self.assertEqual(await accounts.resolve_session(raw_tok), acct_id)
        self.assertIsNone(await accounts.resolve_session("wrong_token"))

        # Check disk file contains ZERO raw tokens or raw FCM tokens
        path = accounts.get_accounts_file_path()
        with open(path, "r", encoding="utf-8") as f:
            raw_disk = f.read()
        self.assertNotIn(raw_tok, raw_disk)
        self.assertNotIn(raw_tok2, raw_disk)
        self.assertNotIn(raw_fcm, raw_disk)
        self.assertIn(accounts.hash_token(raw_tok), raw_disk)

        # Hourly refresh throttle checks
        data_before = json.loads(raw_disk)
        tok_hash = accounts.hash_token(raw_tok)
        self.assertEqual(data_before["sessions"][tok_hash]["last_used"], 1_750_000_000)

        # +30 minutes: should NOT write/bump last_used yet
        fake_now[0] += 1800
        self.assertEqual(await accounts.resolve_session(raw_tok), acct_id)
        with open(path, "r", encoding="utf-8") as f:
            data_mid = json.load(f)
        self.assertEqual(data_mid["sessions"][tok_hash]["last_used"], 1_750_000_000)

        # +61 minutes total: should bump last_used & expires_at
        fake_now[0] += 1860
        self.assertEqual(await accounts.resolve_session(raw_tok), acct_id)
        with open(path, "r", encoding="utf-8") as f:
            data_after = json.load(f)
        self.assertEqual(data_after["sessions"][tok_hash]["last_used"], fake_now[0])

        # Advance 11 days -> raw_tok2 (10d TTL) expires and resolves to None
        fake_now[0] += 11 * 86400
        self.assertIsNone(await accounts.resolve_session(raw_tok2))
        self.assertEqual(await accounts.resolve_session(raw_tok), acct_id)

        # Revoke single session & all sessions
        self.assertTrue(await accounts.revoke_session(raw_tok))
        self.assertIsNone(await accounts.resolve_session(raw_tok))

        raw_tok3 = await accounts.create_session(acct_id)
        raw_tok4 = await accounts.create_session(acct_id)
        self.assertEqual(await accounts.revoke_all_sessions(acct_id), 2)
        self.assertIsNone(await accounts.resolve_session(raw_tok3))
        self.assertIsNone(await accounts.resolve_session(raw_tok4))

    async def test_reload_from_disk_after_cache_reset(self):
        acct_id, _ = await accounts.get_or_create_account_for_identity(
            "google", "persist_sub", email="persist@example.com"
        )
        tok = await accounts.create_session(acct_id)

        accounts.reset_cache_for_testing()
        resolved = await accounts.resolve_session(tok)
        self.assertEqual(resolved, acct_id)
        idents = await accounts.list_identities(acct_id)
        self.assertEqual(len(idents), 1)
        self.assertEqual(idents[0]["email"], "persist@example.com")

    async def test_corrupt_and_empty_file_recovers_with_bak_without_crash(self):
        path = accounts.get_accounts_file_path()
        with open(path, "w", encoding="utf-8") as f:
            f.write("{corrupt json!!!")

        self.assertIsNone(await accounts.resolve_session("anything"))
        self.assertTrue(os.path.exists(f"{path}.bak"))

        # Empty file case
        with open(path, "w", encoding="utf-8") as f:
            f.write("")
        accounts.reset_cache_for_testing()
        acct_id, created = await accounts.get_or_create_account_for_identity("google", "after_corrupt")
        self.assertTrue(created)
        self.assertTrue(acct_id.startswith("acct_"))

    async def test_concurrent_get_or_create_creates_single_account(self):
        results = await asyncio.gather(
            *[
                accounts.get_or_create_account_for_identity(
                    "google", "race_sub_1", email="race@example.com"
                )
                for _ in range(20)
            ]
        )
        acct_ids = {r[0] for r in results}
        created_flags = [r[1] for r in results]
        self.assertEqual(len(acct_ids), 1)
        self.assertEqual(sum(1 for c in created_flags if c), 1)
        self.assertEqual(sum(1 for c in created_flags if not c), 19)

    async def test_delete_account_clears_identities_and_sessions(self):
        acct_id, _ = await accounts.get_or_create_account_for_identity("google", "del_sub")
        await accounts.link_identity(acct_id, "telegram", "776655")
        tok = await accounts.create_session(acct_id)

        self.assertTrue(await accounts.delete_account(acct_id))
        self.assertIsNone(await accounts.resolve_session(tok))
        self.assertIsNone(await accounts.get_account(acct_id))
        self.assertEqual(await accounts.list_identities(acct_id), [])

        # Re-signing in with the same identity creates a brand new account ID
        new_acct, created = await accounts.get_or_create_account_for_identity("google", "del_sub")
        self.assertTrue(created)
        self.assertNotEqual(new_acct, acct_id)


if __name__ == "__main__":
    unittest.main()
