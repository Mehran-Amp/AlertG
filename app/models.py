from typing import Optional, Dict, Any

try:
    from pydantic import BaseModel
except ImportError:
    class BaseModel:
        pass

if getattr(BaseModel, "__init__", None) is object.__init__:
    def _bm_init(self, **kwargs):
        for cls in reversed(self.__class__.__mro__):
            for k in getattr(cls, '__annotations__', {}):
                if hasattr(cls, k):
                    setattr(self, k, getattr(cls, k))
                else:
                    setattr(self, k, None)
        for k, v in kwargs.items():
            setattr(self, k, v)
    BaseModel.__init__ = _bm_init
    BaseModel.dict = lambda self, *a, **kw: self.__dict__.copy()
    BaseModel.model_dump = lambda self, *a, **kw: self.__dict__.copy()


class AlertCreate(BaseModel):
    id: Optional[str] = None
    ack_supported: bool = False
    user_id: str
    exchange: str            # e.g. 'nobitex', 'wallex', 'tabdeal', 'binance', 'stocks'
    symbol: str              # e.g. 'BTCUSDT', 'USDTIRT', 'GOLD', 'DX-Y.NYB'
    target_price: float = 0.0
    condition: str = "ABOVE"  # 'ABOVE' or 'BELOW' or 'BOTHSIDES'
    condition_type: Optional[str] = "priceThreshold" # 'priceThreshold' | 'percentChange' | 'absolutePriceChange' | 'volumeChange'
    direction: Optional[str] = "above" # 'above' | 'below' | 'bothSides'
    both_way_behavior: Optional[str] = "oco" # 'oco' | 'dualActive'
    percent: Optional[float] = None
    upper_target_price: Optional[float] = None
    upper_note: Optional[str] = None
    lower_target_price: Optional[float] = None
    lower_note: Optional[str] = None
    delta_absolute: Optional[float] = None
    volume_percent: Optional[float] = None
    base_price: Optional[float] = None
    base_volume: Optional[float] = None
    base_currency: Optional[str] = None
    counter_currency: Optional[str] = None
    market_symbol: Optional[str] = None
    language: Optional[str] = "fa"
    prefer_server_proxy: bool = False
    raw_rule: Optional[Dict[str, Any]] = None
    fcm_token: Optional[str] = ""
    check_interval_seconds: int = 180
    note: Optional[str] = None
    trigger_mode: Optional[str] = "oneShot" # 'oneShot' | 'recurring'
    alert_nature: Optional[str] = "price"    # 'price' | 'timer' | 'macro'
    sound_enabled: bool = True
    vibration_enabled: bool = True
    flash_enabled: bool = False
    tts_enabled: bool = True
    sound: Optional[str] = "alarm_siren"
    upper_sound: Optional[str] = None
    lower_sound: Optional[str] = None
    telegram_chat_id: Optional[str] = None
    webhook_url: Optional[str] = None
    warning: Optional[str] = None
    needs_attention: Optional[bool] = None
    needs_attention_reason: Optional[str] = None
    attention_notified_at: Optional[float] = None

class Alert(AlertCreate):
    id: str
    is_active: bool = True
    created_at: str = ""
    last_checked_at: float = 0.0
    last_triggered_at: float = 0.0
    last_eval_asof: Optional[int] = None
    last_eval_price: Optional[float] = None
    last_eval_volume: Optional[float] = None
    waiting_for_cross: bool = False
    last_macro_release_date: Optional[str] = None
    last_macro_value: Optional[float] = None

class AlertPublic(BaseModel):
    # Same as Alert but WITHOUT fcm_token (never returned to API clients)
    id: str
    ack_supported: bool = False
    user_id: str
    exchange: str
    symbol: str
    target_price: float = 0.0
    condition: str = "ABOVE"
    condition_type: Optional[str] = "priceThreshold"
    direction: Optional[str] = "above"
    both_way_behavior: Optional[str] = "oco"
    percent: Optional[float] = None
    upper_target_price: Optional[float] = None
    upper_note: Optional[str] = None
    lower_target_price: Optional[float] = None
    lower_note: Optional[str] = None
    delta_absolute: Optional[float] = None
    volume_percent: Optional[float] = None
    base_price: Optional[float] = None
    base_volume: Optional[float] = None
    base_currency: Optional[str] = None
    counter_currency: Optional[str] = None
    market_symbol: Optional[str] = None
    language: Optional[str] = "fa"
    prefer_server_proxy: bool = False
    raw_rule: Optional[Dict[str, Any]] = None
    check_interval_seconds: int = 180
    note: Optional[str] = None
    trigger_mode: Optional[str] = "oneShot"
    alert_nature: Optional[str] = "price"
    sound_enabled: bool = True
    vibration_enabled: bool = True
    flash_enabled: bool = False
    tts_enabled: bool = True
    sound: Optional[str] = "alarm_siren"
    upper_sound: Optional[str] = None
    lower_sound: Optional[str] = None
    telegram_chat_id: Optional[str] = None
    webhook_url: Optional[str] = None
    is_active: bool = True
    created_at: str
    last_checked_at: float = 0.0
    last_triggered_at: float = 0.0
    last_eval_asof: Optional[int] = None
    last_eval_price: Optional[float] = None
    last_eval_volume: Optional[float] = None
    current_volume: Optional[float] = None
    waiting_for_cross: bool = False
    last_macro_release_date: Optional[str] = None
    last_macro_value: Optional[float] = None
    warning: Optional[str] = None
    needs_attention: Optional[bool] = None
    needs_attention_reason: Optional[str] = None
    attention_notified_at: Optional[float] = None
    market_open: Optional[bool] = None
    market_state: Optional[str] = None
    market_next_open_fa: Optional[str] = None
    market_next_open_utc: Optional[int] = None
    server_now_utc: Optional[int] = None

class UserTelegramUpdateRequest(BaseModel):
    chat_id: Optional[str] = None
    is_connected: bool = True
    language: Optional[str] = None
    events_notification_enabled: Optional[bool] = None
    events_telegram_enabled: Optional[bool] = None
    events_crypto_enabled: Optional[bool] = None
    events_macro_enabled: Optional[bool] = None
    events_energy_enabled: Optional[bool] = None
    events_stocks_enabled: Optional[bool] = None
    events_iran_enabled: Optional[bool] = None
    iran_markets_enabled: Optional[bool] = None

class TelegramTestRequest(BaseModel):
    chat_id: str
    language: Optional[str] = None
    user_id: Optional[str] = None
