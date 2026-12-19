# گزارش فاز REL5 — بازگرداندن گزارش‌های حذف‌شده و هم‌ترازی INDEX

- **وضعیت:** DONE (فقط docs؛ انجام‌شده توسط Claude روی برنچ `docs/rel5-restore-reports`)
- **فایل‌ها:** `docs/phase_reports/REL4.md` (بازگردانده + بلوک به‌روزرسانی)، `docs/phase_reports/LEGAL1.md` (بازگردانده از `6c84418`، بدون تغییر)، `docs/phase_reports/INDEX.md` (ردیف‌های REL4، LEGAL1، AC-FIX2، REL6 اصلاح؛ ردیف‌های REL7 و REL9a اضافه).
- **علت:** commit `02166e1` گزارش‌های REL4 و LEGAL1 را حذف کرده بود.
- **نکات واقعی ثبت‌شده:** مانیفست debug حذف شده (بیلد debug هم فقط HTTPS)؛ REL4 مستقیم روی `main` رفت با وجود PR-gated بودن؛ دو `http://` در `server_status_button.dart:55-56` باقی است (follow-up).
- **تست:** NOT RUN لازم نیست (فقط markdown). بررسی: `git diff --stat` فقط سه فایل docs.
