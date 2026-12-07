# گزارش فاز REL3b — اسکریپت بررسی سلامت سرور (`scripts/check_server.sh`)

- **وضعیت فاز:** `DONE (بررسی نحو با bash -n در کانتینر انجام شد؛ اجرای واقعی روی server360 بر عهده‌ی مالک)`
- **نوع تغییر:** فایل جدید در `scripts/check_server.sh` + گزارش — **PR-gated نیست** و می‌تواند مستقیم روی `main` قرار بگیرد.
- **وضعیت Git در کانتینر:** دستور `git pull origin main` در کانتینر قابل اجرا نیست زیرا پوشه‌ی `.git` وجود ندارد (`fatal: not a git repository (or any of the parent directories): .git`).
- **فایل‌های ایجاد/به‌روزرسانی‌شده:**
  1. `scripts/check_server.sh` *(فایل جدید؛ هم‌شکل با `check.ps1`)*
  2. `docs/phase_reports/REL3b.md`
  3. `docs/phase_reports/INDEX.md`

---

## ۱. رفتار و مشخصات پیاده‌سازی‌شده در `scripts/check_server.sh`

### الف) پرچم‌ها (Flags)
- `--skip-pull` : عدم اجرای `git checkout main` و `git pull --ff-only origin main` و بررسی وضعیت فعلی درخت مخزن.
- `--only <step>` : اجرای تکی یک گام. مقادیر پشتیبانی‌شده: `test`, `secrets`, `single_process` و همچنین `analyze`, `identity` *(دو مورد آخر مخصوص کلاینت/Flutter هستند و روی سرور به شکل `[SKIP]` با دلیل کلاینتی گزارش می‌شوند تا با `--only` در `check.ps1` سازگار بماند)*.
- `--list` : چاپ نام گام‌های سرور (`steps: test, secrets, single_process`) و خروج با کد `0`.
- `-h` / `--help` : نمایش راهنما و خروج با کد `0`.

### ب) گام‌های سرور
0. **Git (در نبود `--skip-pull`):**
   - وجود `server.py` و `tests/` و در دسترس بودن `.git` را بررسی می‌کند؛ اگر تغییرات کامیت‌نشده در فایل‌های ردیابی‌شده وجود داشته باشد، با پیام `[STOP]` متوقف می‌شود (کد خروج `2`) و هیچ تغییری در فایل‌ها نمی‌دهد.
   - `git checkout main` و `git pull --ff-only origin main` را اجرا کرده و خط `commit : <short_hash> (<N> new commit(s) pulled)` را می‌سازد (در حالت `--skip-pull` خط `commit : <short_hash> (pull skipped)` ثبت می‌شود).
1. **`test`:**
   - اجرای بی‌سروصدای `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests` با ذخیره‌ی خروجی کامل در `/tmp/alertg_check_server_test.log` (به‌همراه fallback مسیر `miniconda3` مربوط به `server360` در `scripts/run_health_check.sh` اگر `python3` در `PATH` نباشد).
   - **قانون بازاجرای تکی برای تست‌های ناپایدار (`--lf`):** اگر اجرای اول فقط خطاهای سطح تست (`FAILED` یا `ERROR` دارای `::` و کد خروج `1`، بدون `ERROR collecting` و بدون `INTERNALERROR>`) داشته باشد، اسکریپت **فقط یک بار** دستور `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q --lf` را اجرا و در `/tmp/alertg_check_server_test_lf.log` ذخیره می‌کند:
     - اگر اجرای دوم سبز شود (`exit 0`): برای هر تست خط `[WARN] flaky: <نام تست>` چاپ می‌شود، گام `test` با `[OK]` ثبت شده و نتیجه همچنان **`RESULT : GREEN`** می‌ماند.
     - اگر اجرای دوم هم شکست بخورد: گام `[FAIL] test` و نتیجه **`RESULT : RED`** می‌شود.
2. **`secrets`:**
   - بررسی خروجی `git ls-files` (فقط نام فایل‌ها، بدون خواندن یا چاپ محتوای فایل‌ها) برای اطمینان از ردیابی‌نشدن `.env`، `serviceAccountKey.json`، `google-services.json`، `key.properties`، `*.jks` و `*.keystore`.
3. **`single_process`:**
   - بررسی پردازش‌های فعال با `ps -eo pid=,ppid=,args=` (بدون شمارش خود اسکریپت یا ابزارهای کمکی مثل `grep`/`awk`) و تأیید اینکه **دقیقاً ۱** پردازش فعال `uvicorn` وجود دارد. در صورت `0` یا بیش از `1` پردازش، `[FAIL]` و `RESULT : RED` می‌شود (فقط تعداد و PID ها نمایش داده می‌شوند و هیچ آرگومان محرمانه‌ای چاپ نمی‌شود).

### پ) قالب خروجی، لاگ خلاصه و کدهای خروج
- قالب خلاصه مطابق `check.ps1`:
  - سرصفحه‌ی `================= SUMMARY =================`
  - `commit : <hash کوتاه>`
  - خطوط `[OK]` / `[FAIL]` / `[SKIP]` برای هر گام (و `[WARN] flaky: <نام تست>` در صورت عبور در `--lf`)
  - `time   : <M>m <S>s`
  - `RESULT : GREEN` یا `RESULT : RED`
- ذخیره‌ی خلاصه‌ی کوتاه (بدون هیچ محتوای `.env` یا راز) در `/tmp/alertg_last_check_server.txt`.
- کدهای خروج: `0` = سبز (`GREEN`)، `1` = قرمز (`RED`)، `2` = اجرانشدنی (آرگومان نامعتبر، نبود `server.py`/`tests/`، تغییرات ردیابی‌شده در git هنگام pull، خطای git، نبود `python3`/`pytest`).
- **تضمین‌های ایمنی:** هرگز سرور را ری‌استارت نمی‌کند، هیچ فایلی از مخزن/سرور را حذف یا ویرایش نمی‌کند، و محتوای `.env` یا هیچ رازی را چاپ نمی‌کند.

---

## ۲. خروجی واقعی بررسی نحو در کانتینر

```text
$ chmod +x scripts/check_server.sh && bash -n scripts/check_server.sh && echo "OK (exit 0)"
OK (exit 0)

$ bash scripts/check_server.sh --list
steps: test, secrets, single_process

$ git status -s 2>&1
fatal: not a git repository (or any of the parent directories): .git
```
*(اجرای واقعی `pytest` و بررسی پردازش زنده `uvicorn` در کانتینر انجام نشد و روی `server360` توسط مالک انجام می‌شود.)*

---

## ۳. دستورهای اجرا و ثبت روی `server360` (مباشر روی `main`)

پس از انتقال فایل‌های `scripts/check_server.sh`، `docs/phase_reports/REL3b.md` و `docs/phase_reports/INDEX.md` (یا pull در محیط اصلی):

```bash
chmod +x scripts/check_server.sh
bash -n scripts/check_server.sh
bash scripts/check_server.sh --list
bash scripts/check_server.sh --skip-pull
cat /tmp/alertg_last_check_server.txt
```

پس از سبز شدن، ثبت مستقیم روی `main` (فایل جدید و غیر PR-gated):

```bash
git add scripts/check_server.sh docs/phase_reports/REL3b.md docs/phase_reports/INDEX.md
git commit -m "chore(server): add scripts/check_server.sh health check script (REL3b)"
git push origin main
```
