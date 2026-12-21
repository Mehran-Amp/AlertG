# فاز NR0b-1 — تاریخچه‌ی heartbeat (سمت سرور)

## محدوده و فایل‌های تغییر‌یافته
- `app/routes/devices.py`
- `scripts/delivery_report.py`
- `tests/test_heartbeat_history.py` (جدید)
- `.gitignore`
- `docs/phase_reports/NR0b-1.md` (جدید)

بدون تغییر در فایل‌های PR-gated و بدون تغییر در `docs/phase_reports/INDEX.md` (ردیف توسط مالک اضافه می‌شود).

## تغییرات انجام‌شده
1. **ثبت تاریخچه‌ی heartbeat در `app/routes/devices.py`**:
   - پس از `save_device_health_to_disk()` در `record_device_heartbeat`، تابع `append_device_heartbeat_history(clean_uid, now_ts)` فراخوانی می‌شود.
   - یک خط JSON فشرده در `<DATA_DIR>/device_heartbeat_history.jsonl` ثبت می‌شود:
     `{"u":"<first 8 hex chars of sha256(user_id.strip().lower())>","t":<received_at int>}`
   - هیچ `user_id` خام، ایمیل یا توکنی ذخیره نمی‌شود.
   - نوشتن تحت `threading.Lock` همراه با `flush()` و `os.fsync()` و داخل `try/except` انجام می‌شود؛ شکست در نوشتن فقط هشدار چاپ می‌کند و هرگز پاسخ heartbeat را خراب نمی‌کند.
   - مسیر فایل از `app.config.DATA_DIR` به‌صورت پویا خوانده می‌شود تا تست‌هایی که `config.DATA_DIR` را monkeypatch می‌کنند (از جمله `tests/conftest.py`) هرگز فایل تولیدی روی سرور را آلوده نکنند.
   - **نگهداری ۷ روزه**: وقتی فایل از `2MB` بزرگ‌تر شود یا هر `500` نوشتن، خطوط قدیمی‌تر از ۷ روز (و خطوط خراب) از طریق نوشتن در `.tmp` + `fsync` + `os.replace` حذف می‌شوند.
2. **بخش `Heartbeat Gaps` در `scripts/delivery_report.py`**:
   - فایل `device_heartbeat_history.jsonl` به‌صورت فقط‌خواندنی خوانده می‌شود (فایل ناموجود/خالی/خراب ← پیام روشن، بدون کرش).
   - برای هر هش معتبر ۸ نویسه‌ای hex: تعداد heartbeat در بازه‌ی `--hours`، بزرگ‌ترین فاصله (`max_gap`)، و فهرست فاصله‌های `> 45m` به ساعت محلی سرور (`YYYY-MM-DD HH:MM:SS -> YYYY-MM-DD HH:MM:SS`).
   - اعتبارسنجی الگوی `^[0-9a-fA-F]{8}$` روی فیلد `u` جلوی نشت تصادفی هر مقدار خام در صورت دست‌کاری فایل را می‌گیرد.
3. **`.gitignore`**:
   - خط `device_heartbeat_history.jsonl*` با کامنت در خط جداگانه اضافه شد (بدون کامنت inline).

## تست‌های واحد (`tests/test_heartbeat_history.py`)
- نوشتن هش و زمان در JSONL و نبود هیچ PII (ایمیل/نام/توکن).
- چرخش ۷ روزه با شرط تعداد نوشتن (`HEARTBEAT_HISTORY_ROTATE_EVERY`) و حذف خطوط قدیمی/خراب و پاک‌شدن `.tmp`.
- چرخش ۷ روزه با شرط حجم فایل (`HEARTBEAT_HISTORY_MAX_BYTES`).
- شکست نوشتن (تنظیم مسیر تاریخچه روی یک دایرکتوری) ← heartbeat همچنان `200 OK` برمی‌گرداند.
- رفتار `delivery_report.py` با فایل ناموجود، خالی، تماماً خراب و ترکیبی از خطوط سالم/خراب/خارج از بازه + عدم نشت PII و محاسبه‌ی درست فاصله‌های `> 45m`.

## وضعیت راستی‌آزمایی و محدودیت محیط
- این محیط فاقد `pytest`، `fastapi`، `.git` و دسترسی به `server360` است؛ بنابراین اجرای کامل `tests/test_heartbeat_history.py`، `check_server.sh` و `git diff --stat` در این محیط ممکن **نبود** و باید روی PC و `server360` انجام شود.
- بررسی‌های انجام‌شده در این محیط:
  - `python3 -m py_compile app/routes/devices.py scripts/delivery_report.py tests/test_heartbeat_history.py` ← بدون خطای نحو.
  - `python3 -m unittest tests/test_delivery_report.py -v` ← `7/7 OK` در `0.015s`.
  - بررسی دستی بخش `Heartbeat Gaps` در `scripts/delivery_report.py` (فایل ناموجود، خالی، خراب، ترکیبی + عدم نشت PII + فاصله‌های `>45m`) ← همه‌ی assertionها OK.

### دستورهای اجرا روی PC (فقط پس از کپی فایل‌های NR0b-1)
```powershell
git add app/routes/devices.py scripts/delivery_report.py tests/test_heartbeat_history.py .gitignore docs/phase_reports/NR0b-1.md
git commit -m "feat(NR0b-1): log hashed 7-day heartbeat history and report gaps"
git diff --stat HEAD~1 HEAD
git push origin main
```

### دستورهای پذیرش روی `server360`
```bash
git pull origin main
IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests/test_heartbeat_history.py tests/test_delivery_report.py tests/test_device_heartbeat.py
git check-ignore -v device_heartbeat_history.jsonl device_heartbeat_history.jsonl.tmp
nohup bash scripts/check_server.sh --skip-pull > /tmp/nr0b1_check_server.out 2>&1 &
```

## خروجی واقعی (`server360`, commit `b0d1e02`)
- **`git diff --stat HEAD~1 HEAD`**:
```text
 .gitignore                      |   2 +
 app/routes/devices.py           | 105 ++++++++++++++++++++++++++++++++++++
 docs/phase_reports/NR0b-1.md    |  59 +++++++++++++++++++++
 scripts/delivery_report.py      | 118 +++++++++++++++++++++++++++++++++++++++--
 tests/test_heartbeat_history.py | 237 ++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++
 5 files changed, 517 insertions(+), 4 deletions(-)
```
- **`pytest -q tests/test_heartbeat_history.py tests/test_delivery_report.py tests/test_device_heartbeat.py`**: `16 passed, 1 warning in 3.90s`
- **`git check-ignore -v device_heartbeat_history.jsonl device_heartbeat_history.jsonl.tmp`**:
```text
.gitignore:125:device_heartbeat_history.jsonl*  device_heartbeat_history.jsonl
.gitignore:125:device_heartbeat_history.jsonl*  device_heartbeat_history.jsonl.tmp
```
- **`bash scripts/check_server.sh --skip-pull`**:
```text
commit : b0d1e02 (pull skipped)
[OK]   test           : 1140 passed, 1 skipped, 8 warnings, 48 subtests passed in 208.71s (0:03:28)
[OK]   secrets        : no secret/key/user-data files tracked
[OK]   single_process : 1 active uvicorn process (PID 1271485)
time   : 3m 30s
RESULT : GREEN
```
