import json
import os
import tempfile
import unittest

import app.plans_config as plans_cfg


class TestPlansConfigCore(unittest.TestCase):
    def setUp(self):
        self._orig_file = plans_cfg.PLANS_CONFIG_FILE
        self._tmp_dir = tempfile.TemporaryDirectory()
        plans_cfg.PLANS_CONFIG_FILE = os.path.join(self._tmp_dir.name, "plans_config.json")
        plans_cfg.reset_plans_config_cache_for_testing()

    def tearDown(self):
        plans_cfg.PLANS_CONFIG_FILE = self._orig_file
        plans_cfg.reset_plans_config_cache_for_testing()
        self._tmp_dir.cleanup()

    def test_defaults_returned_when_file_missing(self):
        cfg = plans_cfg.get_plans_config()
        self.assertEqual(cfg["version"], 1)
        self.assertEqual(cfg["plans"]["free"]["max_active_alerts"], 5)
        self.assertEqual(cfg["plans"]["plus"]["max_active_alerts"], 25)
        self.assertEqual(cfg["plans"]["premium"]["max_active_alerts"], 50)
        self.assertIsNone(cfg["plans"]["premium"]["max_event_reminders"])
        self.assertTrue(cfg["plans"]["free"]["allow_telegram_alerts"])
        self.assertEqual(cfg["plans"]["free"]["max_telegram_alerts"], 2)
        self.assertIsNone(cfg["plans"]["plus"]["max_telegram_alerts"])
        self.assertIsNone(cfg["plans"]["premium"]["max_telegram_alerts"])

    def test_partial_update_persists_atomically_and_bumps_version(self):
        updated = plans_cfg.update_plans_config(
            {"plus": {"max_active_alerts": 30, "allow_tts_voice": True}}
        )
        self.assertEqual(updated["version"], 2)
        self.assertIsNotNone(updated["updated_at"])
        self.assertEqual(updated["plans"]["plus"]["max_active_alerts"], 30)
        self.assertTrue(updated["plans"]["plus"]["allow_tts_voice"])
        # Unchanged fields preserved.
        self.assertEqual(updated["plans"]["plus"]["min_crypto_interval_seconds"], 30)
        self.assertEqual(updated["plans"]["free"]["max_active_alerts"], 5)

        reloaded = plans_cfg.get_plans_config()
        self.assertEqual(reloaded["plans"]["plus"]["max_active_alerts"], 30)

    def test_manual_file_edit_auto_reloads(self):
        first = plans_cfg.update_plans_config({"plus": {"max_active_alerts": 30}})
        self.assertEqual(first["plans"]["plus"]["max_active_alerts"], 30)

        # Simulate operator editing plans_config.json directly on disk.
        with open(plans_cfg.PLANS_CONFIG_FILE, "r", encoding="utf-8") as f:
            raw = json.load(f)
        raw["plans"]["plus"]["max_active_alerts"] = 40
        raw["plans"]["free"]["max_active_alerts"] = 7
        raw["version"] = 3
        with open(plans_cfg.PLANS_CONFIG_FILE, "w", encoding="utf-8") as f:
            json.dump(raw, f, indent=2)
        # Ensure mtime advances even on coarse filesystem timestamps.
        st = os.stat(plans_cfg.PLANS_CONFIG_FILE)
        os.utime(plans_cfg.PLANS_CONFIG_FILE, ns=(st.st_atime_ns + 1_000_000, st.st_mtime_ns + 1_000_000))

        reloaded = plans_cfg.get_plans_config()
        self.assertEqual(reloaded["plans"]["plus"]["max_active_alerts"], 40)
        self.assertEqual(reloaded["plans"]["free"]["max_active_alerts"], 7)

    def test_invalid_manual_edit_keeps_previous_valid_config(self):
        plans_cfg.update_plans_config({"plus": {"max_active_alerts": 35}})
        with open(plans_cfg.PLANS_CONFIG_FILE, "w", encoding="utf-8") as f:
            f.write("{not valid json")
        st = os.stat(plans_cfg.PLANS_CONFIG_FILE)
        os.utime(plans_cfg.PLANS_CONFIG_FILE, ns=(st.st_atime_ns + 1_000_000, st.st_mtime_ns + 1_000_000))

        after = plans_cfg.get_plans_config()
        self.assertEqual(after["plans"]["plus"]["max_active_alerts"], 35)

    def test_validation_rejects_bad_values(self):
        with self.assertRaises(plans_cfg.PlanConfigError):
            plans_cfg.update_plans_config({"plus": {"max_active_alerts": 0}})
        with self.assertRaises(plans_cfg.PlanConfigError):
            plans_cfg.update_plans_config({"plus": {"max_active_alerts": True}})
        with self.assertRaises(plans_cfg.PlanConfigError):
            plans_cfg.update_plans_config({"plus": {"min_crypto_interval_seconds": 0}})
        with self.assertRaises(plans_cfg.PlanConfigError):
            plans_cfg.update_plans_config({"plus": {"unknown_toggle": True}})
        with self.assertRaises(plans_cfg.PlanConfigError):
            plans_cfg.update_plans_config({"vip_ultra": {"max_active_alerts": 10}})
        with self.assertRaises(plans_cfg.PlanConfigError):
            plans_cfg.update_plans_config({"free": {"max_telegram_alerts": -1}})
        with self.assertRaises(plans_cfg.PlanConfigError):
            plans_cfg.update_plans_config({"free": {"max_telegram_alerts": True}})
        with self.assertRaises(plans_cfg.PlanConfigError):
            plans_cfg.update_plans_config({"free": {"max_telegram_alerts": 501}})


try:
    from fastapi import FastAPI
    from fastapi.testclient import TestClient
    import app.config as _cfg
    import app.routes.billing as billing_routes
    import server as _server_mod
    _HAS_FASTAPI = True
except ImportError:
    _HAS_FASTAPI = False


@unittest.skipUnless(_HAS_FASTAPI, "fastapi not installed in this environment")
class TestPlansConfigRouterHTTP(unittest.TestCase):
    def setUp(self):
        self._orig_file = plans_cfg.PLANS_CONFIG_FILE
        self._tmp_dir = tempfile.TemporaryDirectory()
        plans_cfg.PLANS_CONFIG_FILE = os.path.join(self._tmp_dir.name, "plans_config.json")
        plans_cfg.reset_plans_config_cache_for_testing()
        self._orig_api = _cfg.API_KEY
        self._orig_admin = getattr(_server_mod, "ADMIN_KEY", _cfg.ADMIN_KEY)
        _cfg.API_KEY = "test_api_key"
        _cfg.ADMIN_KEY = "test_admin_key"
        _server_mod.ADMIN_KEY = "test_admin_key"
        self.app = FastAPI()
        self.app.include_router(billing_routes.router)
        self.client = TestClient(self.app)

    def tearDown(self):
        _cfg.API_KEY = self._orig_api
        _cfg.ADMIN_KEY = self._orig_admin
        _server_mod.ADMIN_KEY = self._orig_admin
        plans_cfg.PLANS_CONFIG_FILE = self._orig_file
        plans_cfg.reset_plans_config_cache_for_testing()
        self._tmp_dir.cleanup()

    def test_get_and_put_plans_with_admin_auth(self):
        get_res = self.client.get("/api/billing/plans", headers={"X-API-Key": "test_api_key"})
        self.assertEqual(get_res.status_code, 200)
        self.assertEqual(get_res.json()["plans"]["plus"]["max_active_alerts"], 25)

        unauth_put = self.client.put(
            "/api/billing/plans",
            json={"plans": {"plus": {"max_active_alerts": 30}}},
        )
        self.assertEqual(unauth_put.status_code, 401)

        ok_put = self.client.put(
            "/api/billing/plans",
            headers={"X-Admin-Key": "test_admin_key"},
            json={"plans": {"plus": {"max_active_alerts": 30}}},
        )
        self.assertEqual(ok_put.status_code, 200)
        self.assertEqual(ok_put.json()["plans"]["plus"]["max_active_alerts"], 30)

        get_after = self.client.get("/api/billing/plans", headers={"X-API-Key": "test_api_key"})
        self.assertEqual(get_after.json()["plans"]["plus"]["max_active_alerts"], 30)

        bad_put = self.client.put(
            "/api/billing/plans",
            headers={"X-Admin-Key": "test_admin_key"},
            json={"plans": {"plus": {"max_active_alerts": -5}}},
        )
        self.assertEqual(bad_put.status_code, 400)
