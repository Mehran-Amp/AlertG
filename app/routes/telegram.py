from datetime import datetime
from fastapi import APIRouter, HTTPException

from app.config import TELEGRAM_BOT_TOKEN, TELEGRAM_BOT_METADATA, CHAT_ID_RE
from app.security import API_DEP, _scrub
from app.models import TelegramTestRequest, Alert
from app.state import METRICS
from app.notifier.telegram import format_telegram_history_card, send_telegram_alert, TELEGRAM_BOT_KEYBOARD
import app.state as state

router = APIRouter()

@router.get("/api/telegram/bot-info", dependencies=API_DEP)
@router.get("/telegram/bot-info", dependencies=API_DEP)
def get_telegram_bot_info():
    uname = TELEGRAM_BOT_METADATA.get("username", "aisocialfeedbot")
    return {
        "bot_token_configured": bool(TELEGRAM_BOT_TOKEN),
        "username": uname,
        "first_name": TELEGRAM_BOT_METADATA.get("first_name", "AiSFeed"),
        "is_connected": TELEGRAM_BOT_METADATA.get("is_connected", False),
        "bot_url": f"https://t.me/{uname}",
        "bot_handle": f"@{uname}"
    }

@router.post("/api/telegram/test-message", dependencies=API_DEP)
@router.post("/telegram/test-message", dependencies=API_DEP)
async def send_telegram_test_message(req: TelegramTestRequest):
    if not state.http_client:
        raise HTTPException(status_code=503, detail="Server client not initialized.")
    if not TELEGRAM_BOT_TOKEN:
        raise HTTPException(status_code=400, detail="Telegram Bot Token is not configured.")

    chat_id = (req.chat_id or "").strip()
    if not chat_id or not CHAT_ID_RE.match(chat_id):
        raise HTTPException(status_code=400, detail="Valid chat_id is required.")

    sample_alert = Alert(
        id="test_sample_alert",
        user_id="test_user",
        symbol="BTCUSDT",
        exchange="binance",
        condition_type="priceThreshold",
        direction="above",
        condition="ABOVE",
        target_price=68000.0,
        base_price=67200.0,
        trigger_mode="oneShot",
        sound_enabled=True,
        vibration_enabled=True,
        tts_enabled=True,
        note="Breakout above resistance confirmed! Looking for 70k."
    )

    from app.i18n import resolve_user_lang
    import app.storage as storage
    prof = None
    if req.user_id and req.user_id.strip():
        prof = storage.USER_PROFILES_DB.get(req.user_id.strip().lower())
    if req.language and req.language.strip():
        test_lang = resolve_user_lang(user_profile={"language": req.language.strip()}, default="fa")
    else:
        test_lang = resolve_user_lang(user_profile=prof, default="fa")

    test_msg = format_telegram_history_card(
        alert=sample_alert,
        current_price=68450.0,
        triggered_target=68000.0,
        previous_price=67200.0,
        custom_note="Breakout above resistance confirmed! Looking for 70k.",
        lang=test_lang,
    )

    try:
        ok = await send_telegram_alert(
            state.http_client,
            chat_id,
            test_msg,
            reply_markup=TELEGRAM_BOT_KEYBOARD,
        )
        if ok:
            return {"status": "ok", "message": "Test alert card sent successfully to your Telegram!", "chat_id": chat_id}
        # send_telegram_alert returns False for: 401 (bad token), persistent 4xx
        # (e.g. chat not started), persistent 5xx after retries, or network failure.
        raise HTTPException(
            status_code=502,
            detail="ارسال پیام تست به تلگرام ناموفق بود (توکن، شناسه چت، یا اتصال را بررسی کنید).",
        )
    except HTTPException:
        raise
    except Exception as e:
        print(f"⚠️ [Telegram Test Error] {_scrub(e)}")
        raise HTTPException(status_code=502, detail=f"ارتباط با تلگرام برقرار نشد: {_scrub(e)}")
