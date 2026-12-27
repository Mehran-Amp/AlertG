import json
import os
import tempfile
import unittest
from datetime import datetime, timedelta, timezone

import app.billing_cafebazaar as billing


class TestBillingCafeBazaarCore(unittest.TestCase):
    def setUp(self):
        self._orig_file = billing.ENTITLEMENTS_FILE
        self._tmp_dir = tempfile.TemporaryDirectory()
        billing.ENTITLEMENTS_FILE = os.path.join(self._tmp_dir.name, "entitlements.json")
        billing.reset_billing_caches_for_testing()
        self.now = datetime(2026, 12, 22, 12, 0, 0, tzinfo=timezone.utc)
        self.cfg_oauth = billing.CafeBazaarConfig(
            package_name="com.faridamp.anipricealert",
            product_type="subscription",
            client_id="cid",
            client_secret="csecret",
            refresh_token="rtok",
            pishkhan_api_secret="",
        )
        self.cfg_consumable = billing.CafeBazaarConfig(
            package_name="com.faridamp.anipricealert",
            product_type="consumable",
            client_id="cid",
            client_secret="csecret",
            refresh_token="rtok",
            pishkhan_api_secret="",
        )

    def tearDown(self):
        billing.ENTITLEMENTS_FILE = self._orig_file
        billing.reset_billing_caches_for_testing()
        self._tmp_dir.cleanup()

    def _oauth_poster(self, calls):
        def _post(url, form, headers, timeout):
            calls.append(("POST", url, form))
            return 200, json.dumps({"access_token": "acc_123", "expires_in": 3600})
        return _post

    def test_valid_subscription_persists_hashed_token_and_caches_oauth(self):
        calls = []
        valid_until_ms = int((self.now + timedelta(days=90)).timestamp() * 1000)

        def _get(url, headers, timeout):
            calls.append(("GET", url, headers))
            return 200, json.dumps({
                "kind": "androidpublisher#subscriptionPurchase",
                "validUntilTimestampMsec": str(valid_until_ms),
                "autoRenewing": True,
            })

        res = billing.verify_and_record_purchase(
            acct_id="acct_alice",
            store="cafebazaar",
            sku_id="anipricealert_plus_quarterly",
            purchase_token="raw_secret_tok_abc",
            order_id="ord_1",
            cfg=self.cfg_oauth,
            http_get=_get,
            http_post_form=self._oauth_poster(calls),
            now_utc=self.now,
        )
        self.assertTrue(res.verified)
        self.assertEqual(res.tier, "plus")
        self.assertTrue(res.auto_renewing)
        self.assertFalse(res.should_consume)
        self.assertIn("/api/applications/com.faridamp.anipricealert/subscriptions/anipricealert_plus_quarterly/purchases/raw_secret_tok_abc", calls[1][1])
        self.assertEqual(calls[1][2]["Authorization"], "Bearer acc_123")

        # Raw token must NEVER be written to disk.
        with open(billing.ENTITLEMENTS_FILE, "r", encoding="utf-8") as f:
            raw_disk = f.read()
        self.assertNotIn("raw_secret_tok_abc", raw_disk)
        self.assertIn(billing.hash_purchase_token("raw_secret_tok_abc"), raw_disk)

        ent = billing.get_entitlement("acct_alice", now_utc=self.now)
        self.assertEqual(ent["tier"], "plus")
        self.assertFalse(ent["expired"])

        # Expired entitlement resolves back to free.
        ent_after = billing.get_entitlement("acct_alice", now_utc=self.now + timedelta(days=91))
        self.assertEqual(ent_after["tier"], "free")
        self.assertTrue(ent_after["expired"])

        # Second call reuses cached OAuth token (no second POST /auth/token/).
        valid_until_ms_2 = int((self.now + timedelta(days=365)).timestamp() * 1000)
        billing.verify_and_record_purchase(
            acct_id="acct_alice",
            store="cafebazaar",
            sku_id="anipricealert_premium_yearly",
            purchase_token="raw_secret_tok_def",
            cfg=self.cfg_oauth,
            http_get=lambda u, h, t: (200, json.dumps({"validUntilTimestampMsec": valid_until_ms_2, "autoRenewing": False})),
            http_post_form=self._oauth_poster(calls),
            now_utc=self.now + timedelta(seconds=10),
        )
        post_calls = [c for c in calls if c[0] == "POST"]
        self.assertEqual(len(post_calls), 1)

    def test_replay_across_accounts_rejected_409(self):
        valid_until_ms = int((self.now + timedelta(days=90)).timestamp() * 1000)
        getter = lambda u, h, t: (200, json.dumps({"validUntilTimestampMsec": valid_until_ms}))
        poster = self._oauth_poster([])

        billing.verify_and_record_purchase(
            acct_id="acct_a",
            store="cafebazaar",
            sku_id="anipricealert_plus_quarterly",
            purchase_token="shared_tok_xyz",
            cfg=self.cfg_oauth,
            http_get=getter,
            http_post_form=poster,
            now_utc=self.now,
        )

        with self.assertRaises(billing.BillingError) as ctx:
            billing.verify_and_record_purchase(
                acct_id="acct_b",
                store="cafebazaar",
                sku_id="anipricealert_plus_quarterly",
                purchase_token="shared_tok_xyz",
                cfg=self.cfg_oauth,
                http_get=getter,
                http_post_form=poster,
                now_utc=self.now,
            )
        self.assertEqual(ctx.exception.status_code, 409)
        self.assertEqual(ctx.exception.code, "token_already_used")
        self.assertEqual(billing.get_entitlement("acct_b", now_utc=self.now)["tier"], "free")

    def test_consumable_idempotency_and_should_consume(self):
        cfg_cons = billing.CafeBazaarConfig(
            package_name="com.faridamp.anipricealert",
            product_type="consumable",
            client_id="cid",
            client_secret="csecret",
            refresh_token="rtok",
            pishkhan_api_secret="",
        )
        calls = []

        def _get(url, headers, timeout):
            calls.append(url)
            return 200, json.dumps({"purchaseState": 0, "consumptionState": 1})

        first = billing.verify_and_record_purchase(
            acct_id="acct_c",
            store="cafebazaar",
            sku_id="anipricealert_plus_quarterly",
            purchase_token="cons_tok_1",
            cfg=cfg_cons,
            http_get=_get,
            http_post_form=self._oauth_poster([]),
            now_utc=self.now,
        )
        self.assertTrue(first.should_consume)
        self.assertFalse(first.already_processed)
        self.assertIn("/api/validate/com.faridamp.anipricealert/inapp/anipricealert_plus_quarterly/purchases/cons_tok_1/", calls[0])

        # Retry same token on same account must NOT double-extend expiry.
        second = billing.verify_and_record_purchase(
            acct_id="acct_c",
            store="cafebazaar",
            sku_id="anipricealert_plus_quarterly",
            purchase_token="cons_tok_1",
            cfg=cfg_cons,
            http_get=_get,
            http_post_form=self._oauth_poster([]),
            now_utc=self.now + timedelta(days=2),
        )
        self.assertTrue(second.already_processed)
        self.assertEqual(second.expires_at, first.expires_at)
        self.assertTrue(second.should_consume)
        self.assertEqual(len(calls), 1)

    def test_all_six_consumable_skus_grant_expected_durations(self):
        cfg_cons = billing.CafeBazaarConfig(
            package_name="com.faridamp.anipricealert",
            product_type="consumable",
            client_id="cid",
            client_secret="csecret",
            refresh_token="rtok",
            pishkhan_api_secret="",
        )
        self.assertEqual(billing.TIER_RANK, {"free": 0, "plus": 1, "premium": 2})
        self.assertEqual(len(billing.SKU_CATALOG), 6)

        expected = [
            ("anipricealert_plus_quarterly", "plus", "quarterly", 90),
            ("anipricealert_plus_semiannual", "plus", "semiannual", 180),
            ("anipricealert_plus_yearly", "plus", "yearly", 365),
            ("anipricealert_premium_quarterly", "premium", "quarterly", 90),
            ("anipricealert_premium_semiannual", "premium", "semiannual", 180),
            ("anipricealert_premium_yearly", "premium", "yearly", 365),
        ]
        poster = self._oauth_poster([])
        getter = lambda u, h, t: (200, json.dumps({"purchaseState": 0, "consumptionState": 1}))

        for idx, (sku_id, tier, period, days) in enumerate(expected):
            with self.subTest(sku_id=sku_id):
                self.assertEqual(billing.SKU_CATALOG[sku_id]["period"], period)
                res = billing.verify_and_record_purchase(
                    acct_id=f"acct_sku_{idx}",
                    store="cafebazaar",
                    sku_id=sku_id,
                    purchase_token=f"tok_sku_{idx}",
                    cfg=cfg_cons,
                    http_get=getter,
                    http_post_form=poster,
                    now_utc=self.now,
                )
                expected_exp = (self.now + timedelta(days=days)).replace(microsecond=0).isoformat().replace("+00:00", "Z")
                self.assertTrue(res.verified)
                self.assertEqual(res.tier, tier)
                self.assertEqual(res.expires_at, expected_exp)
                self.assertTrue(res.should_consume)

    def test_monthly_skus_rejected_400_invalid_sku(self):
        for old_sku in ("anipricealert_plus_monthly", "anipricealert_premium_monthly"):
            with self.subTest(sku_id=old_sku):
                with self.assertRaises(billing.BillingError) as ctx:
                    billing.verify_and_record_purchase(
                        acct_id="acct_old_sku",
                        store="cafebazaar",
                        sku_id=old_sku,
                        purchase_token="tok_old",
                        cfg=self.cfg_oauth,
                    )
                self.assertEqual(ctx.exception.status_code, 400)
                self.assertEqual(ctx.exception.code, "invalid_sku")

    def test_load_config_from_env_defaults_to_consumable(self):
        orig_env = os.environ.get("CAFEBAZAAR_PRODUCT_TYPE")
        try:
            os.environ.pop("CAFEBAZAAR_PRODUCT_TYPE", None)
            self.assertEqual(billing.load_config_from_env().product_type, "consumable")

            for val in ("", "   ", "invalid_mode", "monthly"):
                os.environ["CAFEBAZAAR_PRODUCT_TYPE"] = val
                with self.subTest(env_val=val):
                    self.assertEqual(billing.load_config_from_env().product_type, "consumable")

            os.environ["CAFEBAZAAR_PRODUCT_TYPE"] = "subscription"
            self.assertEqual(billing.load_config_from_env().product_type, "subscription")

            os.environ["CAFEBAZAAR_PRODUCT_TYPE"] = "consumable"
            self.assertEqual(billing.load_config_from_env().product_type, "consumable")
        finally:
            if orig_env is None:
                os.environ.pop("CAFEBAZAAR_PRODUCT_TYPE", None)
            else:
                os.environ["CAFEBAZAAR_PRODUCT_TYPE"] = orig_env

    def test_server_product_type_overrides_client_and_warns_without_token(self):
        # Case 1: client sends subscription, server cfg is consumable -> inapp endpoint
        calls_cons = []
        raw_tok_1 = "secret_override_tok_cons_1"
        with self.assertLogs("anipricealert.billing", level="WARNING") as cm_cons:
            res_cons = billing.verify_and_record_purchase(
                acct_id="acct_ovr_1",
                store="cafebazaar",
                sku_id="anipricealert_plus_quarterly",
                purchase_token=raw_tok_1,
                product_type="subscription",
                cfg=self.cfg_consumable,
                http_get=lambda u, h, t: (calls_cons.append(u) or (200, json.dumps({"purchaseState": 0, "consumptionState": 1}))),
                http_post_form=self._oauth_poster([]),
                now_utc=self.now,
            )
        self.assertTrue(res_cons.verified)
        self.assertTrue(res_cons.should_consume)
        self.assertIn("/api/validate/com.faridamp.anipricealert/inapp/anipricealert_plus_quarterly/purchases/", calls_cons[0])
        joined_cons = "\n".join(cm_cons.output)
        self.assertIn("product_type=subscription", joined_cons)
        self.assertIn("product_type=consumable", joined_cons)
        self.assertNotIn(raw_tok_1, joined_cons)

        # Case 2: client sends consumable, server cfg is subscription -> subscription endpoint
        calls_sub = []
        raw_tok_2 = "secret_override_tok_sub_2"
        valid_until_ms = int((self.now + timedelta(days=90)).timestamp() * 1000)
        with self.assertLogs("anipricealert.billing", level="WARNING") as cm_sub:
            res_sub = billing.verify_and_record_purchase(
                acct_id="acct_ovr_2",
                store="cafebazaar",
                sku_id="anipricealert_plus_quarterly",
                purchase_token=raw_tok_2,
                product_type="consumable",
                cfg=self.cfg_oauth,
                http_get=lambda u, h, t: (calls_sub.append(u) or (200, json.dumps({"validUntilTimestampMsec": str(valid_until_ms), "autoRenewing": True}))),
                http_post_form=self._oauth_poster([]),
                now_utc=self.now,
            )
        self.assertTrue(res_sub.verified)
        self.assertFalse(res_sub.should_consume)
        self.assertIn("/api/applications/com.faridamp.anipricealert/subscriptions/anipricealert_plus_quarterly/purchases/", calls_sub[0])
        joined_sub = "\n".join(cm_sub.output)
        self.assertIn("product_type=consumable", joined_sub)
        self.assertIn("product_type=subscription", joined_sub)
        self.assertNotIn(raw_tok_2, joined_sub)

        # Case 3: client sends invalid product_type, server cfg is consumable -> warns and still uses consumable endpoint
        calls_inv = []
        raw_tok_3 = "secret_override_tok_inv_3"
        with self.assertLogs("anipricealert.billing", level="WARNING") as cm_inv:
            res_inv = billing.verify_and_record_purchase(
                acct_id="acct_ovr_3",
                store="cafebazaar",
                sku_id="anipricealert_plus_quarterly",
                purchase_token=raw_tok_3,
                product_type="bogus\ntype",
                cfg=self.cfg_consumable,
                http_get=lambda u, h, t: (calls_inv.append(u) or (200, json.dumps({"purchaseState": 0, "consumptionState": 1}))),
                http_post_form=self._oauth_poster([]),
                now_utc=self.now,
            )
        self.assertTrue(res_inv.verified)
        self.assertIn("/api/validate/com.faridamp.anipricealert/inapp/anipricealert_plus_quarterly/purchases/", calls_inv[0])
        joined_inv = "\n".join(cm_inv.output)
        self.assertNotIn(raw_tok_3, joined_inv)
        self.assertNotIn("bogus\ntype", joined_inv)

    def test_canceled_consumable_rejected(self):
        with self.assertRaises(billing.BillingError) as ctx:
            billing.verify_and_record_purchase(
                acct_id="acct_d",
                store="cafebazaar",
                sku_id="anipricealert_plus_quarterly",
                purchase_token="canceled_tok",
                cfg=self.cfg_consumable,
                http_get=lambda u, h, t: (200, json.dumps({"purchaseState": 1, "consumptionState": 1})),
                http_post_form=self._oauth_poster([]),
                now_utc=self.now,
            )
        self.assertEqual(ctx.exception.status_code, 400)
        self.assertEqual(ctx.exception.code, "purchase_canceled")

    def test_invalid_sku_and_store_rejected(self):
        with self.assertRaises(billing.BillingError) as ctx:
            billing.verify_and_record_purchase(
                acct_id="acct_e",
                store="cafebazaar",
                sku_id="fake_unlimited",
                purchase_token="tok",
                cfg=self.cfg_oauth,
            )
        self.assertEqual(ctx.exception.status_code, 400)
        self.assertEqual(ctx.exception.code, "invalid_sku")

        with self.assertRaises(billing.BillingError) as ctx2:
            billing.verify_and_record_purchase(
                acct_id="acct_e",
                store="zarinpal",
                sku_id="anipricealert_plus_quarterly",
                purchase_token="tok",
                cfg=self.cfg_oauth,
            )
        self.assertEqual(ctx2.exception.status_code, 400)
        self.assertEqual(ctx2.exception.code, "unsupported_store")

    def test_transient_store_error_returns_503_and_preserves_entitlement(self):
        valid_until_ms = int((self.now + timedelta(days=90)).timestamp() * 1000)
        billing.verify_and_record_purchase(
            acct_id="acct_f",
            store="cafebazaar",
            sku_id="anipricealert_premium_quarterly",
            purchase_token="good_tok",
            cfg=self.cfg_oauth,
            http_get=lambda u, h, t: (200, json.dumps({"validUntilTimestampMsec": valid_until_ms})),
            http_post_form=self._oauth_poster([]),
            now_utc=self.now,
        )

        with self.assertRaises(billing.BillingError) as ctx:
            billing.verify_and_record_purchase(
                acct_id="acct_f",
                store="cafebazaar",
                sku_id="anipricealert_premium_quarterly",
                purchase_token="second_tok",
                cfg=self.cfg_oauth,
                http_get=lambda u, h, t: (502, "bad gateway"),
                http_post_form=self._oauth_poster([]),
                now_utc=self.now,
            )
        self.assertEqual(ctx.exception.status_code, 503)
        self.assertEqual(billing.get_entitlement("acct_f", now_utc=self.now)["tier"], "premium")

    def test_unconfigured_server_fails_safe_503(self):
        empty_cfg = billing.CafeBazaarConfig(
            package_name="com.faridamp.anipricealert",
            product_type="subscription",
            client_id="",
            client_secret="",
            refresh_token="",
            pishkhan_api_secret="",
        )
        with self.assertRaises(billing.BillingError) as ctx:
            billing.verify_and_record_purchase(
                acct_id="acct_g",
                store="cafebazaar",
                sku_id="anipricealert_plus_quarterly",
                purchase_token="tok_g",
                cfg=empty_cfg,
            )
        self.assertEqual(ctx.exception.status_code, 503)
        self.assertEqual(ctx.exception.code, "billing_not_configured")

    def test_rate_limit_blocks_excess_calls(self):
        for i in range(billing.VERIFY_RATE_LIMIT_PER_MIN):
            billing.check_verify_rate_limit("acct_rl", now_ts=1000.0 + i * 0.1)
        with self.assertRaises(billing.BillingError) as ctx:
            billing.check_verify_rate_limit("acct_rl", now_ts=1010.0)
        self.assertEqual(ctx.exception.status_code, 429)

    def _seed_entitlement(self, acct_id: str, tier: str, sku_id: str, expires_at: datetime, token_hash: str = "seed_hash"):
        data = {
            "schema_version": 1,
            "entitlements": {
                acct_id: {
                    "tier": tier,
                    "source": "cafebazaar",
                    "sku_id": sku_id,
                    "product_type": "consumable",
                    "token_hash": token_hash,
                    "expires_at": billing._format_utc(expires_at),
                    "auto_renewing": False,
                    "updated_at": billing._format_utc(self.now),
                }
            },
            "used_tokens": {},
        }
        with open(billing.ENTITLEMENTS_FILE, "w", encoding="utf-8") as f:
            json.dump(data, f, indent=2, sort_keys=True)

    def test_s3_1_no_plan_starts_plus_90_days_from_now(self):
        res = billing.verify_and_record_purchase(
            acct_id="acct_s3_1",
            store="cafebazaar",
            sku_id="anipricealert_plus_quarterly",
            purchase_token="tok_s3_1",
            cfg=self.cfg_consumable,
            http_get=lambda u, h, t: (200, json.dumps({"purchaseState": 0, "consumptionState": 1})),
            http_post_form=self._oauth_poster([]),
            now_utc=self.now,
        )
        expected_exp = billing._format_utc(self.now + timedelta(days=90))
        self.assertTrue(res.verified)
        self.assertEqual(res.tier, "plus")
        self.assertEqual(res.expires_at, expected_exp)
        self.assertIsNone(res.previous_tier)
        self.assertEqual(res.replaced_days, 0)
        payload = res.to_dict()
        self.assertIn("previous_tier", payload)
        self.assertIsNone(payload["previous_tier"])
        self.assertEqual(payload["replaced_days"], 0)

    def test_s3_2_active_plus_renewal_extends_from_existing_expiry(self):
        existing_exp = self.now + timedelta(days=10)
        self._seed_entitlement("acct_s3_2", "plus", "anipricealert_plus_quarterly", existing_exp)

        res = billing.verify_and_record_purchase(
            acct_id="acct_s3_2",
            store="cafebazaar",
            sku_id="anipricealert_plus_quarterly",
            purchase_token="tok_s3_2",
            cfg=self.cfg_consumable,
            http_get=lambda u, h, t: (200, json.dumps({"purchaseState": 0, "consumptionState": 1})),
            http_post_form=self._oauth_poster([]),
            now_utc=self.now,
        )
        expected_exp = billing._format_utc(existing_exp + timedelta(days=90))
        self.assertTrue(res.verified)
        self.assertEqual(res.tier, "plus")
        self.assertEqual(res.expires_at, expected_exp)
        self.assertEqual(res.previous_tier, "plus")
        self.assertEqual(res.replaced_days, 0)
        payload = res.to_dict()
        self.assertEqual(payload["previous_tier"], "plus")
        self.assertEqual(payload["replaced_days"], 0)

    def test_s3_3_active_plus_upgrade_to_premium_replaces_10_days(self):
        existing_exp = self.now + timedelta(days=10)
        self._seed_entitlement("acct_s3_3", "plus", "anipricealert_plus_quarterly", existing_exp)

        res = billing.verify_and_record_purchase(
            acct_id="acct_s3_3",
            store="cafebazaar",
            sku_id="anipricealert_premium_quarterly",
            purchase_token="tok_s3_3",
            cfg=self.cfg_consumable,
            http_get=lambda u, h, t: (200, json.dumps({"purchaseState": 0, "consumptionState": 1})),
            http_post_form=self._oauth_poster([]),
            now_utc=self.now,
        )
        expected_exp = billing._format_utc(self.now + timedelta(days=90))
        self.assertTrue(res.verified)
        self.assertEqual(res.tier, "premium")
        self.assertEqual(res.expires_at, expected_exp)
        self.assertEqual(res.previous_tier, "plus")
        self.assertEqual(res.replaced_days, 10)
        payload = res.to_dict()
        self.assertEqual(payload["previous_tier"], "plus")
        self.assertEqual(payload["replaced_days"], 10)

    def test_s3_4_active_premium_downgrade_rejected_409_no_http_no_write(self):
        existing_exp = self.now + timedelta(days=45)
        self._seed_entitlement("acct_s3_4", "premium", "anipricealert_premium_quarterly", existing_exp)
        with open(billing.ENTITLEMENTS_FILE, "r", encoding="utf-8") as f:
            before_raw = f.read()

        http_calls = []

        def _fail_get(url, headers, timeout):
            http_calls.append(("GET", url))
            raise AssertionError("HTTP GET must not be called on downgrade")

        def _fail_post(url, form, headers, timeout):
            http_calls.append(("POST", url))
            raise AssertionError("HTTP POST must not be called on downgrade")

        with self.assertRaises(billing.BillingError) as ctx:
            billing.verify_and_record_purchase(
                acct_id="acct_s3_4",
                store="cafebazaar",
                sku_id="anipricealert_plus_quarterly",
                purchase_token="tok_s3_4_downgrade",
                cfg=self.cfg_consumable,
                http_get=_fail_get,
                http_post_form=_fail_post,
                now_utc=self.now,
            )
        self.assertEqual(ctx.exception.status_code, 409)
        self.assertEqual(ctx.exception.code, "lower_tier_active")
        self.assertEqual(http_calls, [])

        with open(billing.ENTITLEMENTS_FILE, "r", encoding="utf-8") as f:
            after_raw = f.read()
        self.assertEqual(after_raw, before_raw)

        ent = billing.get_entitlement("acct_s3_4", now_utc=self.now)
        self.assertEqual(ent["tier"], "premium")
        self.assertEqual(ent["expires_at"], billing._format_utc(existing_exp))

        after_json = json.loads(after_raw)
        self.assertEqual(after_json["used_tokens"], {})

    def test_s3_4b_downgrade_race_under_lock_rejected_409(self):
        # User starts with no plan; during outbound HTTP verification, another request upgrades them to premium.
        def _concurrent_upgrade_get(url, headers, timeout):
            self._seed_entitlement(
                "acct_s3_race",
                "premium",
                "anipricealert_premium_yearly",
                self.now + timedelta(days=365),
                token_hash="concurrent_tok_hash",
            )
            return 200, json.dumps({"purchaseState": 0, "consumptionState": 1})

        with self.assertRaises(billing.BillingError) as ctx:
            billing.verify_and_record_purchase(
                acct_id="acct_s3_race",
                store="cafebazaar",
                sku_id="anipricealert_plus_quarterly",
                purchase_token="tok_s3_race_plus",
                cfg=self.cfg_consumable,
                http_get=_concurrent_upgrade_get,
                http_post_form=self._oauth_poster([]),
                now_utc=self.now,
            )
        self.assertEqual(ctx.exception.status_code, 409)
        self.assertEqual(ctx.exception.code, "lower_tier_active")
        self.assertEqual(billing.get_entitlement("acct_s3_race", now_utc=self.now)["tier"], "premium")
        with open(billing.ENTITLEMENTS_FILE, "r", encoding="utf-8") as f:
            disk = json.load(f)
        self.assertNotIn(billing.hash_purchase_token("tok_s3_race_plus"), disk["used_tokens"])

    def test_s3_5_expired_plus_renewal_starts_from_now(self):
        expired_at = self.now - timedelta(days=5)
        self._seed_entitlement("acct_s3_5", "plus", "anipricealert_plus_quarterly", expired_at)

        res = billing.verify_and_record_purchase(
            acct_id="acct_s3_5",
            store="cafebazaar",
            sku_id="anipricealert_plus_quarterly",
            purchase_token="tok_s3_5",
            cfg=self.cfg_consumable,
            http_get=lambda u, h, t: (200, json.dumps({"purchaseState": 0, "consumptionState": 1})),
            http_post_form=self._oauth_poster([]),
            now_utc=self.now,
        )
        expected_exp = billing._format_utc(self.now + timedelta(days=90))
        self.assertTrue(res.verified)
        self.assertEqual(res.tier, "plus")
        self.assertEqual(res.expires_at, expected_exp)
        self.assertIsNone(res.previous_tier)
        self.assertEqual(res.replaced_days, 0)

    def test_s3_6_replay_after_upgrade_same_and_other_account(self):
        existing_exp = self.now + timedelta(days=10)
        self._seed_entitlement("acct_s3_6", "plus", "anipricealert_plus_quarterly", existing_exp)

        http_calls = []

        def _get(url, headers, timeout):
            http_calls.append(url)
            return 200, json.dumps({"purchaseState": 0, "consumptionState": 1})

        upgrade = billing.verify_and_record_purchase(
            acct_id="acct_s3_6",
            store="cafebazaar",
            sku_id="anipricealert_premium_quarterly",
            purchase_token="tok_s3_6_upgrade",
            cfg=self.cfg_consumable,
            http_get=_get,
            http_post_form=self._oauth_poster([]),
            now_utc=self.now,
        )
        self.assertEqual(upgrade.tier, "premium")
        self.assertEqual(upgrade.previous_tier, "plus")
        self.assertEqual(upgrade.replaced_days, 10)
        self.assertEqual(len(http_calls), 1)

        # Replay same token on same account -> already_processed, no expiry change, no HTTP call.
        replay = billing.verify_and_record_purchase(
            acct_id="acct_s3_6",
            store="cafebazaar",
            sku_id="anipricealert_premium_quarterly",
            purchase_token="tok_s3_6_upgrade",
            cfg=self.cfg_consumable,
            http_get=_get,
            http_post_form=self._oauth_poster([]),
            now_utc=self.now + timedelta(days=3),
        )
        self.assertTrue(replay.verified)
        self.assertEqual(replay.status, "already_processed")
        self.assertTrue(replay.already_processed)
        self.assertEqual(replay.expires_at, upgrade.expires_at)
        self.assertEqual(replay.previous_tier, "plus")
        self.assertEqual(replay.replaced_days, 10)
        self.assertEqual(len(http_calls), 1)

        # Replay same token on another account -> 409 token_already_used, no HTTP call.
        with self.assertRaises(billing.BillingError) as ctx:
            billing.verify_and_record_purchase(
                acct_id="acct_s3_6_other",
                store="cafebazaar",
                sku_id="anipricealert_premium_quarterly",
                purchase_token="tok_s3_6_upgrade",
                cfg=self.cfg_consumable,
                http_get=_get,
                http_post_form=self._oauth_poster([]),
                now_utc=self.now + timedelta(days=3),
            )
        self.assertEqual(ctx.exception.status_code, 409)
        self.assertEqual(ctx.exception.code, "token_already_used")
        self.assertEqual(len(http_calls), 1)

    def _make_store_dict(self, acct_id: str, tier: str, expires_at: datetime) -> dict:
        return {
            "schema_version": 1,
            "entitlements": {
                acct_id: {
                    "tier": tier,
                    "source": "cafebazaar",
                    "sku_id": f"anipricealert_{tier}_quarterly",
                    "product_type": "consumable",
                    "token_hash": f"hash_{acct_id}_{tier}",
                    "expires_at": billing._format_utc(expires_at),
                    "auto_renewing": False,
                    "updated_at": billing._format_utc(self.now),
                }
            },
            "used_tokens": {
                f"hash_{acct_id}_{tier}": {
                    "acct_id": acct_id,
                    "tier": tier,
                    "expires_at": billing._format_utc(expires_at),
                }
            },
        }

    def test_s4a_1_corrupt_main_recovers_from_prev_and_keeps_bad_epoch(self):
        good_data = self._make_store_dict("acct_s4a_prev", "premium", self.now + timedelta(days=30))
        prev_path = f"{billing.ENTITLEMENTS_FILE}.prev"
        with open(prev_path, "w", encoding="utf-8") as f:
            json.dump(good_data, f)
        with open(billing.ENTITLEMENTS_FILE, "w", encoding="utf-8") as f:
            f.write("{not valid json!!!")

        with self.assertLogs("anipricealert.billing", level="ERROR") as cm:
            ent = billing.get_entitlement("acct_s4a_prev", now_utc=self.now)

        self.assertEqual(ent["tier"], "premium")
        joined_logs = "\n".join(cm.output)
        self.assertIn("entitlements recovered from entitlements.json.prev", joined_logs)

        bad_files = [
            name for name in os.listdir(self._tmp_dir.name)
            if name.startswith("entitlements.json.bad.")
        ]
        self.assertEqual(len(bad_files), 1)
        epoch_part = bad_files[0].split("entitlements.json.bad.", 1)[1]
        self.assertTrue(epoch_part.isdigit())
        with open(os.path.join(self._tmp_dir.name, bad_files[0]), "r", encoding="utf-8") as f:
            self.assertEqual(f.read(), "{not valid json!!!")

        # Main file must now be atomically restored as valid JSON.
        with open(billing.ENTITLEMENTS_FILE, "r", encoding="utf-8") as f:
            restored = json.load(f)
        self.assertIn("acct_s4a_prev", restored["entitlements"])

    def test_s4a_2_main_and_prev_corrupt_recovers_from_newest_daily_backup(self):
        backups_dir = os.path.join(self._tmp_dir.name, "backups")
        os.makedirs(backups_dir, exist_ok=True)
        older_data = self._make_store_dict("acct_s4a_bkp", "plus", self.now + timedelta(days=5))
        newer_data = self._make_store_dict("acct_s4a_bkp", "premium", self.now + timedelta(days=60))
        with open(os.path.join(backups_dir, "entitlements-20261225.json"), "w", encoding="utf-8") as f:
            json.dump(older_data, f)
        with open(os.path.join(backups_dir, "entitlements-20261226.json"), "w", encoding="utf-8") as f:
            json.dump(newer_data, f)
        # Newest backup is corrupt -> must fall through to 20261226.
        with open(os.path.join(backups_dir, "entitlements-20261227.json"), "w", encoding="utf-8") as f:
            f.write('{"only_wrong_key": true}')

        with open(f"{billing.ENTITLEMENTS_FILE}.prev", "w", encoding="utf-8") as f:
            f.write("[1, 2, 3]")
        with open(billing.ENTITLEMENTS_FILE, "w", encoding="utf-8") as f:
            f.write("corrupt main")

        with self.assertLogs("anipricealert.billing", level="ERROR") as cm:
            ent = billing.get_entitlement("acct_s4a_bkp", now_utc=self.now)

        self.assertEqual(ent["tier"], "premium")
        self.assertIn("entitlements recovered from entitlements-20261226.json", "\n".join(cm.output))
        with open(billing.ENTITLEMENTS_FILE, "r", encoding="utf-8") as f:
            restored = json.load(f)
        self.assertEqual(restored["entitlements"]["acct_s4a_bkp"]["tier"], "premium")

    def test_s4a_3_all_corrupt_returns_empty_and_logs_error(self):
        backups_dir = os.path.join(self._tmp_dir.name, "backups")
        os.makedirs(backups_dir, exist_ok=True)
        with open(billing.ENTITLEMENTS_FILE, "w", encoding="utf-8") as f:
            f.write("not-json")
        with open(f"{billing.ENTITLEMENTS_FILE}.prev", "w", encoding="utf-8") as f:
            f.write('{"entitlements": {}}')  # missing used_tokens
        with open(os.path.join(backups_dir, "entitlements-20261227.json"), "w", encoding="utf-8") as f:
            f.write("null")

        with self.assertLogs("anipricealert.billing", level="ERROR") as cm:
            ent = billing.get_entitlement("acct_s4a_none", now_utc=self.now)

        self.assertEqual(ent["tier"], "free")
        joined_logs = "\n".join(cm.output)
        self.assertIn("CRITICAL", joined_logs)
        self.assertNotIn("recovered from", joined_logs)
        bad_files = [
            name for name in os.listdir(self._tmp_dir.name)
            if name.startswith("entitlements.json.bad.")
        ]
        self.assertEqual(len(bad_files), 1)

    def test_s4a_4_successful_save_creates_and_updates_prev_atomically(self):
        prev_path = f"{billing.ENTITLEMENTS_FILE}.prev"
        save_1 = self._make_store_dict("acct_s4a_save", "plus", self.now + timedelta(days=10))
        save_2 = self._make_store_dict("acct_s4a_save", "premium", self.now + timedelta(days=90))

        # First save creates main file (no previous valid main file yet).
        billing._save_store_atomic_unlocked(billing.ENTITLEMENTS_FILE, save_1)
        self.assertTrue(os.path.isfile(billing.ENTITLEMENTS_FILE))
        self.assertFalse(os.path.exists(prev_path))

        # Second save copies previous valid main file atomically to .prev before replacing main.
        billing._save_store_atomic_unlocked(billing.ENTITLEMENTS_FILE, save_2)
        self.assertTrue(os.path.isfile(prev_path))
        self.assertFalse(os.path.exists(f"{prev_path}.tmp"))
        self.assertFalse(os.path.exists(f"{billing.ENTITLEMENTS_FILE}.tmp"))

        with open(prev_path, "r", encoding="utf-8") as f:
            prev_disk = json.load(f)
        with open(billing.ENTITLEMENTS_FILE, "r", encoding="utf-8") as f:
            main_disk = json.load(f)
        self.assertEqual(prev_disk["entitlements"]["acct_s4a_save"]["tier"], "plus")
        self.assertEqual(main_disk["entitlements"]["acct_s4a_save"]["tier"], "premium")

        # Corrupting main must NOT overwrite the valid .prev on save.
        with open(billing.ENTITLEMENTS_FILE, "w", encoding="utf-8") as f:
            f.write("{corrupt")
        save_3 = self._make_store_dict("acct_s4a_save", "plus", self.now + timedelta(days=15))
        billing._save_store_atomic_unlocked(billing.ENTITLEMENTS_FILE, save_3)
        with open(prev_path, "r", encoding="utf-8") as f:
            prev_after = json.load(f)
        self.assertEqual(prev_after["entitlements"]["acct_s4a_save"]["tier"], "plus")

    def test_s4a_5_quarantine_never_overwrites_existing_bad_file(self):
        # Corrupt twice rapidly (same epoch second) -> both .bad files must survive.
        with open(billing.ENTITLEMENTS_FILE, "w", encoding="utf-8") as f:
            f.write("bad-first")
        with self.assertLogs("anipricealert.billing", level="ERROR"):
            billing.get_entitlement("acct_x", now_utc=self.now)

        with open(billing.ENTITLEMENTS_FILE, "w", encoding="utf-8") as f:
            f.write("bad-second")
        with self.assertLogs("anipricealert.billing", level="ERROR"):
            billing.get_entitlement("acct_x", now_utc=self.now)

        bad_files = sorted(
            name for name in os.listdir(self._tmp_dir.name)
            if name.startswith("entitlements.json.bad.")
        )
        self.assertEqual(len(bad_files), 2)
        contents = set()
        for name in bad_files:
            with open(os.path.join(self._tmp_dir.name, name), "r", encoding="utf-8") as f:
                contents.add(f.read())
        self.assertEqual(contents, {"bad-first", "bad-second"})


try:
    from fastapi import FastAPI
    from fastapi.testclient import TestClient
    import app.config as _cfg
    import app.routes.billing as billing_routes
    from app.security import require_session
    _HAS_FASTAPI = True
except ImportError:
    _HAS_FASTAPI = False


@unittest.skipUnless(_HAS_FASTAPI, "fastapi not installed in this environment")
class TestBillingRouterHTTP(unittest.TestCase):
    def setUp(self):
        self._orig_file = billing.ENTITLEMENTS_FILE
        self._tmp_dir = tempfile.TemporaryDirectory()
        billing.ENTITLEMENTS_FILE = os.path.join(self._tmp_dir.name, "entitlements.json")
        billing.reset_billing_caches_for_testing()
        self.orig_api_key = _cfg.API_KEY
        _cfg.API_KEY = "test_api_key"
        self.app = FastAPI()
        self.app.include_router(billing_routes.router)
        self.client = TestClient(self.app)

    def tearDown(self):
        _cfg.API_KEY = self.orig_api_key
        billing.ENTITLEMENTS_FILE = self._orig_file
        billing.reset_billing_caches_for_testing()
        self._tmp_dir.cleanup()

    def test_unauthenticated_request_rejected_401(self):
        res = self.client.get("/api/billing/entitlement", headers={"X-API-Key": "test_api_key"})
        self.assertEqual(res.status_code, 401)

    def test_authenticated_entitlement_defaults_free(self):
        self.app.dependency_overrides[require_session] = lambda: "acct_http_1"
        res = self.client.get("/api/billing/entitlement", headers={"X-API-Key": "test_api_key"})
        self.assertEqual(res.status_code, 200)
        self.assertEqual(res.json()["tier"], "free")
