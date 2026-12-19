# دستور کار برنامه‌نویس: مسیر نهایی تا انتشار (REL5 تا REL16 + NR0 تا NR5)

**وضعیت:** فازبندی پیشنهادی Claude، بر اساس کد واقعی `main` (`cf33822`) در ۱۹ دسامبر ۲۰۲۶.
**قبل از شروع:** `git pull origin main`، سپس `docs/PRE_RELEASE_MASTER_PLAN.md` بخش ۰ و ۱ (قواعد کار و قالب گزارش) را بخوان. همه‌ی آن قواعد اینجا هم معتبر است.
**فازها را به ترتیب انجام بده.** هر فاز یک commit (یا چند commit کوچک) و یک گزارش در `docs/phase_reports/<ID>.md` و یک ردیف در `docs/phase_reports/INDEX.md` دارد.
**در هر CHECKPOINT متوقف شو** و منتظر تأیید مالک بمان. اگر چیزی مبهم بود حدس نزن؛ در `docs/phase_reports/QUESTIONS.md` بنویس.

## علامت‌ها
- ✅ **مجاز:** با تحویل این فایل، شروع آن فاز تأیید شده است.
- ⛔ **متوقف:** تا وقتی مالک صراحتاً نگفته «<ID> go» شروع نکن.
- 🔒 **PR لازم:** فایل‌های محافظت‌شده. روی برنچ کار کن و PR باز کن، مستقیم روی `main` push نکن.
- 👤 کار مالک است، نه برنامه‌نویس.

---

# قواعد ثابت (خلاصه، علاوه بر MASTER_PLAN بخش ۰)

1. **فایل‌های 🔒 PR-gated:** `app/engine/checker.py`، `app/storage.py`، `app/routes/alerts.py`، `app/models.py`، `app/security.py`، `app/notifier/telegram.py`، `server.py`، `requirements.txt`، `pubspec.yaml`، `AndroidManifest.xml`، فایل‌های gradle. (در چند فاز قبلی مستقیم روی `main` push شد؛ این بار تکرار نشود.)
2. **هیچ commit ای نباید گزارش‌های موجود را حذف کند.** (commit `02166e1` گزارش‌های REL4 و LEGAL1 را پاک کرد؛ REL5 همین را ترمیم می‌کند.)
3. **تست‌ها فقط با خروجی واقعی.** PC: `check.ps1`. سرور: `bash scripts/check_server.sh --skip-pull`.
4. **قاعده‌ی سرور (`server360`، مسیر `/home/aisocial/b`):**
   - سرور فقط `git pull origin main` می‌کند؛ هیچ‌وقت commit یا push از آن انجام نمی‌شود (توکن push روی آن نیست و نباید باشد).
   - هیچ‌وقت دو `pytest` هم‌زمان روی سرور اجرا نکن (پوشه‌ی موقت مشترک است و تداخل خطای کاذب می‌دهد).
   - اجرای کامل ~۴ دقیقه طول می‌کشد. با `nohup` یا `tmux` اجرا کن تا قطع شدن SSH اجرا را نکُشد.
   - سرور را ریستارت نکن مگر وقتی `app/` تغییر کرده و مالک گفته؛ دستور: `./run_server.sh restart`.
5. **کلیدها:** همیشه placeholder (`000000`=API_KEY، `111111`=ADMIN_KEY، `222222`=gateway، `333333`=TSETMC، `444444`=bridge). هیچ کلید واقعی در کد، لاگ، گزارش یا خروجی چاپ نشود.
6. **بازارها ایزوله‌اند.** فاز فقط فایل‌های نام‌برده را تغییر می‌دهد. چیز اضافه دیدی، در گزارش زیر «Surprises / follow-ups» بنویس، انجام نده.
7. **متن‌های کاربر** در هر ۱۰ زبان (`lib/core/localization/locales/`) و `test/localization_parity_test.dart` سبز بماند.

---

# گروه R0: پاکسازی و ثبت (docs / scripts / tests)

## REL5 ✅ بازگرداندن گزارش‌های حذف‌شده و هم‌ترازی INDEX
- **فایل‌ها:** `docs/phase_reports/REL4.md`، `LEGAL1.md`، `INDEX.md` (فقط docs).
- **کار:**
  1. `REL4.md` و `LEGAL1.md` را از commit `6c84418` بازگردان (`git show 6c84418:docs/phase_reports/REL4.md > ...`).
  2. در `REL4.md` وضعیت را به‌روز کن: `usesCleartextTraffic="false"` در مانیفست اصلی؛ مانیفست debug حذف شده (commit `02166e1`)، پس بیلد debug هم فقط HTTPS است. دو خط `http://` در `server_status_button.dart` را در «follow-ups» نگه دار.
  3. ردیف‌های `INDEX.md` را برای REL4، LEGAL1، REL6، REL7، REL9a، AC-FIX2 با commit hash واقعی و وضعیت درست هم‌تراز کن. هر ردیف فقط چیزی را بگوید که واقعاً اجرا شده.
- **پذیرش:** `git ls-files docs/phase_reports | grep -E "REL4|LEGAL1"` هر دو را نشان دهد. هیچ فایل غیر docs تغییر نکرده باشد (`git diff --stat`).

## REL9b ✅ تکمیل اصلاحات `check_server.sh` و `.gitignore`
- **فایل‌ها:** `scripts/check_server.sh`، `.gitignore`.
- **کار:**
  1. در مسیر timeout، پیام `line N: /dev/fd/62: No such file or directory` چاپ می‌شد و «last 5 lines» خالی بود. commit `cf33822` فقط حالت لاگ خالی را اصلاح کرده؛ بررسی کن خطای `/dev/fd` کاملاً رفته باشد (process substitution را با فایل موقت یا `tail` مستقیم عوض کن).
  2. به `.gitignore` اضافه کن (هر خط با یک کامنت کوتاه): `transferred_tokens.json`، `iran_bourse_poller.lock`، `reports/soak_*.json`، `snapshots/baseline_*.json`، `catalog_snapshots/snapshot_v2_*.json`. هیچ ورودی قبلی را حذف نکن و هیچ فایلی را پاک نکن.
  3. مرحله‌ی `secrets` اگر `transferred_tokens.json` توسط git ردیابی شد، RED بدهد.
- **پذیرش:**
  - `bash -n scripts/check_server.sh` بدون خروجی.
  - `CHECK_TEST_TIMEOUT=20 bash scripts/check_server.sh --skip-pull --only test` ← RED، بدون خطای `/dev/fd`، ۵ خط آخر لاگ نمایش داده شود، هیچ pytest یتیم نماند (`ps -eo pid,cmd | grep pytest | grep -v grep` خالی).
  - روی سرور: `git status --short` هیچ‌کدام از ۵ مسیر بالا را با `??` نشان ندهد.
  - `--only secrets` GREEN.

## REL10 ✅ رفع ناپایداری `test_ws_stale_cleanup`
- **شواهد:** در اجرای کامل روی سرور، `tests/test_ws_stale_cleanup.py::TestStaleCleanup::test_fresh_socket_not_disconnected` گاهی `ERROR` (نه FAILED) می‌دهد و با `--lf` سبز می‌شود. قبلاً یک خطای مشابه `FileNotFoundError` در `isolate_test_environment` (`tests/conftest.py:95`، `shutil.copy2` روی `catalog.json`) دیده شد.
- **فایل‌ها:** فقط `tests/` (و اگر لازم شد `tests/conftest.py`). بدون تغییر در `app/`.
- **کار:**
  1. علت واقعی را پیدا کن (لاگ ERROR را از مالک بگیر یا با اجرای مکرر `pytest tests/test_ws_stale_cleanup.py -p no:cacheprovider` ۲۰ بار، یک‌بار هم زیر بار مصنوعی، بازتولید کن). حدس نزن؛ در گزارش خطای دقیق را بیاور.
  2. اگر علت وابستگی تست به فایل زنده‌ی `catalog.json` سرور است، `isolate_test_environment` از یک نسخه‌ی ثابت داخل `tests/fixtures/` استفاده کند.
  3. اگر علت timing است، پنجره‌ها را بزرگ کن (مثل REL7).
- **پذیرش:** ۲۰ اجرای پشت‌سرهم همان فایل روی سرور بدون ERROR؛ سپس اجرای کامل `check_server.sh` بدون `[WARN] flaky`.

## REL8 ⛔ باگ negative cache بعد از TIMEOUT (فقط با «REL8 go» از مالک)
- **مسئله:** در `app/markets/crypto_ondemand.py` برای snapshotهای خطا `as_of=now_ts` است و `now_ts` قبل از fetch گرفته می‌شود (خط ۳۶). بعد از timeout ۶ ثانیه، سن snapshot از `NEG_TTL=5s` بیشتر است و negative cache هرگز عمل نمی‌کند.
- **کار:** برای snapshotهای خطا از `time.time()` بعد از fetch استفاده شود. تست جدید: timeout ← دو فراخوانی پشت‌سرهم ← adapter فقط یک بار صدا زده شود. بقیه‌ی تست‌های crypto سبز بماند.

### 🔶 CHECKPOINT-R1
مالک: `check.ps1` روی PC و `check_server.sh` روی سرور (با `nohup`). هر دو GREEN، بدون `[WARN] flaky`.

---

# گروه N: پایداری نوتیفیکیشن (بزرگ‌ترین ریسک باز)

**پس‌زمینه:** کاربر گزارش داده هشدارها شبانه نمی‌رسند تا اپ باز شود (Redmi Note 8 Pro). سرور پیام data-only با `priority='high'` می‌فرستد (`app/notifier/fcm.py`) و صدا/بنر فقط وقتی کار می‌کند که isolate دارت بیدار شود. علت اثبات نشده؛ ممکن است MIUI process را بکشد. **قبل از هر تغییر رفتاری شواهد جمع می‌شود.**

## NR0 ✅ ابزار گزارش تحویل (فقط‌خواندنی) — اصلاح‌شده بر پایه‌ی کد واقعی
- **فایل‌ها:** جدید `scripts/delivery_report.py` + `tests/test_delivery_report.py`. بدون تغییر در `app/`.
- **ساختار واقعی داده (از کد):**
  - `delivery_journal.json` (`app/notifier/journal.py`): کلید = `delivery_id`؛ مقدار: `alert_id`، `state` (`queued|sent|acked|unacked`)، `queued_at`، `sent_at`، `acked_at`، `unacked_at`، `telegram_fallback_sent`. **TTL فقط ۲۴ ساعت** است (ورودی‌های قدیمی‌تر هنگام بارگذاری و با هر `record_queued` حذف می‌شوند) و **شناسه‌ی کاربر/دستگاه ندارد**.
  - `fcm_outbox.json` (`app/notifier/outbox.py`): فقط ورودی‌های فعال؛ `resend_count`، `attempts`، `phase`، `expires_at`.
  - `device_health.json` (`app/routes/devices.py`): فقط **آخرین** heartbeat هر کاربر: `received_at`، `battery_unrestricted`، `fgs_running`، `notifications_enabled`، `app_version`، `fcm_token_tail` (۶ نویسه). سابقه ندارد و نوع توکن (`dev_` یا واقعی) از آن مشخص نمی‌شود.
- **کار:** اسکریپت `--dir <مسیر> [--hours N] [--now <epoch>]` فقط‌خواندنی و بدون وابستگی شبکه:
  - ژورنال: تعداد کل؛ توزیع `state`؛ برای `acked` درصد در ≤۱۰ ثانیه، ≤۶۰ ثانیه، >۶۰ ثانیه (از `acked_at - sent_at`)؛ میانگین/میانه/p95؛ تعداد `unacked`؛ تعداد `telegram_fallback_sent`؛ **همین آمار جدا برای ساعات ۲۳:۰۰ تا ۰۷:۰۰ زمان محلی سرور** (بخش «شب») بر پایه‌ی `queued_at`.
  - outbox: تعداد ورودی فعال و توزیع `resend_count`.
  - دستگاه‌ها: برای هر کاربر (فقط ۸ نویسه‌ی اول `sha256(user_id)`)، سن آخرین heartbeat، `battery_unrestricted`، `fgs_running`، `notifications_enabled`، `app_version`؛ دستگاه با سن > ۴۵ دقیقه با برچسب `SILENT` (همان آستانه‌ی `SILENT_DEVICE_AGE_SECONDS` در `outbox.py`).
  - هیچ `user_id`، `chat_id`، توکن، ایمیل یا `fcm_token_tail` چاپ نشود. فایل ناموجود/خالی/خراب ← پیام روشن، نه کرش.
- **پذیرش:** تست‌ها با دیتای ساختگی (شامل ژورنال خالی، JSON خراب، فیلد `null`، ورودی‌ای که `sent_at` ندارد، ورودی خارج از بازه). اجرای واقعی `python3 scripts/delivery_report.py --dir /home/aisocial/b --hours 24` روی `server360` توسط مالک.
- **نکته‌ی عملیاتی:** چون TTL ژورنال ۲۴ ساعت است، گزارش شب باید **صبح بعد از آن شب** گرفته شود؛ همچنین `cp delivery_journal.json ~/journal_YYYYMMDD.json` بلافاصله بعد از بیدار شدن.

## NR1 ✅ ACK صادقانه و هم‌ترازی timeoutها (فقط کلاینت)
- **فایل‌ها:** `lib/core/services/delivery_ack_service.dart`، `lib/core/services/fcm_notification_service.dart`، `lib/core/services/server_alert_service.dart` (فقط در صورت نیاز) + تست‌ها.
- **کار:**
  1. `DeliveryAckService.flush()` نتیجه‌ی واقعی برگرداند (تعداد ارسال‌شده و باقی‌مانده، یا `bool`).
  2. لاگ `alert.ack` (حدود `fcm_notification_service.dart:199-209`) فقط وقتی ACK واقعاً ارسال شد `acked` بنویسد؛ در غیر این صورت `ack.deferred` یا `ack.timeout`. الان با `.timeout(5s, onTimeout: () {})` همیشه `acked` ثبت می‌شود.
  3. timeoutها هم‌تراز شوند: ارسال ACK در پس‌زمینه ۱۰ ثانیه (`ServerAlertService.post`) ولی انتظار ۵ ثانیه است. هر دو را به یک ثابت مشترک (مثلاً ۸ ثانیه) برسان و در پس‌زمینه از آن استفاده کن.
  4. `ServerAlertService.initialize()` را داخل `try/catch` به `firebaseMessagingBackgroundHandler` اضافه کن تا هرگز مانع نمایش نوتیفیکیشن نشود.
  5. ثبت تکراری `FirebaseMessaging.onBackgroundMessage` (خطوط ~۴۰۳ و ~۴۲۹) را فقط اگر واقعاً تکراری و بی‌اثر است یکی کن؛ اگر شک داری دست نزن و در گزارش بنویس.
- **پذیرش:** `check.ps1` GREEN. تست واحد: (الف) flush موفق ← `acked`؛ (ب) flush با timeout ← `ack.timeout` و هرگز `acked`؛ (ج) خطای شبکه ← `ack.deferred`؛ (د) فایل ACK بعد از شکست روی دیسک بماند.

## NR2 ✅ «آخرین بیداری پس‌زمینه» + راهنمای OEM (فقط کلاینت)
- **فایل‌ها:** صفحه‌ی Reliability/Notification Health موجود (`notification_health_page.dart`، `device_health_card.dart`)، فایل‌های locale + تست.
- **کار:**
  1. از لاگ `fcm.bg handler entered` (خود `ServiceLogger`) زمان آخرین بیداری پس‌زمینه را بخوان و در صفحه به‌صورت «آخرین دریافت در پس‌زمینه: …» نشان بده.
  2. اگر heartbeat یا آخرین بیداری بیش از ۱۲ ساعت قدیمی بود، کارت راهنما نشان بده (فعال‌سازی Autostart، Battery saver روی «No restrictions»، قفل کردن اپ در recents، مجوز pop-up/lock-screen) با متن عمومی برای MIUI/Samsung/Oppo. متن در هر ۱۰ زبان.
  3. هیچ تغییری در منطق ارسال یا دریافت نباشد.
- **پذیرش:** `check.ps1` GREEN (شامل `localization_parity_test`). تست ویجت برای هر دو حالت (تازه/قدیمی).

## NR3 ⛔ طراحی fallback با بلوک `notification` (فقط سند؛ با «NR3 go»)
- **خروجی:** فقط `docs/NOTIFICATION_FALLBACK_DESIGN.md`، بدون کد.
- **سؤال اصلی:** وقتی ACK نیامد و resend بعدی شامل بلوک `notification` (کانال `alarmer_channel_sound_vibrate_v5`) است، اندروید در پس‌زمینه آن را خودش نمایش می‌دهد و handler دارت اجرا نمی‌شود، پس **ACK هم ارسال نمی‌شود** و سرور به Telegram fallback می‌رسد. سند باید معین کند: وضعیت تازه‌ی `delivered_by_os` در journal؟ ACK هنگام tap/باز شدن اپ؟ چطور از بنر دوتایی جلوگیری شود؟ ریسک‌ها و تست‌ها چیست؟
- پیاده‌سازی (NR4) فقط بعد از تأیید مالک روی همان سند.

## NR5 ⛔ کانال v6 و `await` روی `playAlarm` (فقط اگر شواهد NR0 لازم بداند)
- فقط وقتی شروع شود که مالک بگوید «NR5 go». دو ایده‌ی پیشنهاد اولیه این‌جاست ولی **اثبات نشده‌اند**: ساخت کانال `…_silent_voice_v6` با `Importance.max` (در اندروید `MAX` عملاً با `HIGH` یکی است و کانال موجود هم `high` است)، و `await` روی `playAlarm` (پیام همان لحظه به native می‌رسد و ادامه‌ی پخش در native است). بدون شواهد (لاگ `service_log.txt` یک شب کامل) این دو را اجرا نکن.

### 🔶 CHECKPOINT-N
مالک: (۱) APK جدید روی Redmi، یک شب کامل با اپ بسته؛ (۲) خروجی `delivery_report.py` و `service_log.txt` را به Claude می‌دهد. بر اساس آن تصمیم NR3/NR5 گرفته می‌شود.

---

# گروه Q: آماده‌سازی انتشار (بخش برنامه‌نویس)

## REL12 ✅ منبع واحد هویت اپ + گزارش برند
- **فایل‌ها:** جدید `docs/RELEASE_IDENTITY.md` و `scripts/check_identity_text.py` (فقط گزارش؛ بدون تغییر در صفحات حقوقی).
- **کار:** `RELEASE_IDENTITY.md` جدولی از مقادیر نهایی با placeholder بسازد: نام اپ، `applicationId` (`com.faridamp.pricealarm`)، نام کاربری بات تلگرام، ایمیل پشتیبانی، دامنه‌ی صفحات حقوقی، لینک‌ها. اسکریپت در `docs/*.html`، `lib/` و `android/` رشته‌های قدیمی را گزارش دهد (`AlertG`، `24Alarm`، `@Profi_car_bot`، `com.example`) با شماره‌ی خط. حالت پیش‌فرض فقط هشدار است (exit 0) و با `--strict` ناموفق شود.
- **پذیرش:** اجرای اسکریپت فهرست قابل‌اتکا بدهد؛ هیچ فایل دیگری تغییر نکرده باشد.

## REL13 ✅🔒 پیکربندی امضای release (PR لازم: gradle)
- **فایل‌ها:** `android/app/build.gradle` (+ `docs/phase_reports/REL13.md`).
- **کار:** امضای release از `android/key.properties` خوانده شود. این فایل در `.gitignore` است و commit نمی‌شود. اگر فایل نبود، بیلد release با پیام روشن متوقف شود (نه با کلید debug امضا شود). `versionCode`/`versionName` از `pubspec.yaml`. بررسی R8/keep-rule برای Firebase طبق `docs/RELEASE_CHECKLIST.md` بخش ۴.
- **پذیرش:** `flutter build apk --debug` همچنان کار کند؛ با نبودن `key.properties` بیلد release پیام «keystore missing» بدهد؛ گزارش با دستور دقیق `flutter build appbundle --release --dart-define=API_KEY=000000` برای مالک. 👤 ساخت keystore و ثبت SHA-1 در Firebase کار مالک است.

## REL14 ✅ ممیزی Data Safety و حذف حساب (فقط‌خواندنی)
- **خروجی:** `docs/phase_reports/REL14.md`، بدون تغییر کد.
- **کار:** `docs/STORE_DATA_SAFETY.md`، `docs/delete_account.html`، `docs/PLAY_PERMISSIONS.md` را با کد واقعی مقایسه کن: مجوزهای `AndroidManifest.xml`، داده‌هایی که سرور واقعاً ذخیره می‌کند (`alerts_data.json`، `accounts.json`، `device_health.json`، journal، outbox)، و رفتار `DELETE /api/account`. هر ناسازگاری را با فایل و خط فهرست کن.

## REL16 ✅ طرح تست داخلی
- **خروجی:** `docs/INTERNAL_TEST_PLAN.md` (فقط docs).
- **کار:** برای ۳ تا ۵ آزمایشگر طی حدود ۲ هفته: سناریوها (بر پایه‌ی `docs/release_gate.md` به‌ویژه ۲.۵، ۲.۶ و ۲.۸)، جدول نتیجه برای هر گوشی (برند، اندروید، رام)، سناریوی شبانه با اپ بسته، ورود/خروج، حذف حساب، انتقال گوشی، محدودیت پلن‌ها، فرم گزارش خطا.

## REL15 ⛔👤 اعمال نام/بات/ایمیل نهایی در صفحات حقوقی
فقط وقتی مالک این‌ها را داد: نام نهایی اپ، بات تلگرام اختصاصی، ایمیل پشتیبانی نهایی. آن‌وقت `docs/privacy_policy.html`، `terms.html`، `delete_account.html` و `docs/STORE_DATA_SAFETY.md` به‌روز می‌شوند و `check_identity_text.py --strict` سبز می‌شود.

### 🔶 CHECKPOINT-Q
مالک: `check.ps1` و `check_server.sh` GREEN، و بررسی گزارش‌های REL12/REL14.

---

# گروه P: پس از انتشار (فقط ثبت؛ کدنویسی ⛔)

## REL17 ✅ سند بک‌لاگ پس از انتشار
- **خروجی:** `docs/POST_RELEASE_BACKLOG.md` (فقط سند) با اولویت و برآورد برای:
  1. تنظیم فرکانس بررسی به‌ازای هر بازار در Settings (جدا کردن cooldown از interval، سه سطح «اقتصادی/معمولی/سریع»، سقف سمت سرور بر پایه‌ی پلن، امکان override اختیاری هر آلارم)؛
  2. WebSocket کریپتو (پورت‌های ۸۴۴۳ و ۹۴۴۳ روی سرور بسته به نظر می‌رسد: `Errno 111`)؛
  3. شکاف‌های ویجت (برچسب بازار بسته، تغییر زبان، `BOOT_COMPLETED`)؛
  4. هشدار «شکستن صف» بورس؛
  5. ورود Apple و iOS؛ AC9 (خرید اشتراک)؛
  6. مرحله‌ی `delivery_health` در `check_server.sh`، و پشتیبان‌گیری رمزنگاری‌شده‌ی `accounts.json`.

---

# ترتیب اجرا

`REL5 → REL9b → REL10 → (REL8 ⛔)` → **CP-R1** → `NR0 → NR1 → NR2` → **CP-N** (شواهد؛ بعد NR3/NR5 ⛔ فقط با دستور مالک) → `REL12 → REL13 → REL14 → REL16` → **CP-Q** → `REL17` (REL15 ⛔ منتظر مالک).

# کار مالک (👤، نه برنامه‌نویس)

1. **پذیرش AC-FIX2 روی گوشی:** نصب بیلد جدید؛ شمارش `grep -c 'alerts/sync HTTP/1.1" 403' /home/aisocial/b/server.log` (مبنا: ۱۱۸۶) قبل و حدود ۱۵ دقیقه بعد از ورود، و بعد از خروج؛ عدد نباید بالا برود.
2. **شواهد شبانه** برای NR0/CP-N (بالا).
3. **تصمیم‌های هویتی:** نام نهایی اپ، بات تلگرام اختصاصی، ایمیل پشتیبانی نهایی.
4. **Release:** ساخت keystore، ثبت SHA-1 در Firebase (وگرنه ورود گوگل `DEVELOPER_ERROR` می‌دهد)، Client ID برای release.
5. **آپلود صفحات حقوقی** روی aegkala.com؛ تصمیم وکیل برای سقف مسئولیت و قانون حاکم.
6. **G1:** چرخش همه‌ی کلیدها (API key، `serviceAccountKey.json`، توکن بات‌ها، کلیدهای لورفته)، ورود SSH با کلید + `fail2ban`، branch protection روی `main`.
7. **پاکسازی سرور:** `rm -rf ~/venv_verify`، `rm ~/.trash/.git.zip`، فایل عجیب `": add widget smoke test\""` با `rm -i`، حذف برنچ‌های ریموت قدیمی، `who` برای IPهای ناشناس.
8. **تست داخلی** با ۳ تا ۵ نفر حدود ۲ هفته (بعد از REL16).
