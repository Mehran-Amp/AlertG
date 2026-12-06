"""Phase AC3b tests: Telegram bot handler for `/start login_<nonce>` and existing commands."""

from __future__ import annotations

import importlib
import sys
import tempfile
import unittest
from unittest.mock import AsyncMock, MagicMock

import app.auth_telegram_state as tg_state
import app.config as config

try:
    import app.notifier.telegram as tg_bot
except ImportError:
    for mod in [
        "fastapi",
        "fastapi.responses",
        "pydantic",
        "httpx",
        "apscheduler",
        "apscheduler.schedulers",
        "apscheduler.schedulers.asyncio",
        "firebase_admin",
        "firebase_admin.credentials",
        "firebase_admin.messaging",
        "firebase_admin.exceptions",
    ]:
        if mod not in sys.modules:
            try:
                importlib.import_module(mod)
            except ImportError:
                m = MagicMock()
                if mod == "fastapi":
                    class HTTPException(Exception):
                        def __init__(self, status_code=400, detail=""):
                            super().__init__(detail)
                            self.status_code = status_code
                            self.detail = detail
                    m.HTTPException = HTTPException
                sys.modules[mod] = m
    import app.notifier.telegram as tg_bot


class TestTelegramLoginBotHandlerAC3b(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self._orig_data_dir = config.DATA_DIR
        self._orig_bot_token = tg_bot.TELEGRAM_BOT_TOKEN
        self._orig_now = tg_state._now_fn
        config.DATA_DIR = self._tmp.name
        tg_bot.TELEGRAM_BOT_TOKEN = "123456:TEST_BOT_TOKEN"
        tg_state._now_fn = lambda: 1_750_000_000.0
        tg_state.reset_cache_for_testing()

    def tearDown(self):
        tg_state._now_fn = self._orig_now
        tg_state.reset_cache_for_testing()
        tg_bot.TELEGRAM_BOT_TOKEN = self._orig_bot_token
        config.DATA_DIR = self._orig_data_dir
        self._tmp.cleanup()

    async def test_private_start_login_nonce_confirms_and_replies_cleanly(self):
        nonce, secret = await tg_state.create_nonce()
        mock_http = AsyncMock()

        update = {
            "update_id": 1001,
            "message": {
                "message_id": 1,
                "chat": {"id": 555666777, "type": "private", "first_name": "Ali"},
                "from": {"id": 555666777, "username": "ali_trader", "is_bot": False},
                "text": f"/start login_{nonce}",
            },
        }
        handled = await tg_bot.handle_telegram_bot_update(update, client=mock_http)
        self.assertTrue(handled)

        status, uid, uname = await tg_state.consume_nonce_for_poll(nonce, secret)
        self.assertEqual(status, "confirmed")
        self.assertEqual(uid, "555666777")
        self.assertEqual(uname, "ali_trader")

        mock_http.post.assert_awaited_once()
        payload = mock_http.post.call_args.kwargs["json"]
        self.assertEqual(payload["chat_id"], 555666777)
        self.assertIn("ورود تأیید شد", payload["text"])
        self.assertNotIn("reply_markup", payload)
        self.assertNotIn("555666777", payload["text"])

    async def test_group_and_channel_start_login_nonce_are_rejected(self):
        nonce, secret = await tg_state.create_nonce()
        mock_http = AsyncMock()

        for chat_type in ("group", "supergroup", "channel"):
            update = {
                "update_id": 1002,
                "message": {
                    "message_id": 2,
                    "chat": {"id": -100123456, "type": chat_type},
                    "from": {"id": 555666777, "username": "ali_trader"},
                    "text": f"/start login_{nonce}",
                },
            }
            handled = await tg_bot.handle_telegram_bot_update(update, client=mock_http)
            self.assertFalse(handled)

        mock_http.post.assert_not_called()
        status, uid, _ = await tg_state.consume_nonce_for_poll(nonce, secret)
        self.assertEqual(status, "pending")
        self.assertIsNone(uid)

    async def test_invalid_or_expired_nonce_sends_expired_message(self):
        mock_http = AsyncMock()
        update = {
            "update_id": 1003,
            "message": {
                "message_id": 3,
                "chat": {"id": 555666777, "type": "private", "first_name": "Ali"},
                "from": {"id": 555666777, "username": "ali_trader"},
                "text": "/start login_expiredOrUnknown123",
            },
        }
        handled = await tg_bot.handle_telegram_bot_update(update, client=mock_http)
        self.assertTrue(handled)
        mock_http.post.assert_awaited_once()
        payload = mock_http.post.call_args.kwargs["json"]
        self.assertIn("منقضی", payload["text"])
        self.assertNotIn("reply_markup", payload)

    async def test_plain_start_and_id_commands_keep_existing_behavior(self):
        mock_http = AsyncMock()

        await tg_bot.handle_telegram_bot_update(
            {
                "update_id": 1004,
                "message": {
                    "chat": {"id": 112233, "type": "private", "first_name": "Sara"},
                    "from": {"id": 112233},
                    "text": "/start",
                },
            },
            client=mock_http,
        )
        start_payload = mock_http.post.call_args.kwargs["json"]
        self.assertIn("Your Telegram Chat ID", start_payload["text"])
        self.assertEqual(start_payload["reply_markup"], tg_bot.TELEGRAM_BOT_KEYBOARD)

        await tg_bot.handle_telegram_bot_update(
            {
                "update_id": 1005,
                "message": {
                    "chat": {"id": 112233, "type": "private", "first_name": "Sara"},
                    "from": {"id": 112233},
                    "text": "/id",
                },
            },
            client=mock_http,
        )
        id_payload = mock_http.post.call_args.kwargs["json"]
        self.assertIn("<code>112233</code>", id_payload["text"])
        self.assertEqual(id_payload["reply_markup"], tg_bot.TELEGRAM_BOT_KEYBOARD)


if __name__ == "__main__":
    unittest.main()
