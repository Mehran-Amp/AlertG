# ممیزی ایمنی داده (REL14a — Data Safety Audit)

- **تاریخ:** 2026-12-28
- **نوع کار:** ممیزی فقط‌خواندنی (بدون هیچ تغییر کد یا حذف فایل).
- **مبنای بررسی:** فایل‌های فعلی اپ و سرور در مخزن (`pubspec.yaml` نسخه `3.7.0+35`, `android/app/src/main/AndroidManifest.xml`, `app/`, `lib/`, `docs/privacy_policy.html`, `docs/terms.html`).
- **محدودیت محیط:** در این کانتینر `.git` در دسترس نیست؛ بنابراین `git pull origin main` اجرا نشد و ممیزی بر مبنای وضعیت فعلی فایل‌های کاری انجام شده است.
- **قاعده‌ی صداقت:** هر موردی که صرفاً از روی کد مخزن قابل تعیین نیست با عبارت **«نامشخص، نیاز به بررسی مالک»** علامت‌گذاری شده است.

---

## ۱. داده‌های کاربر (مبدأ، محل ذخیره و مدت نگه‌داری)

| نوع داده | فایل مبدأ (اپ / سرور) | محل ذخیره‌سازی در سرور (و دستگاه) | مدت نگه‌داری (Retention) |
|---|---|---|---|
| **حساب کاربری (`acct_id`)** | `app/accounts.py` (`new_account_id`, `get_or_create_account_for_identity`) | سرور: `<DATA_DIR>/accounts.json` (`accounts[acct_id]`: `created_at`, `deleted`, `deleted_at`) | تا زمان حذف حساب؛ پس از حذف، رکورد tombstone (`deleted: true, deleted_at`) بدون هویت و نشست در `accounts.json` باقی می‌ماند. |
| **هویت Google (`sub` و `email`)** | `app/routes/auth.py` (`POST /api/auth/google`), `app/accounts.py` (`identities`) | سرور: `<DATA_DIR>/accounts.json` (`identities["google:<sub>"]`: `acct_id`, `email`, `linked_at`)؛ در UI ماسک می‌شود (`mask_email`). | تا زمان حذف حساب یا قطع اتصال هویت (در `DELETE /api/account` پاک می‌شود). |
| **هویت Telegram (`telegram_user_id` و `username`)** | `app/routes/auth.py` (`POST /api/auth/telegram/poll`), `app/accounts.py` | سرور: `<DATA_DIR>/accounts.json` (`identities["telegram:<id>"]`: `acct_id`, `username`, `linked_at`) | تا زمان حذف حساب یا قطع اتصال هویت (در `DELETE /api/account` پاک می‌شود). |
| **وضعیت موقت ورود تلگرام (`nonce`, `poll_secret_hash`)** | `app/auth_telegram_state.py` | سرور: `<DATA_DIR>/telegram_login.json` (فقط هش SHA-256 از `poll_secret`، وضعیت، `telegram_user_id`) | `DEFAULT_NONCE_TTL_SECONDS = 600` (۱۰ دقیقه)؛ پس از اولین poll به `used` تبدیل می‌شود. |
| **توکن نشست (`session_token`)** | `app/accounts.py` (`create_session`), `lib/core/services/auth_service.dart` | سرور: `<DATA_DIR>/accounts.json` (فقط هش SHA-256 در `sessions`)؛ دستگاه: `flutter_secure_storage` | سرور: `DEFAULT_SESSION_TTL_DAYS = 180` روز (تمدید لغزان هنگام استفاده، هر ساعت یک‌بار ذخیره)؛ با `POST /api/auth/logout` یا `DELETE /api/account` پاک می‌شود. |
| **شناسه چت تلگرام و تنظیمات اعلان/زبان** | `app/routes/user.py` (`POST /api/user/{user_id}/telegram`), `app/routes/auth.py`, `app/storage.py` | سرور: `<DATA_DIR>/user_profiles.json` (`telegram_chat_id`, `is_connected`, `telegram_alerts_opted_out`, `language`, فیلدهای `events_*_enabled`, `iran_markets_enabled`, `updated_at`) و کپی `telegram_chat_id` روی هر آلارم در `alerts.json` | تا زمان قطع اتصال یا `DELETE /api/account`. (در حالت مهمان، `POST /api/device/erase` روی `user_profiles.json` تغییری نمی‌دهد چون با `user_id` مشترک کلیدگذاری شده است.) |
| **توکن FCM دستگاه (`fcm_token`)** | `lib/core/services/fcm_notification_service.dart`, `app/models.py`, `app/storage.py`, `app/notifier/outbox.py` | دستگاه: `device_token.txt` (یا شناسه موقت `dev_<uuid16>` در نبود FCM)؛ سرور: روی هر آلارم در `alerts.json` (در `AlertPublic` به کلاینت برگردانده نمی‌شود)، در `<DATA_DIR>/fcm_outbox.json`، و هش SHA-256 در `<DATA_DIR>/transferred_tokens.json` و `accounts.json` (`fcm_hash`) | در `alerts.json` تا حذف آلارم/حساب/دستگاه؛ در `fcm_outbox.json` تا انقضای `FCM_ALERT_TTL_SECONDS` (پیش‌فرض `86400` ثانیه = ۲۴ ساعت)؛ در `transferred_tokens.json` بدون TTL خودکار در کد (`app/storage_transfer.py` پاک‌سازی خودکار ندارد، فقط با `POST /api/device/erase` حذف می‌شود). |
| **قوانین آلارم و یادداشت‌های کاربر** | `app/models.py` (`AlertCreate`/`Alert`), `app/routes/alerts.py`, `app/storage.py` | سرور: `<DATA_DIR>/alerts.json` (`user_id`, `exchange`, `symbol`, `target_price`, `condition`, `note`, `upper_note`, `lower_note`, `raw_rule`, `fcm_token`, `telegram_chat_id`, `webhook_url`, تنظیمات صدا/لرزش/فلش/TTS، `language` و وضعیت‌های ارزیابی)؛ بکاپ خودکار در `<DATA_DIR>/alerts_backup/<sha256[:8]>_<ts>.json` | اصلی: تا حذف توسط کاربر، `POST /api/device/erase` یا `DELETE /api/account`. بکاپ `alerts_backup`: حداکثر ۱۰ فایل آخر برای هر هش کاربر و حذف فایل‌های قدیمی‌تر از ۷ روز هنگام sync بعدی (`app/routes/alerts.py:704-712`). در صورت وجود Mojibake، بکاپ `*.original_corrupted.bak` و `*.backup_<ts>.bak` بدون حذف خودکار ساخته می‌شود (`app/storage.py:113-121`). |
| **شناسه‌ی دستگاه / سلامت دستگاه (`device_health`)** | `lib/core/services/device_health_service.dart:244`, `app/routes/devices.py` (`POST /api/device/heartbeat`) | سرور: `<DATA_DIR>/device_health.json` (`user_id`, `fcm_token_tail` حداکثر ۶ نویسه، `app_version`, `notifications_enabled`, `battery_unrestricted`, `fgs_running`, `ts_ms`, `received_at`) و تاریخچه در `<DATA_DIR>/device_heartbeat_history.jsonl` (فقط هش ۸ کاراکتری `user_id` و timestamp). هیچ `IMEI`، `Android ID` یا `Advertising ID` در کد جمع‌آوری نمی‌شود. | `device_health.json`: آخرین رکورد، بدون انقضای خودکار (در `DELETE /api/account` پاک می‌شود؛ در `POST /api/device/erase` پاک نمی‌شود). `device_heartbeat_history.jsonl`: `7` روز / `2 MB` با چرخش هر ۵۰۰ نوشتن (`app/routes/devices.py:25-27`). |
| **ژورنال تحویل اعلان (`delivery_journal`)** | `app/notifier/journal.py` | سرور: `<DATA_DIR>/delivery_journal.json` (`alert_id`, `state`, `queued_at`, `sent_at`, `acked_at`) و صف حافظه تا ۵۰۰ نمونه‌ی تأخیر ack؛ دستگاه: تاریخچه‌ی اعلان محلی | سرور: `JOURNAL_TTL_SECONDS = 86400` ثانیه (۲۴ ساعت). دستگاه: حداکثر ۲۰۰ مورد (`lib/features/notifications/repositories/notification_repository.dart:88-90`). |
| **داده‌های خرید و اشتراک (CafeBazaar)** | `lib/features/subscription/services/billing_verification_client.dart`, `app/billing_cafebazaar.py` | سرور: `<DATA_DIR>/entitlements.json` (`entitlements[acct_id]`: `tier`, `source`, `sku_id`, `product_type`, `token_hash`, `expires_at`, `auto_renewing`, `updated_at`؛ `used_tokens[sha256(token)]`: موارد بالا + `acct_id`, `order_id`, `verified_at`, `previous_tier`, `replaced_days`). **توکن خام خرید ذخیره یا لاگ نمی‌شود.** همچنین `<DATA_DIR>/entitlements.json.prev` و در صورت اجرای اسکریپت `scripts/backup_entitlements.py`: `<DATA_DIR>/backups/entitlements-YYYYMMDD.json`. | `entitlements.json`: بدون TTL و در `DELETE /api/account` نیز پاک **نمی‌شود**. `backups/entitlements-*.json`: ۱۴ فایل آخر نگه داشته می‌شود (`DEFAULT_KEEP_COUNT = 14`). فایل‌های `.bad.<epoch>` در صورت خرابی پاک‌سازی خودکار ندارند. |
| **لاگ‌های فنی و نشانی IP** | سرور: `server.py:33-42`, `app/routes/auth.py:66-92`؛ دستگاه: `lib/core/services/service_logger.dart` | سرور: `auth.py` IP را فقط برای rate-limit به‌مدت ۶۰ ثانیه در حافظه نگه می‌دارد. لاگ‌های Python فقط به `stdout` (`StreamHandler(sys.stdout)`) می‌روند؛ ذخیره‌سازی/چرخش فایل لاگ در سطح سیستم‌عامل/reverse proxy در مخزن تعریف نشده است. دستگاه: `<documents>/service_log.txt` (حداکثر `200 KB`، به‌صورت خودکار آپلود نمی‌شود). | حافظه‌ی rate-limit سرور: ۶۰ ثانیه. لاگ فایل سرور و access log وب‌سرور: **نامشخص، نیاز به بررسی مالک**. لاگ محلی دستگاه: سقف `200 KB` (برش به `100 KB`). |
| **شناسه مهمان (`user_default`)** | `lib/core/services/server_alert_service.dart:1080` | کاربران بدون ورود با رشته‌ی ثابت و مشترک `'user_default'` در درخواست‌ها و رکوردهای سرور شناخته می‌شوند. | تا پاک‌سازی دستی از طریق `POST /api/device/erase` (بر اساس `fcm_token`). |

---

## ۲. سرویس‌های ثالث و SDKها (مطابق `pubspec.yaml` و سرور)

در `pubspec.yaml` هیچ SDK تبلیغاتی یا تحلیلی/کرش‌ریپورتینگ (مثل AdMob، Firebase Analytics یا Crashlytics) وجود ندارد.

| سرویس / SDK | فایل مبدأ | داده‌های ارسالی / دریافتی |
|---|---|---|
| **Firebase Core & Messaging** (`firebase_core: ^3.6.0`, `firebase_messaging: ^15.1.3`؛ سرور: `firebase_admin`) | `pubspec.yaml:31-32`, `app/notifier/fcm.py` | دریافت و استفاده از توکن FCM دستگاه، ارسال payload داده-محور اعلان (`title`, `body`, تنظیمات صدا/لرزش/TTS و داده هشدار) از طریق سرور به Firebase جهت تحویل push. |
| **Google Sign-In** (`google_sign_in: ^6.2.1`؛ سرور: `google-auth`) | `pubspec.yaml:48`, `app/routes/auth.py:113-148` | در صورت انتخاب ورود با Google (اختیاری): `id_token` برای اعتبارسنجی به سرور فرستاده می‌شود و سرور `sub` و `email` تأییدشده را ذخیره می‌کند. |
| **Telegram Bot API** (سرور: `httpx`؛ اپ: `url_launcher: ^6.3.1` برای بازکردن دیپ‌لینک) | `pubspec.yaml:49`, `app/notifier/telegram.py`, `app/routes/auth.py`, `app/routes/telegram.py` | در ورود با تلگرام: `nonce` و پس از تأیید کاربر، `telegram_user_id` و `username`. در اعلان تلگرام: `telegram_chat_id`، زبان کاربر و متن کارت هشدار قیمتی. |
| **CafeBazaar / Poolakey** (`flutter_poolakey: ^2.2.0+1.0.0`؛ سرور: `pardakht.cafebazaar.ir`) | `pubspec.yaml:52`, `lib/features/subscription/services/flutter_poolakey_gateway.dart`, `app/billing_cafebazaar.py` | هنگام خرید/بازیابی اشتراک: `package_name`, `sku_id`, `purchase_token` (برای اعتبارسنجی به سرور و از سرور به API رسمی کافه‌بازار ارسال می‌شود؛ روی سرور فقط هش SHA-256 ذخیره می‌شود) و `order_id` اختیاری. |
| **تأمین‌کنندگان نرخ بازار و آیکون** (CoinGecko برای آیکون در `crypto_icons.dart`، صرافی‌ها/بورس در `app/markets/`) | `lib/core/utils/crypto_icons.dart`, `app/markets/*` | فقط درخواست‌های عمومی نماد/قیمت/آیکون؛ در کد ارسالی از سرور یا کلاینت، ایمیل/توکن/شناسه حساب کاربر ارسال نمی‌شود (اما نشانی IP درخواست‌کننده برای CoinGecko هنگام بارگذاری آیکون از گوشی قابل مشاهده است). |
| **سایر پکیج‌های محلی/سیستمی `pubspec.yaml`** | `flutter_bloc`, `equatable`, `path_provider`, `flutter_secure_storage`, `dio`, `http`, `flutter_local_notifications`, `flutter_background_service`, `permission_handler`, `audioplayers`, `intl`, `uuid`, `alarmer_native` | هیچ‌کدام به‌خودی‌خود داده‌ای به سرویس ثالث مستقل ارسال نمی‌کنند (ذخیره‌سازی محلی، شبکه عمومی، اعلان محلی، سرویس پس‌زمینه، صدا و مجوز). |

---

## ۳. مجوزهای اندروید (`android/app/src/main/AndroidManifest.xml`)

*(فایل `plugins/alarmer_native/android/src/main/AndroidManifest.xml` خالی است و مجوز اضافه‌ای ندارد.)*

| مجوز (`uses-permission`) | خط | دلیل استفاده در اپ |
|---|---|---|
| `android.permission.INTERNET` | `4` | ارتباط با سرور (همگام‌سازی آلارم، احراز هویت، خرید، وضعیت سلامت)، دریافت قیمت‌ها و آیکون‌ها. |
| `android.permission.ACCESS_NETWORK_STATE` | `5` | بررسی وضعیت اتصال شبکه قبل از درخواست‌ها/سرویس پس‌زمینه. |
| `android.permission.POST_NOTIFICATIONS` | `6` | نمایش اعلان‌های هشدار قیمتی و اعلان پایدار سرویس در اندروید ۱۳+. |
| `android.permission.WAKE_LOCK` | `7` | بیدار نگه‌داشتن پردازنده هنگام پردازش هشدارها در پس‌زمینه و دریافت اعلان. |
| `android.permission.VIBRATE` | `8` | لرزش دستگاه هنگام به‌صدا درآمدن هشدار قیمتی. |
| `android.permission.RECEIVE_BOOT_COMPLETED` | `9` | بازیابی و راه‌اندازی مجدد زمان‌بندی اعلان‌ها/سرویس پس از راه‌اندازی مجدد گوشی (`ScheduledNotificationBootReceiver`). |
| `android.permission.FOREGROUND_SERVICE` | `13` | اجرای سرویس پایش پس‌زمینه به‌صورت Foreground Service. |
| `android.permission.FOREGROUND_SERVICE_DATA_SYNC` | `14` | نوع `dataSync` سرویس پس‌زمینه در اندروید ۱۴+ (`BackgroundService`). |
| `android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | `17` | درخواست معافیت از بهینه‌سازی باتری تا سرویس پایش و هشدارها توسط Doze متوقف نشوند. |
| `com.farsitel.bazaar.permission.PAY_THROUGH_BAZAAR` | `20` | پرداخت درون‌برنامه‌ای کافه‌بازار (Poolakey). |

*(توجه: `uses-feature android.hardware.camera.flash` با `required="false"` در خط `10` برای فلش SOS تعریف شده است و مجوز دوربین `CAMERA` در manifest وجود ندارد.)*

---

## ۴. وضعیت حذف حساب و داده‌ها

- **endpoint سمت سرور:**
  - **حساب کاربری (موجود است):** `DELETE /api/account` (و `/account`) در `app/routes/auth.py:336-398` (با `require_session`). موارد پاک‌شونده: آلارم‌های `acct_id` در `ALERTS_DB`، پروفایل در `USER_PROFILES_DB`، ردیف‌های مرتبط در `OUTBOX` و `JOURNAL`، رکورد `DEVICE_HEALTH[acct_id]`، و تمام `identities` و `sessions` در `accounts.json`.
    - **موارد باقیمانده پس از `DELETE /api/account`:** رکورد tombstone در `accounts.json` (`created_at`, `deleted: true`, `deleted_at`)؛ رکوردهای `entitlements.json` (`entitlements` و `used_tokens`)؛ بکاپ‌های `backups/entitlements-*.json` و `entitlements.json.prev`؛ بکاپ‌های `alerts_backup/<sha256[:8]>_*.json` (تا ۷ روز/۱۰ فایل)؛ `transferred_tokens.json`؛ `device_heartbeat_history.jsonl` (تا ۷ روز، هش ۸ کاراکتری).
  - **داده‌های دستگاه / مهمان (موجود است):** `POST /api/device/erase` (و `/device/erase`) در `app/routes/device_erase.py:54-152`. بر اساس `fcm_token` آلارم‌ها، ردیف‌های مرتبط `OUTBOX`/`JOURNAL`/`DEAD_TOKENS` و رکوردهای انتقال (`_ACTIVE_CODES` و `transferred_tokens.json`) را پاک می‌کند. (`DEVICE_HEALTH`، `user_profiles.json`، `alerts_backup/` و `entitlements.json` را دست نمی‌زند.)
- **دکمه‌ی داخل اپ (موجود است):**
  - برای **کاربر لاگین‌شده:** `تنظیمات ← حساب کاربری ← حذف حساب` (`lib/features/settings/pages/subpages/account_page.dart:340` → `AuthService.deleteAccount()` → `DELETE /api/account` و سپس پاک‌سازی فایل‌های محلی).
  - برای **حالت مهمان / همه‌ی کاربران:** `تنظیمات ← حقوقی و درباره برنامه ← حذف همه‌ی داده‌های من` (`lib/features/settings/pages/settings_page.dart:1703-1710` با کلید `settings_action_delete_all_data` → `POST /api/device/erase` و پاک‌سازی داده‌های محلی).
  - لینک وب راهنمای حذف حساب (`DELETE_ACCOUNT_URL`): در `lib/core/config.dart:28-31` به‌صورت پیش‌فرض خالی است (`''`) و فقط در صورت مقداردهی در `--dart-define` در بخش «حقوقی و درباره برنامه» نمایش داده می‌شود.

---

## ۵. مقایسه با متن‌های حقوقی (`docs/privacy_policy.html` و `docs/terms.html`)

*(این دو فایل تنها صفحات کامل privacy/terms در مخزن هستند. لینک‌های `PRIVACY_POLICY_URL`، `TERMS_URL` و `DELETE_ACCOUNT_URL` در `lib/core/config.dart:20-31` به‌صورت پیش‌فرض خالی هستند و اگر هنگام بیلد مقداردهی نشوند در اپ نمایش داده نمی‌شوند.)*

| # | بند در متن حقوقی | رفتار واقعی کد | وضعیت / اقدام پیشنهادی |
|---|---|---|---|
| ۱ | `privacy_policy.html` (کل سند، بخش ۱ و ۲): هیچ اشاره‌ای به **پرداخت درون‌برنامه‌ای کافه‌بازار / Poolakey** و داده‌های خرید (`sku_id`, `order_id`, هش `purchase_token`, `entitlements.json`, بکاپ‌های ۱۴ روزه) نشده است. | `flutter_poolakey` در `pubspec.yaml:52` و `app/billing_cafebazaar.py` خریدها را با `pardakht.cafebazaar.ir` اعتبارسنجی و ذخیره می‌کنند. | **ناهماهنگی مهم:** سرویس کافه‌بازار و داده‌های خرید/نگه‌داری آن‌ها باید به سیاست حریم خصوصی اضافه شود. |
| ۲ | `privacy_policy.html` §۳ و `terms.html` §۳: ادعا شده «هر حساب فقط روی یک گوشی فعال است؛ با ورود در گوشی دوم، نشست قبلی باطل و هشدارهای گوشی اول پاک‌سازی می‌شوند». | `app/accounts.py:555` تابع `revoke_all_sessions` را دارد اما `app/routes/auth.py` در ورود Google (`283-298`) یا Telegram (`468-491`) آن را صدا نمی‌زند؛ بنابراین نشست قبلی به‌صورت خودکار باطل نمی‌شود. | **ناهماهنگی مهم:** یا کد ورود باید نشست‌های قبلی را باطل کند یا متن حقوقی اصلاح شود. |
| ۳ | `privacy_policy.html` §۴: مسیر حذف داده‌ی مهمان را **«تنظیمات ← داده و پشتیبان ← حذف همه‌ی داده‌های من»** نوشته است. | در کد (`lib/features/settings/pages/settings_page.dart:1649, 1703-1710` و `fa.dart:358, 607`) مسیر واقعی **«تنظیمات ← حقوقی و درباره برنامه ← حذف همه‌ی داده‌های من»** است. | **ناهماهنگی جزئی:** نام مسیر در `privacy_policy.html` به‌روز شود. |
| ۴ | `privacy_policy.html` §۴: ادعا شده با حذف حساب، «تمام داده‌ها بلافاصله و غیرقابل بازگشت حذف می‌شوند». | در `DELETE /api/account` (`app/routes/auth.py:336-398`) رکورد tombstone در `accounts.json`، داده‌های `entitlements.json` (و بکاپ‌های ۱۴ روزه)، `alerts_backup/` (تا ۷ روز)، `transferred_tokens.json` و `device_heartbeat_history.jsonl` (تا ۷ روز) باقی می‌مانند. | **ناهماهنگی مهم:** استثناهای نگه‌داری (سوابق مالی/بکاپ/tombstone) باید شفاف بیان شوند یا در endpoint حذف شوند. |
| ۵ | `privacy_policy.html` §۱: نگه‌داری هش SHA-256 توکن را فقط «هنگام انتقال به گوشی جدید» ذکر کرده است. | علاوه بر `transferred_tokens.json`، هش `fcm_hash` در `accounts.json` (`sessions`) و `token_hash` در `entitlements.json` و `device_heartbeat_history.jsonl` (۷ روزه، هش ۸ کاراکتری) نیز ذخیره می‌شود. | **ناهماهنگی جزئی:** متن کامل‌تر شود. |
| ۶ | `privacy_policy.html` §۲: گفته شده برای قیمت/بازار هیچ داده‌ای جز نماد به منابع ثالث نمی‌رود. | در `lib/core/utils/crypto_icons.dart` آیکون‌ها مستقیماً از `assets.coingecko.com` روی گوشی بارگذاری می‌شوند (بدون ارسال ایمیل/توکن، اما با افشای طبیعی IP گوشی به CoinGecko). | **نیاز به شفاف‌سازی جزئی** (در صورت حساسیت). |
| ۷ | `privacy_policy.html` §۵: ادعا شده «لاگ‌ها بر اساس حجم چرخانده می‌شوند و فقط چند نسخه‌ی اخیر نگه داشته می‌شود». | `server.py:33-42` فقط `StreamHandler(sys.stdout)` دارد و تنظیمات چرخش فایل لاگ در مخزن نیست. | **نامشخص، نیاز به بررسی مالک** (بررسی `systemd`/`journald`/`nginx`/logrotate روی سرور `server360`). |
| ۸ | `privacy_policy.html` §۳: «تمامی ارتباطات از طریق HTTPS و WSS انجام می‌شود». | مسیر اصلی (`ServerAlertService.effectiveBaseUrl`) `https://aisocialfeed.com` است و `AndroidManifest.xml:26` دارای `android:usesCleartextTraffic="false"` است؛ اما `lib/features/widgets/server_status_button.dart:56-57` هنوز دو آدرس `http://5.9.73.43:8000` و `http://aisocialfeed.com:8000` را در لیست کاندیدا دارد (روی اندروید به‌دلیل `usesCleartextTraffic="false"` مسدود می‌شود). | **ناهماهنگی جزئی در کد کاندیدا** (موضوع امنیت/پاک‌سازی در فاز جداگانه). |

---

## ۶. جدول خلاصه‌ی Data Safety

| نوع داده | جمع می‌شود؟ | به سرویس ثالث فرستاده می‌شود؟ (کدام) | رمزگذاری در انتقال (HTTPS)؟ | کاربر می‌تواند حذف کند؟ (چگونه) |
|---|---|---|---|---|
| **ایمیل و شناسه‌ی Google (`sub`)** | بله (اختیاری، فقط در صورت ورود با Google) | بله — تأیید `id_token` با Google OAuth (`accounts.google.com` / `google-auth`) | بله (`HTTPS`؛ `usesCleartextTraffic="false"`) | بله — `تنظیمات ← حساب کاربری ← حذف حساب` (`DELETE /api/account`) یا درخواست ایمیلی |
| **شناسه‌ی عددی و نام کاربری Telegram** | بله (اختیاری، در ورود/اتصال تلگرام) | بله — Telegram Bot API (`@ANIPriceAlert_bot`) برای ورود و ارسال هشدار | بله (`HTTPS`) | بله — `DELETE /api/account` (حساب) یا قطع اتصال تلگرام در تنظیمات |
| **`telegram_chat_id` و ترجیحات رویداد** | بله (در صورت فعال‌سازی اعلان تلگرام) | بله — Telegram Bot API برای ارسال پیام هشدار | بله (`HTTPS`) | بله — قطع اتصال از تنظیمات تلگرام یا `DELETE /api/account` *(در حالت مهمان با `POST /api/device/erase` پاک نمی‌شود)* |
| **توکن اعلان دستگاه (FCM Token)** | بله | بله — Firebase Cloud Messaging (Google) جهت تحویل push | بله (`HTTPS`) | بله (محدود) — `تنظیمات ← حقوقی و درباره برنامه ← حذف همه‌ی داده‌های من` (`POST /api/device/erase`) یا `DELETE /api/account` *(چرخش توکن محلی نیز انجام می‌شود؛ `device_heartbeat_history.jsonl` تا ۷ روز می‌ماند)* |
| **توکن نشست (`session_token`)** | بله (فقط کاربر لاگین‌شده؛ روی سرور فقط هش SHA-256) | خیر | بله (`HTTPS` در هدر `Authorization: Bearer`) | بله — خروج (`POST /api/auth/logout`) یا حذف حساب (`DELETE /api/account`) |
| **شناسه‌ی داخلی حساب (`acct_id`)** | بله (فقط کاربر لاگین‌شده) | خیر *(فقط به عنوان `developerPayload` در کافه‌بازار در صورت فعال‌بودن خرید)* | بله (`HTTPS`) | جزئی — هویت/نشست/آلارم‌ها با `DELETE /api/account` حذف می‌شوند، اما tombstone (`deleted: true`) در `accounts.json` و رکورد `entitlements.json` باقی می‌مانند |
| **قوانین آلارم و یادداشت‌های دلخواه** | بله | جزئی — متن اعلانِ ساخته شده از آلارم هنگام تریگر به Firebase FCM و (در صورت فعال‌بودن) Telegram Bot API فرستاده می‌شود | بله (`HTTPS`) | بله — حذف تکی، `POST /api/device/erase` یا `DELETE /api/account` *(بکاپ‌های `alerts_backup/` حداکثر ۷ روز/۱۰ فایل می‌مانند)* |
| **سلامت دستگاه (نسخه اپ، ۶ کاراکتر آخر توکن، وضعیت باتری/اعلان/سرویس)** | بله (`POST /api/device/heartbeat`) | خیر | بله (`HTTPS`) | جزئی — در `DELETE /api/account` رکورد `device_health.json` پاک می‌شود؛ در `POST /api/device/erase` پاک نمی‌شود و تاریخچه هش‌شده تا ۷ روز می‌ماند |
| **شناسه‌ی سخت‌افزاری / تبلیغاتی (`IMEI`, `Android ID`, `Ad ID`)** | خیر | خیر | نامرتبط | نامرتبط |
| **تاریخچه‌ی خرید و اشتراک (`sku_id`, `order_id`, هش `purchase_token`, `tier`, `expires_at`)** | بله (فقط در صورت خرید اشتراک) | بله — CafeBazaar Developer API v2 (`pardakht.cafebazaar.ir`) جهت اعتبارسنجی خرید | بله (`HTTPS`) | خیر — در `DELETE /api/account` پاک نمی‌شود و بکاپ روزانه (۱۴ فایل) نیز دارد؛ سیاست حذف سوابق مالی: **نامشخص، نیاز به بررسی مالک** |
| **لاگ محلی عیب‌یابی (`service_log.txt`)** | بله (فقط روی گوشی، حداکثر `200 KB`) | خیر (خودکار آپلود نمی‌شود) | نامرتبط | با پاک‌کردن داده‌ی اپ یا حذف/نصب مجدد از تنظیمات اندروید |
| **نشانی IP و لاگ‌های فنی/دسترسی سرور** | بله (در `auth.py` برای rate-limit ۶۰ ثانیه‌ای در حافظه؛ جزئیات لاگ فایل/وب‌سرور خارج از مخزن است) | **نامشخص، نیاز به بررسی مالک** (وابسته به CDN/پراکسی سرور مثل Cloudflare) | بله برای `https://aisocialfeed.com`؛ وضعیت پشت reverse proxy: **نامشخص، نیاز به بررسی مالک** | **نامشخص، نیاز به بررسی مالک** |

---

## ۷. فهرست فایل‌های تغییرکرده در این فاز

- **فایل جدید:** `docs/DATA_SAFETY_AUDIT.md`
- **فایل تغییرکرده یا حذف‌شده:** هیچ.
