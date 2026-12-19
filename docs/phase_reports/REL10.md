# گزارش فاز REL10 — ناپایداری `test_ws_stale_cleanup`

- **وضعیت:** OBSERVE (علت بازتولید نشد؛ هیچ تغییری در `tests/` یا `app/` اعمال نشد)
- **مبنا:** commit `b108dbf` روی `server360`
- **مسئله:** `tests/test_ws_stale_cleanup.py::TestStaleCleanup::test_fresh_socket_not_disconnected` در اجرای کامل گاهی `ERROR` (نه FAILED) می‌داد و با `--lf` سبز می‌شد.

## نتایج واقعی (گزارش برنامه‌نویس، روی `server360`)
- خطای ERROR بازتولید نشد و در `/tmp/alertg_check_server_test.log` هیچ traceback ای نبود.
- `tests/test_ws_stale_cleanup.py`: ۲۰ از ۲۰ اجرا PASS (۰٫۱۶ تا ۰٫۴۵ ثانیه).
- `bash scripts/check_server.sh --skip-pull`: `1127 passed, 1 skipped, 8 warnings, 48 subtests passed in 197.58s` ← `RESULT : GREEN`، بدون `[WARN] flaky`.

## نتیجه‌گیری و ریسک باقی‌مانده
- طبق قاعده‌ی «حدس نزن» هیچ تغییر حدسی اعمال نشد.
- مسیر مشکوک در کد: وابستگی `tests/conftest.py:93-95` (`shutil.copy2`) به `catalog.json` **زنده‌ی** سرور. یک `FileNotFoundError` مشابه قبلاً در همین نقطه دیده شده بود. فرضیه‌ی پیشنهادی (اثبات‌نشده): تغییر هم‌زمان فایل زنده یا حذف پوشه‌ی موقت توسط اجرای هم‌زمان دیگر.
- اگر ERROR دوباره دیده شد: لاگ کامل را نگه دار (`/tmp/alertg_check_server_test.log`) و آن‌گاه `tests/conftest.py` به یک نسخه‌ی ثابت در `tests/fixtures/` منتقل شود.
- تا آن موقع `check_server.sh` با `--lf` یک‌بار تکرار می‌کند و `[WARN] flaky` می‌دهد (GREEN می‌ماند).

## پیگیری
- ردیابی: هر `[WARN] flaky` در خروجی `check_server.sh` را ثبت کنید؛ با دومین مشاهده، فاز سخت‌سازی fixture اجرا شود.
