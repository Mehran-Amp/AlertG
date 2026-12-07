# گزارش فاز REL3c — حذف `git checkout main` و گارد شاخه‌ی فعلی در `scripts/check_server.sh`

- **وضعیت فاز:** `DONE (در کانتینر ویرایش، بررسی نحو و با شبیه‌سازی شاخه‌ی غیر-main آزمون شد)`
- **فایل‌های تغییریافته / ایجادشده:**
  1. `scripts/check_server.sh` *(فقط بخش گیت و مستندات هدر)*
  2. `docs/phase_reports/REL3c.md`
  3. `docs/phase_reports/INDEX.md`

---

## ۱. تغییر اعمال‌شده در `scripts/check_server.sh`

1. دستور `git checkout main` به‌طور کامل حذف شد.
2. پیش از اجرای pull (در نبود پرچم `--skip-pull`)، شاخه‌ی فعلی با `git rev-parse --abbrev-ref HEAD` بررسی می‌شود:
   - اگر شاخه‌ی فعلی `main` نباشد (مثلاً شاخه‌ی دیگری یا `HEAD` جداشده باشد)، اسکریپت **شاخه را تغییر نمی‌دهد**، پیام روشن زیر را چاپ می‌کند و با کد `2` متوقف می‌شود:
     `[FAIL] Current branch is '<branch>', expected 'main'. Switch to main yourself or run with --skip-pull (branch was NOT changed).`
3. اگر شاخه‌ی فعلی `main` باشد (و تغییر کامیت‌نشده روی فایل‌های ردیابی‌شده وجود نداشته باشد)، فقط دستور `git pull --ff-only origin main` روی همین شاخه اجرا می‌شود.

---

## ۲. خروجی واقعی بررسی در کانتینر

### ۲.۱ بررسی نحو و نبود `git checkout`
```text
$ bash -n scripts/check_server.sh && echo "bash -n OK (exit 0)"
bash -n OK (exit 0)

$ grep -n "git checkout" scripts/check_server.sh || echo "no git checkout found"
no git checkout found
```

### ۲.۲ تست گارد شاخه‌ی غیر-`main` در مخزن موقت `/tmp`
```text
[FAIL] Current branch is 'feat/test', expected 'main'. Switch to main yourself or run with --skip-pull (branch was NOT changed).
exit=2
branch_after=feat/test
```
*(مخزن آزمایشی موقت در `/tmp` بلافاصله پس از تست پاک شد؛ اجرای کامل اسکریپت روی `server360` بر عهده‌ی مالک است.)*
