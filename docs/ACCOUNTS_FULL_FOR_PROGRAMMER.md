# دستور کار برنامه‌نویس: حساب کاربری (AC1 تا AC7)

**قبل از شروع:** `git pull origin main`. این فایل شامل «طراحی تأییدشده» و «فازبندی دقیق» است.
**فازها را به ترتیب انجام بده و بعد از هر فاز گزارش بنویس.** از ترتیب جلو نیفت، و در دو CHECKPOINT متوقف شو و منتظر تأیید مالک بمان.
**فقط AC1 تا CHECKPOINT-S الان مجاز است.** بخش B (اپ) فقط بعد از تأیید مالک روی CHECKPOINT-S شروع می‌شود.
اگر چیزی مبهم بود یا به فایل خارج از لیست نیاز داشتی، حدس نزن؛ در `docs/phase_reports/QUESTIONS.md` بنویس.

---

# بخش ۱: طراحی تأییدشده

# ACCOUNTS_DESIGN — طراحی حساب کاربری (ساده و امن)

وضعیت: **تأییدشده توسط مالک** (۶ دسامبر ۲۰۲۶). پیاده‌سازی فقط طبق `docs/ACCOUNTS_PLAN.md`.
بر اساس کد واقعی `main` (0619d1f). نام نهایی اپ هنوز انتخاب نشده است؛ نام موقت: «ANI PriceAlert».

## ۰. تصمیم‌های مالک (قطعی)
1. ورود **اختیاری**: اپ بدون حساب هم کار می‌کند. در اولین ساخت آلارم، پیشنهاد «برای حفظ آلارم‌ها وارد شوید» (قابل رد کردن).
2. روش‌های ورود: **Google و Telegram** در نسخه‌ی اول. Apple فقط وقتی iOS (فاز H) شروع شد.
3. چند روش ورود می‌تواند به **یک حساب** وصل شود (اتصال صریح، بدون ادغام خودکار).
4. **قانون پلن‌ها:**
   - کاربر **مهمان** فقط محدود به پلن **Free** است.
   - برای هر قابلیت بالاتر از Free (Plus/Premium) و برای **خرید اشتراک**، **ورود به حساب الزامی** است.
   - کاربر واردشده بدون اشتراک هم Free است؛ با اشتراک فعال، سطح اشتراک را می‌گیرد.
   - مشترک‌ها (پولی) حتماً باید وارد شده باشند.

### فرض مهم (باید مالک تأیید کند)
قفل پلن‌ها هنوز با `ENFORCE_SUBSCRIPTION=false` خاموش است و خرید (AC9) هنوز ساخته نشده. اگر سقف Free (مثلاً ۳ آلارم) فعال شود ولی راه خرید نباشد، کاربر در بن‌بست می‌ماند. بنابراین:
- **ساختار** قانون بالا در این فازها پیاده می‌شود (`effectiveTier`، خطای «نیاز به ورود»)،
- ولی **اعمال سقف‌ها خاموش می‌ماند** (`ENFORCE_SUBSCRIPTION=false`) تا AC9 (خرید) آماده و تست شود.

## ۱. وضعیت فعلی امنیت (اصلاح‌شده)
- همه‌ی مسیرها فقط با **یک API key مشترک** محافظت می‌شوند (`app/security.py`). این کلید داخل اپ است و قابل استخراج.
- `GET /api/alerts/{user_id}` برای هر `user_id` غیر از `user_default` همه‌ی آلارم‌های آن را بدون اثبات هویت برمی‌گرداند (`app/routes/alerts.py:677`). تنها برای `user_default` تطابق توکن FCM لازم است.
- `POST /api/alerts/claim` مقدار `user_id` ادعایی را می‌پذیرد (`alerts.py:723`). مسیرهای `user/{user_id}/telegram` و `device/health/{user_id}` هم بر پایه‌ی `user_id` کار می‌کنند.
- **این حفره امروز وجود دارد اما «نهفته» است:** اپ منتشرشده شناسه‌ی غیرمهمان نمی‌فرستد (ورود گوگل عمداً غیرفعال، AUTH-OFF-1). خطر فعلی فقط برای شناسه‌های غیرمهمانی است که ممکن است قبلاً در `alerts_data.json` مانده باشد (مثلاً از تست‌ها). **با فعال شدن ورود، حفره واقعاً قابل سوءاستفاده می‌شود.**
- نتیجه: **اول سرور هویت را تأیید کند (AC1–AC4)، بعد اپ ورود را فعال کند (AC5–AC6).** ترتیب جابه‌جا نشود.

## ۲. اصل طراحی (ساده‌ترین ساختار درست)
- **حساب = شناسه‌ی تصادفی داخلی** `acct_<uuid4hex>`. ایمیل یا شناسه‌ی تلگرام هرگز شناسه‌ی حساب نیست.
- **هویت‌ها (identities):** `{provider, subject, email?, acct_id, linked_at}` با یکتایی `(provider, subject)`.
  - `google`: subject = `sub` توکن گوگل (ایمیل فقط نمایشی)
  - `telegram`: subject = شناسه‌ی عددی کاربر تلگرام
  - `apple` (بعداً): subject = `sub` اپل
- **نشست (session):** توکن تصادفی ۳۲ بایتی؛ فقط `sha256` ذخیره می‌شود؛ اعتبار ۱۸۰ روز با تمدید؛ قابل لغو. بدون JWT.
- **ذخیره‌سازی:** فایل JSON اتمی `accounts.json` با همان الگوی `app/storage_transfer.py` (temp + `os.replace`، قفل).
- **یک دستگاه فعال برای هر حساب** (چند دستگاه هم‌زمان: بعد از انتشار). ورود روی گوشی جدید = انتقال خودکار آلارم‌ها به توکن دستگاه جدید + علامت‌گذاری توکن قبلی در `transferred_tokens` (همان C1/C2/X1). گوشی قبلی 409 می‌گیرد و طبق X1 هویت تازه می‌گیرد.
- **مهمان‌ها بدون تغییر:** `user_default` + توکن FCM. کد انتقال برای مهمان‌ها می‌ماند.

## ۳. جریان‌ها
### ۳.۱ ورود با Google
1. اپ با `google_sign_in` یک `idToken` می‌گیرد.
2. `POST /api/auth/google {id_token, fcm_token}` → سرور با `google-auth` و `GOOGLE_CLIENT_ID` توکن را تأیید می‌کند (امضا، `aud`، `iss`، `exp`، `email_verified`).
3. اگر `(google, sub)` وجود دارد همان حساب، وگرنه حساب جدید.
4. پاسخ: `{session_token, acct_id, providers}` و ادعای آلارم‌های مهمان (۳.۴).

### ۳.۲ ورود با Telegram (بات موجود)
1. `POST /api/auth/telegram/start` → `nonce` (۱۰ دقیقه، یک‌بارمصرف) + `poll_secret` (فقط برای اپ) + لینک `https://t.me/<BOT>?start=login_<nonce>`.
2. کاربر لینک را باز می‌کند و در بات Start می‌زند.
3. بات `login_<nonce>` را می‌گیرد و `telegram_user_id` و `username` را روی nonce ثبت می‌کند (confirmed).
4. اپ `POST /api/auth/telegram/poll {nonce, poll_secret}`؛ وقتی confirmed بود هویت پیدا/ساخته و session داده می‌شود.
- شناسه‌ی تلگرام **هرگز** از اپ پذیرفته نمی‌شود؛ فقط از بات. بدون `poll_secret` کسی که لینک را ببیند نمی‌تواند وارد شود.

### ۳.۳ اتصال روش ورود دوم
- فقط با session معتبر: تنظیمات ← حساب ← افزودن روش ورود. اثبات روش دوم همان جریان بالاست، ولی هویت به **همان acct_id** وصل می‌شود.
- اگر هویت قبلاً به حساب دیگری وصل است: `409 already_linked` (ادغام خودکار نداریم).
- حذف آخرین روش ورود مجاز نیست.

### ۳.۴ ادعای آلارم‌های مهمان
- `POST /api/alerts/claim` فقط با session؛ `user_id` از session گرفته می‌شود نه از بدنه.
- فقط آلارم‌های `user_default` با **تطابق دقیق توکن FCM** (رفتار فعلی).
- ادغام با آلارم‌های موجود حساب بر پایه‌ی `id` آلارم، بدون حذف.

### ۳.۵ ورود روی گوشی جدید
- بعد از تأیید هویت، آلارم‌های حساب به `fcm_token` دستگاه جدید می‌روند و توکن قبلی در `transferred_tokens` ثبت می‌شود (منطق `storage_transfer` بدون تغییر).

### ۳.۶ خروج و حذف
- `POST /api/auth/logout`: session لغو می‌شود، دستگاه مهمان می‌شود، آلارم‌ها روی سرور می‌مانند.
- `DELETE /api/account` (session): حذف هویت‌ها، session‌ها، آلارم‌ها و پروفایل. الزام Google Play: دکمه‌ی داخل اپ + آدرس وب.

## ۴. بستن حفره‌ی فعلی (مهم‌ترین بخش)
- درخواست با `user_id` غیرمهمان باید session معتبر داشته باشد؛ `user_id` از session گرفته می‌شود و اگر مقدار ارسالی متفاوت بود → 403.
- مسیرها: `alerts.py` (GET/POST/sync/claim/DELETE)، `user.py` (telegram)، `devices.py` (health).
- هدر: `Authorization: Bearer <session_token>`.
- مهمان‌ها بدون تغییر.
- نرخ‌محدودیت روی `/api/auth/*` (۱۰ تلاش در دقیقه برای هر IP).
- شناسه‌های غیرمهمانی قدیمی داخل `alerts_data.json` (اگر باشند) قبل از AC4 بررسی و تصمیم‌گیری می‌شوند (حذف، یا انتقال به مهمان).

## ۵. اشتراک (بعداً، AC9)
- جدول `entitlements` به‌ازای `acct_id`: `{tier, source: bazaar|myket|play, token_hash, expires_at}`.
- خرید فقط برای کاربر واردشده؛ پیش از پرداخت ورود لازم است. بازیابی خرید روی گوشی جدید خودکار.

## ۶. تست‌های پذیرش امنیتی (CHECKPOINT-S بعد از AC4)
- بدون session نمی‌شود آلارم‌های یک حساب را خواند (GET با `user_id` حساب → 403).
- session حساب A نمی‌تواند حساب B را بخواند یا تغییر دهد.
- `claim` با `user_id` ادعایی و بدون session رد می‌شود.
- توکن گوگل منقضی، با `aud` یا `iss` اشتباه، یا بدون `email_verified` رد می‌شود.
- nonce تلگرام: replay، انقضا، بدون `poll_secret`، و شناسه‌ی جعلی از اپ رد می‌شوند.
- ورود روی گوشی جدید: آلارم‌ها منتقل، گوشی قبلی 409 و بعد از X1 مهمان؛ اعلان تکراری نداریم.
- حذف حساب همه‌چیز را پاک می‌کند و ورود دوباره حساب تازه می‌سازد.
- مهمان‌ها دقیقاً مثل قبل کار می‌کنند و ۷۱۵+ تست فعلی سبز می‌ماند.

## ۷. خارج از نسخه‌ی اول
چند دستگاه هم‌زمان، ادغام خودکار حساب‌ها، Apple، ورود با ایمیل/رمز، اشتراک (AC9).

## ۸. ریسک‌های باقی‌مانده (صادقانه)
- «بی‌نقص» تضمین‌شدنی نیست؛ طرح سطح حمله را کم می‌کند و تست‌های بخش ۶ آن را می‌سنجد.
- ذخیره‌ی JSON برای ده‌ها هزار حساب مناسب نیست؛ مهاجرت به SQLite بعد از رشد.
- ورود Google/Telegram در بعضی شبکه‌های ایران ممکن است بدون VPN مشکل داشته باشد؛ مهمان‌ماندن راه فرار است.


---

# بخش ۲: فازبندی اجرایی

# ACCOUNTS_PLAN — فازبندی دقیق حساب کاربری (برای برنامه‌نویس)

مرجع طراحی: `docs/ACCOUNTS_DESIGN.md` (تأییدشده). این فایل **دستور اجرایی** است.
ترتیب: AC1 → AC2a → AC2b → AC3a → AC3b → AC4a → AC4b → AC4c → **CHECKPOINT-S** → AC5a → AC5b → AC5c → AC5d → AC6a → AC6b → AC6c → AC6d → **CHECKPOINT-P** → AC7a → AC7b.
AC8 (Apple) و AC9 (اشتراک/خرید) **اجرا نشوند** مگر مالک صریحاً بگوید.

---

## قوانین کار (برای همه‌ی فازها)
1. **هر فاز یک کامیت جدا**، بدون squash، پیام `feat(ACn): ...` یا `test(ACn): ...`. چند فاز را در یک کامیت نریز.
2. **فایل‌های PR-gated** (اگر در فاز دست می‌خورند: برنچ جدا و PR، مستقیم روی main نه): `app/routes/alerts.py`، `app/models.py`، `app/storage.py`، `app/engine/checker.py`، `app/security.py`، `app/notifier/telegram.py`، `server.py`، `requirements.txt`، `pubspec.yaml`، `AndroidManifest.xml`. نام برنچ: `feat/acN-<شرح>`. merge فقط با دستور مالک.
3. **بازارها جدا بمانند:** به منطق قیمت/آلارم هیچ بازاری دست نزن.
4. **هیچ کار خارج از لیست فاز** (ویجت، نوتیفیکیشن، طراحی، و غیره) بدون اجازه‌ی صریح مالک ممنوع است. اگر ایده‌ای داری، در `docs/phase_reports/QUESTIONS.md` بنویس.
5. **خروجی واقعی تست** در گزارش بچسبان. ادعای «سبز می‌شود» پذیرفته نیست.
   - سرور: `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests` (مالک روی server360 اجرا می‌کند اگر محیط تو ندارد).
   - اپ: `check.ps1` (analyze + test) روی PC مالک.
6. **۱۰ زبان:** هر رشته‌ی جدید UI در هر ۱۰ فایل locale، و `localization_parity_test` سبز.
7. **اسرار:** هیچ کلید، توکن، رمز یا مقدار واقعی در کد، لاگ، گزارش یا کامیت نیاید. نام‌ها فقط از متغیرهای محیطی (`.env`) خوانده شوند. در لاگ‌ها توکن‌ها ماسک شوند (۳ کاراکتر آخر).
8. **امنیت:** مقایسه‌ی توکن‌ها با `hmac.compare_digest`؛ هیچ session یا توکن خام روی دیسک (فقط sha256)؛ پاسخ خطا بدون افشای وجود/عدم وجود حساب.
9. **گزارش هر فاز:** `docs/phase_reports/<ID>.md` با قالب: وضعیت، کامیت(ها)، فایل‌های تغییریافته، رفتار، تست‌های اجراشده (خروجی واقعی)، تصمیم‌های فنی، ریسک‌ها، «نیاز به تست دستی مالک». یک ردیف در `INDEX.md`.
10. **توقف:** اگر فاز به فایل یا تصمیمی خارج از لیست نیاز داشت، همان‌جا متوقف شو و در `QUESTIONS.md` بنویس؛ حدس نزن.
11. **مهمان‌ها نباید خراب شوند:** هر فاز باید تست‌های موجود (۷۱۵+ اپ، ۱۰۶۸+ سرور) را سبز نگه دارد.

---

## بخش A — سرور

### AC1 — ماژول حساب‌ها (فقط فایل جدید، بدون route)
**فایل‌ها:** `app/accounts.py` (جدید)، `tests/test_accounts_store.py` (جدید)، `docs/phase_reports/AC1.md`.
**هدف:** لایه‌ی ذخیره‌سازی حساب/هویت/session. بدون هیچ route و بدون دست زدن به فایل دیگر.
**مسیر ذخیره:** `<DATA_DIR>/accounts.json` (مثل `app/storage_transfer.py`: تابع `_data_dir`، نوشتن اتمی temp + `os.replace`، قفل `asyncio.Lock` برای حافظه و lock فایل مثل الگوی موجود). ساختار فایل:
```
{
  "version": 1,
  "accounts": { "<acct_id>": {"created_at": ts, "deleted": false} },
  "identities": { "<provider>:<subject>": {"acct_id": "...", "email": "...|null", "username": "...|null", "linked_at": ts} },
  "sessions": { "<sha256(token)>": {"acct_id": "...", "created_at": ts, "last_used": ts, "expires_at": ts, "fcm_hash": "...|null"} }
}
```
**توابع (همگی async مگر خوانده شود sync):**
- `new_account_id() -> "acct_" + uuid4().hex`
- `get_or_create_account_for_identity(provider, subject, email=None, username=None) -> (acct_id, created: bool)`
- `link_identity(acct_id, provider, subject, email=None, username=None)` → خطای `IdentityAlreadyLinked` اگر `(provider, subject)` به حساب دیگری وصل است؛ اگر به همین حساب است idempotent.
- `unlink_identity(acct_id, provider)` → `LastIdentityError` اگر آخرین روش است.
- `list_identities(acct_id)`
- `create_session(acct_id, fcm_token=None, ttl_days=180) -> raw_token` (۳۲ بایت `secrets.token_urlsafe`)؛ فقط sha256 ذخیره شود.
- `resolve_session(raw_token) -> acct_id | None` (مقایسه با هش؛ منقضی → None؛ تمدید `last_used` و `expires_at` حداکثر هر ۱ ساعت یک بار تا نوشتن‌های بی‌مورد نشود).
- `revoke_session(raw_token)`, `revoke_all_sessions(acct_id)`.
- `delete_account(acct_id)` → حذف هویت‌ها و session‌ها و علامت `deleted`.
- پاک‌سازی session‌های منقضی هنگام نوشتن (بدون thread جدا).
**ملاحظات:** همه‌ی رشته‌ها strip و provider فقط از `{"google","telegram","apple"}`؛ subject خالی رد شود؛ ایمیل lower-case؛ هیچ توکن خام در لاگ.
**تست‌ها (`tests/test_accounts_store.py`):** ساخت حساب و idempotency؛ دو هویت به یک حساب؛ تعارض `IdentityAlreadyLinked`؛ `LastIdentityError`؛ session معتبر/منقضی/لغوشده؛ فایل روی دیسک **هیچ توکن خام ندارد**؛ بازیابی بعد از بارگذاری دوباره؛ فایل خراب/خالی بدون کرش (شروع با داده‌ی خالی و `.bak`)؛ همزمانی (۲۰ `asyncio.gather` ساخت هویت یکسان → یک حساب).
**پذیرش:** `pytest -q tests/test_accounts_store.py` سبز و کل suite سبز. فایل جدید است، پس PR لازم نیست.

### AC2a — ورود با Google (route + تأیید توکن)
**فایل‌ها:** `app/routes/auth.py` (جدید)، `app/config.py` (افزودن `GOOGLE_CLIENT_IDS` از env، لیست جداشده با کاما)، `requirements.txt` (افزودن `google-auth>=2.0.0`)، ثبت router در `server.py` (۲ خط)، `tests/test_auth_google.py`. **PR لازم است** (`requirements.txt` و `server.py`).
**رفتار `POST /api/auth/google`** (وابستگی `API_DEP` باقی می‌ماند):
- بدنه: `{id_token: str, fcm_token: str|null}`.
- تأیید با `google.oauth2.id_token.verify_oauth2_token(id_token, google.auth.transport.requests.Request(), audience=None)` سپس بررسی دستی: `aud` عضو `GOOGLE_CLIENT_IDS`، `iss` یکی از `accounts.google.com` یا `https://accounts.google.com`، `exp`، و `email_verified == True`. اگر `GOOGLE_CLIENT_IDS` خالی است → ۵۰۳ با پیام «not configured» (هیچ‌وقت پیش‌فرض باز نشود).
- تماس شبکه‌ای گوگل **داخل threadpool** (`run_in_threadpool`) تا event loop مسدود نشود.
- `subject = claims["sub"]`، `email = claims.get("email")`.
- `get_or_create_account_for_identity("google", sub, email)` → `create_session(acct_id, fcm_token)`.
- پاسخ: `{session_token, acct_id, providers: ["google", ...], created: bool}`. `Cache-Control: no-store`.
- خطاها: ۴۰۱ با پیام یکسان `invalid_token` (بدون افشای علت)؛ ۴۲۹ نرخ‌محدودیت (۱۰ تلاش/دقیقه برای هر IP، ساده در حافظه).
**تست‌ها:** تأیید با mock (`monkeypatch` روی تابع تأیید): توکن معتبر → session؛ `aud` اشتباه، `iss` اشتباه، منقضی، `email_verified=False`، `GOOGLE_CLIENT_IDS` خالی → رد؛ دو ورود پشت‌سرهم یک `acct_id`؛ نرخ‌محدودیت.
**پذیرش:** سرور بالا می‌آید، pytest سبز، روی server360 با `pip install -r requirements.txt` نصب می‌شود (بنویس مالک چه کند).

### AC2b — session، خروج، اطلاعات حساب و حذف
**فایل‌ها:** `app/routes/auth.py` (ادامه)، `app/security.py` (افزودن وابستگی `require_session`؛ **PR**)، `tests/test_auth_session.py`.
- `require_session`: از هدر `Authorization: Bearer <token>` توکن را می‌خواند، `resolve_session` را صدا می‌زند؛ نامعتبر → ۴۰۱ `{"status":"session_invalid"}`؛ `acct_id` را برمی‌گرداند. یک `optional_session` هم بساز که بدون هدر `None` برمی‌گرداند (برای مسیرهای مهمان در AC4) و با هدر نامعتبر ۴۰۱.
- `POST /api/auth/logout` (session لازم): `revoke_session`.
- `GET /api/account` (session): `{acct_id, providers:[{provider, email_masked|username, linked_at}], created_at}`؛ ایمیل ماسک‌شده (`a***@gmail.com`).
- `DELETE /api/account` (session): ۱) حذف همه‌ی آلارم‌های آن `acct_id` از `ALERTS_DB` و ذخیره، ۲) حذف پروفایل (`USER_PROFILES_DB`)، ۳) `delete_account`، ۴) پاسخ `{status:"deleted"}`. بعد از آن session همان درخواست باطل است. (برای حذف آلارم‌ها از قفل و تابع ذخیره‌ی موجود `storage` استفاده کن؛ الگوی `app/routes/device_erase.py` را بخوان و همان قواعد deadlock را رعایت کن: ذخیره‌ی دیسک **بیرون** از قفل.)
**تست‌ها:** بدون هدر/هدر اشتباه/session منقضی → ۴۰۱؛ logout توکن را باطل می‌کند؛ حذف حساب همه‌چیز را پاک می‌کند و آلارم‌های حساب دیگر دست‌نخورده می‌مانند؛ GET ایمیل را ماسک می‌کند.
**پذیرش:** pytest سبز.

### AC3a — ورود با Telegram: ذخیره‌ی nonce و route
**فایل‌ها:** `app/accounts.py` (افزودن بخش nonce‌ها یا فایل کنار آن `app/auth_telegram_state.py` جدید)، `app/routes/auth.py`، `app/config.py` (`TELEGRAM_BOT_USERNAME` از env)، `tests/test_auth_telegram.py`.
- حافظه/فایل کوچک `telegram_login.json` (یا فقط در حافظه با TTL؛ پیشنهاد: حافظه + ذخیره‌ی اتمی، چون عمر ۱۰ دقیقه است): `{nonce: {poll_secret_hash, created_at, expires_at, state: "pending"|"confirmed"|"used", telegram_user_id, username}}`.
- `POST /api/auth/telegram/start` (`API_DEP`): `nonce = secrets.token_urlsafe(9)` (حروف/ارقام امن برای لینک)، `poll_secret = secrets.token_urlsafe(24)`؛ فقط sha256 `poll_secret` ذخیره شود. پاسخ: `{nonce, poll_secret, deep_link: f"https://t.me/{BOT}?start=login_{nonce}", expires_in: 600}`. اگر `TELEGRAM_BOT_USERNAME` تنظیم نیست → ۵۰۳.
- `POST /api/auth/telegram/poll {nonce, poll_secret}`: مقایسه‌ی امن هش؛ `pending` → `{status:"pending"}`؛ منقضی/ناموجود/اشتباه → ۴۰۱ `invalid`؛ `confirmed` → هویت (`telegram`, `telegram_user_id`) را `get_or_create`، session بساز، nonce را `used` کن (**یک‌بارمصرف**) و `{status:"ok", session_token, acct_id, providers}` بده.
- حداکثر ۲۰ `start` در دقیقه برای هر IP؛ حداکثر ۶۰ `poll` در دقیقه برای هر nonce.
**تست‌ها:** جریان کامل با تأیید دستی nonce (تابع داخلی `confirm_nonce(nonce, tg_user_id, username)`)؛ replay بعد از `used` رد؛ انقضا؛ `poll_secret` اشتباه؛ nonce ناموجود؛ شناسه‌ی تلگرام از بدنه‌ی `poll` **نادیده گرفته شود** (ارسال `telegram_user_id` جعلی اثری ندارد).
**پذیرش:** pytest سبز.

### AC3b — هندلر بات برای `/start login_<nonce>`
**فایل‌ها:** `app/notifier/telegram.py` (**PR**؛ فقط افزودن یک شاخه در حلقه‌ی polling `telegram_bot_polling_loop` و یک تابع کمکی)، `tests/test_telegram_login_handler.py`.
- قبل از شروع، حلقه‌ی polling و هندلر `/start` و `/id` فعلی را بخوان؛ رفتار فعلی (منوی دکمه‌ها و «Get Telegram ID») **نباید تغییر کند**.
- اگر پیام متن `/start login_<nonce>` (دقیقاً این الگو، nonce فقط حروف/ارقام/`-`/`_`) باشد: شناسه‌ی `from.id` و `from.username` را به `confirm_nonce` بده. فقط چت خصوصی (`chat.type == "private"`) پذیرفته شود.
- پاسخ بات به کاربر (۲ زبان فارسی/انگلیسی ساده): «ورود تأیید شد؛ به اپ برگردید.» و اگر nonce نامعتبر/منقضی بود: «لینک ورود منقضی شده است؛ از اپ دوباره بزنید.»
- هیچ اطلاعات اضافی نفرست.
**تست‌ها:** با شبیه‌ساز update: nonce معتبر → confirmed؛ گروه/کانال رد؛ nonce نامعتبر پیام خطا؛ `/start` ساده و `/id` همچنان کار می‌کنند.
**پذیرش:** pytest سبز و `[Telegram Bot]` در لاگ بدون خطا.

### AC4a — session اجباری برای `user_id` غیرمهمان (alerts.py)
**فایل‌ها:** `app/routes/alerts.py` (**PR، حساس‌ترین**)، `tests/test_alerts_session_guard.py`، `docs/phase_reports/AC4a.md`.
**قاعده‌ی کلی (در یک تابع کمکی واحد `resolve_owner(user_id_param, session_acct, fcm_token)`):**
- اگر `user_id` مهمان است (`user_default`/خالی): رفتار فعلی بدون تغییر (تطابق FCM token).
- اگر `user_id` غیرمهمان است و session **نیست** → ۴۰۳ `{"status":"auth_required"}`.
- اگر session هست: `user_id` مؤثر همیشه `acct_id` است. اگر `user_id` ارسالی برابر نیست → ۴۰۳.
**مسیرها:** `POST /api/alerts`، `POST /api/alerts/sync`، `DELETE /api/alerts`، `GET /api/alerts/{user_id}`، `DELETE /api/alerts/{alert_id}` (مالکیت آلارم بررسی شود: آلارم باید به همان `acct_id` یا مهمان با FCM مطابق تعلق داشته باشد).
- حالت «mirror» sync فقط روی آلارم‌های همان مالک اثر کند.
- **تنظیم کنترل‌شده:** متغیر `AUTH_ENFORCE` (پیش‌فرض `1`)؛ مقدار `0` فقط برای rollback اضطراری (لاگ هشدار).
- پاک‌سازی داده‌ی قدیمی: قبل از شروع، اسکریپت فقط‌خواندنی `scripts/audit_user_ids.py` (جدید) که **تعداد** آلارم‌ها به تفکیک `user_default` و ماسک‌شده‌ی بقیه را چاپ می‌کند (بدون چاپ ایمیل کامل). نتیجه در گزارش (ماسک‌شده) بیاید و مالک تصمیم می‌گیرد. هیچ داده‌ای را خودت حذف نکن.
**تست‌ها (`tests/test_alerts_session_guard.py`):** مهمان بدون تغییر؛ `user_id` غیرمهمان بدون session → ۴۰۳؛ با session درست OK؛ با session حساب A و `user_id` حساب B → ۴۰۳؛ session منقضی → ۴۰۱؛ حذف آلارم حساب دیگر → ۴۰۳/۴۰۴؛ sync mirror حساب A هیچ آلارم حساب B را حذف نمی‌کند؛ `AUTH_ENFORCE=0` رفتار قدیمی.
**پذیرش:** کل suite سبز (به‌ویژه تست‌های transfer و sync قبلی).

### AC4b — claim امن و ورود روی گوشی جدید
**فایل‌ها:** `app/routes/alerts.py` (`/alerts/claim`)، `app/routes/auth.py`، `app/storage_transfer.py` (فقط اگر لازم؛ ترجیحاً استفاده بدون تغییر)، `tests/test_account_claim_rebind.py`. **PR.**
- `POST /api/alerts/claim` فقط با session؛ `user_id` از session؛ بدنه فقط `fcm_token`. منطق فعلی (تطابق دقیق توکن، `existing_target_ids`، dedupe) را حفظ کن.
- **ورود روی دستگاه جدید** (هنگام `AC2a`/`AC3a` که `fcm_token` می‌آید): اگر حساب از قبل آلارم‌هایی با `fcm_token` دیگری دارد → همه‌ی آن آلارم‌ها به `fcm_token` جدید منتقل شوند و توکن‌های قبلی با تابع موجود `storage_transfer` (همان علامت‌گذاری `new_hash` مثل `app/routes/transfer.py:redeem`) در `transferred_tokens` ثبت شوند. ضد ping-pong بدون تغییر.
- منطق مشترک را در یک تابع واحد `rebind_account_alerts(acct_id, new_fcm_token)` بگذار و از `redeem` هم نه؛ **`transfer.py` را تغییر نده**.
- اگر `fcm_token` جدید همان توکن فعلی است: بدون عملیات (idempotent).
**تست‌ها:** claim بدون session رد؛ claim با FCM اشتباه چیزی منتقل نمی‌کند؛ ورود روی دستگاه جدید آلارم‌ها را منتقل و توکن قدیمی را `transferred` می‌کند (sync با توکن قدیمی → ۴۰۹)؛ ورود دوباره روی دستگاه قدیمی آلارم‌ها را برمی‌گرداند و ping-pong نمی‌سازد؛ نوتیفیکیشن تکراری برای یک آلارم نیست (فقط به توکن فعلی می‌رود).

### AC4c — محافظت telegram/devices و نرخ‌محدودیت
**فایل‌ها:** `app/routes/user.py`، `app/routes/devices.py`، `tests/test_user_device_session_guard.py`. **PR.**
- `GET/POST /api/user/{user_id}/telegram` و `GET /api/device/health/{user_id}` و `POST /api/device/heartbeat`: برای `user_id` غیرمهمان همان قاعده‌ی AC4a (`resolve_owner`).
- مسیرهای مهمان دست‌نخورده.
**تست‌ها:** مثل AC4a برای این مسیرها.

### CHECKPOINT-S (امنیت) — توقف و گزارش
- مالک `pytest` کامل روی server360 را اجرا می‌کند و گزارش `docs/phase_reports/CHECKPOINT_S.md` را (توسط تو) با خروجی‌ها پر می‌کنی.
- مالک با `curl` و فقط API key تلاش می‌کند آلارم‌های یک حساب را بخواند؛ نتیجه باید ۴۰۳ باشد (دستورها را من/مالک می‌نویسیم).
- بعد از تأیید مالک، شروع بخش B.

---

## بخش B — اپ (فقط بعد از CHECKPOINT-S)

### AC5a — AuthService و ذخیره‌ی session
**فایل‌ها:** `lib/core/services/auth_service.dart` (جدید)، `lib/core/services/google_auth_service.dart` (فقط حذف stub AUTH-OFF-1 یا تبدیل به wrapper؛ بدون حذف API که جای دیگر استفاده می‌شود)، `pubspec.yaml` (**PR**؛ افزودن `flutter_secure_storage`)، `test/auth_service_test.dart`.
- `AuthService`: `ValueNotifier<AuthState> state` با `guest | signedIn(acctId, providers)`؛ `Future<void> init()` (خواندن session از secure storage)؛ `String? get sessionToken`؛ `Future<void> setSession(token, acctId, providers)`؛ `Future<void> clear()`.
- ذخیره‌ی `session_token` **فقط در secure storage** (نه `settings.json` و نه SharedPreferences)؛ `acct_id` و ایمیل ماسک را می‌توان در settings نگه داشت.
- هنوز UI و شبکه ندارد.
- `AppSettings.userEmail` را در این فاز حذف نکن؛ فقط وقتی `signedIn` است مقدار نمایشی بگذار (بدون تغییر منطق heartbeat فعلی).
**تست‌ها:** `init` بدون session = guest؛ `setSession` و `clear`؛ بازیابی بعد از راه‌اندازی دوباره؛ در تست از fake storage استفاده کن.

### AC5b — هدر Authorization و مدیریت ۴۰۱
**فایل‌ها:** `lib/core/services/server_alert_service.dart` (فقط افزودن هدر و مدیریت ۴۰۱/۴۰۳)، `test/server_alert_auth_header_test.dart`.
- همه‌ی درخواست‌های `ServerAlertService` اگر `AuthService.sessionToken` دارند، هدر `Authorization: Bearer ...` بفرستند. بدون session (مهمان) هیچ هدری و رفتار فعلی.
- پاسخ ۴۰۱ `session_invalid`: `AuthService.clear()` → دستگاه مهمان؛ یک `ValueNotifier` برای نمایش پیام «نشست شما منقضی شد» (استفاده از الگوی `transferredNoticePending`).
- پاسخ ۴۰۳ `auth_required` برای کاربر مهمان نباید رخ دهد؛ اگر رخ داد، لاگ کن و رفتار مهمان.
- **بدون تغییر در منطق 409 transferred / X1.**
**تست‌ها:** مهمان بدون هدر؛ واردشده با هدر؛ ۴۰۱ مهمان می‌کند و آلارم‌های محلی پاک نمی‌شوند.

### AC5c — ورود با Google در اپ
**فایل‌ها:** `lib/core/services/auth_service.dart`، `lib/core/config/` (ثابت `googleServerClientId` از `--dart-define=GOOGLE_SERVER_CLIENT_ID`، پیش‌فرض خالی)، `pubspec.yaml` (**PR**؛ `google_sign_in`)، `android/app/build.gradle` (فقط اگر لازم؛ **PR** و بدون تغییر `applicationId`)، `test/auth_google_flow_test.dart`.
- `Future<AuthResult> signInWithGoogle()`: `google_sign_in` با `serverClientId` → `idToken` → `POST /api/auth/google` با `fcm_token` فعلی (`FCMNotificationService.getFCMToken()`) → `setSession`.
- اگر `googleServerClientId` خالی است: دکمه‌ی گوگل **پنهان** باشد (نه کرش)، تا زمانی که مالک مقدار را بدهد.
- خطاها (لغو کاربر، شبکه، `invalid_token`) با پیام کوتاه و بدون crash.
- در تست از fake برای `google_sign_in` و HTTP استفاده کن.
- نکته: Google Sign-In روی اندروید به SHA-1 کیستور و `applicationId` نهایی وابسته است؛ تا مالک اسم و کیستور را نهایی نکرده، فقط کد و تست (با fake) ساخته شود و **تست واقعی انجام نشود**.

### AC5d — ورود با Telegram در اپ
**فایل‌ها:** `lib/core/services/auth_service.dart`، `pubspec.yaml` (**PR** اگر `url_launcher` نیست)، `test/auth_telegram_flow_test.dart`.
- `signInWithTelegram()`: `POST /api/auth/telegram/start` → باز کردن `deep_link` با `url_launcher` (`LaunchMode.externalApplication`) → poll هر ۲ ثانیه تا ۱۰ دقیقه (با `Timer`، قابل لغو) → `setSession`.
- اگر کاربر به اپ برگشت و هنوز `pending` است: دکمه‌ی «بررسی دوباره».
- timeout و لغو کاربر بدون کرش؛ `poll_secret` فقط در حافظه (نه دیسک).
**تست‌ها:** با fake HTTP: pending→ok، انقضا، لغو، ۴۰۱.

### AC6a — برگه‌ی ورود هنگام اولین آلارم (قابل رد)
**فایل‌ها:** `lib/features/watchlist/pages/create_alert_flow.dart` (فقط یک نقطه‌ی فراخوانی کوچک)، `lib/features/auth/widgets/sign_in_sheet.dart` (جدید)، فایل‌های ۱۰ زبان، `test/sign_in_sheet_test.dart`.
- هنگام **اولین** ساخت آلارم (و فقط اگر کاربر مهمان است و قبلاً رد نکرده)، `showModalBottomSheet` با متن «برای حفظ آلارم‌ها و استفاده روی چند گوشی وارد شوید» و دکمه‌های Google، Telegram و «فعلاً نه».
- «فعلاً نه» انتخاب را در settings ذخیره می‌کند تا دوباره مزاحم نشود (یک بار دیگر بعد از ۷ روز یا هنگام ساخت آلارم سوم مجاز است؛ ثابت‌ها در یک جا).
- ساخت آلارم هرگز به ورود وابسته **نیست**.
**تست‌ها:** نمایش فقط برای مهمان و فقط بار اول؛ رد کردن ذخیره می‌شود؛ واردشده هرگز نمی‌بیند؛ ساخت آلارم بعد از رد بدون مانع.

### AC6b — صفحه‌ی «حساب» در تنظیمات
**فایل‌ها:** `lib/features/settings/pages/subpages/account_page.dart` (جدید)، `lib/features/settings/pages/settings_page.dart` (یک ردیف)، ۱۰ زبان، `test/account_page_test.dart`.
- مهمان: توضیح کوتاه + دکمه‌های ورود (Google/Telegram) + لینک «انتقال با کد» (صفحه‌ی موجود).
- واردشده: لیست روش‌های متصل (ایمیل ماسک/نام کاربری تلگرام)، «افزودن روش ورود دیگر» (جریان ۳.۳؛ endpoint اتصال همان `/api/auth/google` و `/api/auth/telegram/*` با session است — **اگر سرور هنوز مسیر اتصال ندارد، AC2a/AC3a را با حالت link (وجود هدر Authorization = اتصال به حساب جاری) تکمیل کن؛ این نیاز را در QUESTIONS.md بنویس**)، «خروج» (`/api/auth/logout` + `clear`)، «حذف حساب» (دیالوگ تأیید دو مرحله‌ای + `DELETE /api/account` + پاک‌سازی محلی مثل D2).
- خطای `already_linked` با پیام روشن.
- حذف آخرین روش ورود غیرفعال.
**تست‌ها:** هر حالت UI؛ خروج مهمان می‌کند؛ حذف حساب داده‌ی محلی را پاک و مهمان می‌کند.

### AC6c — قانون پلن‌ها (ساختار، بدون اعمال سقف)
**فایل‌ها:** `lib/features/subscription/services/subscription_policy.dart` (افزودن، نه بازنویسی)، `test/subscription_policy_account_test.dart`.
- افزودن `effectiveTier(AuthState, SubscriptionTier? purchasedTier)`: مهمان → `free`؛ واردشده بدون اشتراک → `free`؛ با اشتراک فعال → آن سطح.
- افزودن نتیجه‌ی جدید در `PlanGateDecision.deny`: دلیل `requiresLogin` (وقتی قابلیت بالاتر از Free است و کاربر مهمان است) **قبل** از «نیاز به ارتقا».
- مسیر خرید اشتراک: اگر مهمان است، به برگه‌ی ورود هدایت شود (فقط منطق/تابع؛ UI اشتراک همچنان مخفی است).
- **`kSubscriptionPaywallEnforced` تغییر نکند و پیش‌فرض `false` بماند؛ هیچ سقفی در نسخه‌ی اول اعمال نشود.** تست‌ها با `enforceOverride: true` اجرا شوند.
- UI اشتراک و ردیف «اشتراک و پلن‌ها» **مخفی** (A4) بماند.
**تست‌ها:** ماتریس: مهمان/واردشده × free/plus/premium × قابلیت‌های `PlanFeatureGate`؛ مهمان+قابلیت بالاتر → `requiresLogin`؛ با `enforce=false` همه چیز مجاز.

### AC6d — پیام‌ها و ادعای آلارم مهمان هنگام ورود
**فایل‌ها:** `lib/core/services/auth_service.dart`، `lib/core/services/server_alert_service.dart` (فراخوانی claim و بازخوانی)، `lib/app/navigation/app_shell.dart` (فقط پیام)، ۱۰ زبان، `test/auth_login_claim_test.dart`.
- بعد از `setSession`: ۱) `POST /api/alerts/claim` با `fcm_token`، ۲) `restoreUserAlertsFromCloud` و بارگذاری دوباره‌ی repository، ۳) پیام «N آلارم به حساب شما اضافه شد» (SnackBar).
- ورود روی گوشی جدید: آلارم‌های حساب نمایش داده شوند؛ گوشی قبلی (طبق X1) بعد از 409 مهمان می‌شود و اگر کاربر آن‌جا دوباره وارد شود آلارم‌ها برمی‌گردند.
- **R2 را رعایت کن:** اگر `sync_pending.flag` هست، نسخه‌ی محلی جدیدتر بازنویسی نشود.
**تست‌ها:** ورود مهمان با ۲ آلارم محلی → هر دو به حساب منتقل؛ ورود با حسابی که آلارم دارد → ادغام بدون حذف؛ بدون اعلان تکراری.

### CHECKPOINT-P (گوشی) — توقف و گزارش
مالک تست دو گوشی را اجرا می‌کند: ورود Telegram روی گوشی A، ساخت آلارم، ورود با همان حساب روی B (آلارم‌ها منتقل، A مهمان)، افزودن Google به همان حساب، خروج، حذف حساب. نتایج در `CHECKPOINT_P.md`.

---

## بخش C — حقوقی و فروشگاه

### AC7a — متن privacy policy و شرایط استفاده (فقط مستندات)
**فایل‌ها:** `docs/privacy_policy.html` و `docs/terms.html` (صفحه‌های ساده، فارسی + انگلیسی در یک صفحه، بدون اسکریپت خارجی) و `docs/STORE_DATA_SAFETY.md` (به‌روزرسانی). متن را من (دستیار) می‌نویسم و برنامه‌نویس فقط در این فایل‌ها قرار می‌دهد؛ اگر متن نیامده بود، متوقف شو و در QUESTIONS بنویس.
- داده‌های جدید: ایمیل (Google)، شناسه و نام کاربری تلگرام، `acct_id`، session‌ها (هش)، آلارم‌ها، توکن FCM.
- حذف حساب: داخل اپ و درخواست ایمیلی.

### AC7b — صفحه‌ی حذف حساب و اتصال آدرس‌ها
**فایل‌ها:** `docs/delete_account.html`، ثابت‌های config (`privacyPolicyUrl`، `termsUrl`، `supportEmail`، `deleteAccountUrl`)، ردیف‌های «درباره» (D1)، `test/about_links_test.dart`.
- مقادیر واقعی آدرس‌ها را **مالک** می‌دهد (روی `aegkala.com`). تا آن موقع خالی بماند و ردیف‌ها پنهان باشند.
- `supportEmail`: `mehran.aminpoor@gmail.com`.

---

## وضعیت‌های لازم از مالک (قبل از AC5c)
1. نام نهایی اپ و `applicationId` و کیستور release (SHA-1 برای Google Sign-In).
2. OAuth client (Web + Android) در Google/Firebase؛ مقدار `GOOGLE_CLIENT_IDS` سرور و `GOOGLE_SERVER_CLIENT_ID` اپ.
3. نام کاربری بات تلگرام برای `TELEGRAM_BOT_USERNAME`.
4. آدرس‌های privacy/terms/delete روی `aegkala.com`.

## خارج از دامنه
AC8 (Apple) و AC9 (اشتراک/خرید/entitlement) تا اجازه‌ی صریح مالک اجرا نمی‌شوند. چند دستگاه هم‌زمان، ادغام خودکار حساب‌ها، ورود با ایمیل/رمز: اجرا نشوند.
