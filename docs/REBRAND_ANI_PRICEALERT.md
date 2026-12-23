# Rebrand → ANI PriceAlert (REL15a–d) — مشخصات برای برنامه‌نویس

> تصمیم مالک (۲۰۲۶-۱۲-۲۳): نام نهایی اپ **ANI PriceAlert**، applicationId جدید **com.faridamp.anipricealert**، بات تلگرام **@ANIPriceAlert_bot**.
> اپ هنوز منتشر نشده؛ نصب‌های قبلی پاک می‌شوند، پس **هیچ مهاجرت یا سازگاری با نام قدیم لازم نیست**.
> هدف: نام قدیم در **هیچ جای کد، متن، راهنما، صفحه‌ی حقوقی و تست** باقی نماند (به‌جز استثناهای زیر).

## هویت نهایی

| مورد | مقدار نهایی |
|---|---|
| نام نمایشی | `ANI PriceAlert` |
| applicationId | `com.faridamp.anipricealert` |
| بات تلگرام | `@ANIPriceAlert_bot` (username بدون @: `ANIPriceAlert_bot`) |
| لینک بات | `https://t.me/ANIPriceAlert_bot` و `tg://resolve?domain=ANIPriceAlert_bot` |
| پیشوند SKU (تصمیم پیش‌فرض: تغییر کند، چون هنوز در پیشخان ساخته نشده‌اند) | `anipricealert_plus_monthly`، `anipricealert_plus_yearly`، `anipricealert_premium_monthly`، `anipricealert_premium_yearly` |
| namespace/package کاتلین و نام پکیج Dart | فقط در فاز REL15d (داخلی، پرخطر) |

## رشته‌های ممنوع (بعد از پایان همه‌ی فازها باید صفر باشند)

`BitcoinChecker`، `Bitcoin Checker`، `bitcoin_checker`، `AlertG`، `alertg` (جز دامنه‌ی سرور، پایین)، `24Alarm`، `SignalAlert`، `signalalert`، `Alert1`، `Alarmer` (نام کلاس‌های ویجت)، `pricealarm`، `Profi_car_bot`، `aegkalair`، `aegkalair_bot`

### استثناهای مجاز (دست نزن)
- `docs/phase_reports/*` و تاریخچه‌ی git (سابقه).
- دامنه‌ی هاست سرور `aisocialfeed.com` (نام سرویس/هاست است، نه نام اپ؛ تصمیم جدا با مالک).
- مقادیر واقعی `.env`/`google-services.json` روی دستگاه (commit نمی‌شوند).
- این سند.

## قوانین ثابت برای همه‌ی فازها
- یک فاز در هر زمان؛ هر فاز با گزارش `docs/phase_reports/REL15x.md`.
- فایل‌های PR-gated (`build.gradle`، `AndroidManifest.xml`، `pubspec.yaml`، `server.py`، `app/notifier/telegram.py`، `app/config.py`، `app/models.py`، `app/security.py`) فقط با PR/patch، نه مستقیم روی main.
- هیچ secret، توکن بات، `google-services.json`، `.jks` یا `key.properties` commit نشود.
- هر متن کاربرپسند فقط از فایل‌های localization (۱۰ زبان، پاریتی کامل). متن hardcode نکن.
- `check.ps1` و (برای تغییرات سرور) `scripts/check_server.sh` باید GREEN بماند.
- پیش‌نیاز: REL13 (امضا) باید قبلاً merge شده باشد تا روی `build.gradle` برخورد پیش نیاید.

## REL15a — هویت هسته + اسکنر
1. `scripts/check_brand.ps1` (فقط‌خواندنی): هر رشته‌ی ممنوع را در کل مخزن (به‌جز استثناها، `build/`، `.dart_tool/`، `.git/`) بشمارد و جدول «رشته × تعداد فایل × تعداد خط» بدهد؛ پارامتر `-Fail` در صورت وجود هر مورد با کد خطا خارج شود. خروجی پایه‌ی قبل از تغییر را در گزارش ثبت کن. هنوز در `check.ps1` وصل نشود.
2. `applicationId` → `com.faridamp.anipricealert` در `android/app/build.gradle`.
3. همه‌ی مقادیر پیش‌فرض و ارجاع‌های package id: `lib/core/config.dart`، `lib/core/services/app_update_service.dart`، `app/config.py`، `app/billing_cafebazaar.py` (`DEFAULT_PACKAGE_NAME`)، `.env.example`، لینک‌های `bazaar://`، `myket://`، `market://` و `cafebazaar.ir/app/...`.
4. نام نمایشی: `android:label` در `AndroidManifest.xml` و `app_name` در `res/values/strings.xml`، و همه‌ی برچسب‌های ویجت (`strings.xml`) به نام جدید.
5. SKU ها: پیشوند `alertg_` → `anipricealert_` در کلاینت (`billing_adapter.dart`)، سرور (`SKU_CATALOG`)، تست‌ها و `docs/CAFEBAZAAR_BILLING_DESIGN.md`.
6. تست‌های وابسته (`test/app_update_and_share_test.dart`، `tests/test_app_version_endpoint.py`، `tests/test_billing_cafebazaar.py`) به مقادیر جدید.
7. `docs/APP_IDENTITY.md`: مقادیر فعلی به‌روز، ستون «نهایی» پر شود.

قبول: `check_identity.ps1` بدون diff، `check.ps1` GREEN، pytest سرور GREEN، `check_brand.ps1` برای `pricealarm` صفر.

## REL15b — تلگرام
1. همه‌ی ارجاع‌ها به `@Profi_car_bot` و `@aegkalair_bot` (حدود ۱۴ فایل: صفحات تنظیمات و اتصال تلگرام، کارت‌های رویداد/هشدار، تاریخچه، `app_settings.dart`، `server_status_button.dart`، `app_lifecycle_helper.dart`، `src/App.tsx`، `src/i18n/loginTelegram.ts`، تست‌ها) → `ANIPriceAlert_bot`. نام کاربری بات را در **یک ثابت واحد** (مثلاً در `config.dart`) نگه دار و بقیه از آن بخوانند.
2. سرور: اگر نام کاربری بات جایی در پیام‌ها یا لینک‌ها هست، از متغیر محیطی (`TELEGRAM_BOT_USERNAME`) بخواند، با پیش‌فرض `ANIPriceAlert_bot`. توکن بات فقط از `.env`.
3. متن‌های راهنمای اتصال تلگرام در ۱۰ زبان با نام جدید.
4. `src/` (اگر وب‌پنل یا صفحه‌ی ورود است) بررسی و گزارش شود چیست؛ بدون اطلاع مالک حذف نشود.
5. `docs/privacy_policy.html`، `docs/STORE_DATA_SAFETY.md`: نام بات.

قبول: دکمه‌ی اتصال تلگرام لینک `t.me/ANIPriceAlert_bot` را باز می‌کند (تست واحد روی سازنده‌ی لینک)، `check_brand.ps1` برای دو رشته‌ی بات صفر، چک‌ها GREEN.

## REL15c — همه‌ی متن‌های دیدنی (UI، راهنما، حقوقی، استور)
1. فایل‌های `lib/core/localization/locales/*.dart` (۱۰ زبان): هر «AlertG/SignalAlert/24Alarm/BitcoinChecker» → «ANI PriceAlert». متن‌هایی که در آن‌ها نام بخشی از جمله است (راهنما، آموزش اولیه، صفحه‌ی درباره، اشتراک، اعلان‌ها، پیام‌های خطا، متن اشتراک‌گذاری کارت) در همه‌ی زبان‌ها صحیح و روان باشد (نه جایگزینی کورکورانه).
2. نام کانال‌های اعلان، عنوان نوتیفیکیشن سرویس پیش‌زمینه، متن اعلان‌های سیستمی، عنوان ویجت‌ها و پیام TTS.
3. `docs/privacy_policy.html`، `docs/terms.html`، `docs/delete_account.html`، `docs/STORE_DATA_SAFETY.md` و هر سند دیگر «کاربرمحور».
4. فایل کپی متن استور: `docs/STORE_LISTING.md` اگر موجود است.
5. جستجوی دستی برای تصاویر، آیکون و splash که نام قدیم را دارند؛ فقط گزارش شود (تصویر جایگزین را مالک می‌دهد).

قبول: `check_brand.ps1` برای `AlertG`، `SignalAlert`، `24Alarm`، `BitcoinChecker`، `Bitcoin Checker` در کد/متن صفر، پاریتی زبان‌ها GREEN.

## REL15d — شناسه‌های داخلی (پرخطر، آخر از همه)
1. namespace و پکیج کاتلین `com.example.bitcoin_checker` → `com.faridamp.anipricealert` (جابه‌جایی پوشه‌ی `kotlin/...`، تغییر `package`، رشته‌های action/channel مثل `com.example.bitcoin_checker.ACTION_*`، کلاس‌های `Alarmer*` → نام جدید با پیشوند `AniPriceAlert` یا معادل).
2. نام پکیج Dart `bitcoin_checker` → `anipricealert` در `pubspec.yaml` و همه‌ی importهای `package:bitcoin_checker/...` (حدود ۱۲۹ فایل؛ با اسکریپت خودکار + `flutter analyze`).
3. نام لاگرهای سرور (`signalalert.*`) و ثابت‌های داخلی.
4. فقط بعد از پذیرش REL15a–c. بعد از این فاز، **تست دستی روی گوشی لازم است**: ویجت‌ها (همه‌ی نوع‌ها)، اعلان در حالت قفل، سرویس پیش‌زمینه، ورود Google، اتصال تلگرام.

قبول: `check_brand.ps1 -Fail` صفر و به `check.ps1` وصل شود.

## کارهای مالک (به‌موازات)
- Firebase: افزودن اپ اندروید جدید `com.faridamp.anipricealert` در پروژه‌ی همان، ثبت SHA-1 دیباگ و release، دانلود `google-services.json` جدید (محلی، commit نشود).
- BotFather: نام، توضیح، دستورات؛ توکن فقط در `.env` سرور.
- پیشخان کافه‌بازار: ثبت اپ با پکیج جدید و ۴ SKU با پیشوند جدید.
- آیکون و تصاویر استور با نام جدید.
