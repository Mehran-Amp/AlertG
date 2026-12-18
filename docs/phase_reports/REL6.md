# گزارش فاز REL6 — ایمن‌سازی `.gitignore` برای داده‌های واقعی کاربران و سخت‌گیری `accounts.json` در `scripts/check_server.sh`

- **وضعیت فاز:** `NEEDS_USER` *(تغییرات `.gitignore` برای الگوهای بدون فایل ردیابی‌شده، توسعه‌ی `scripts/check_server.sh` و تست مخزن موقت `/tmp` در کانتینر انجام شد؛ اما محیط کانتینر فاقد `.git` است و بررسی قطعی `git ls-files` روی مخزن واقعی و `git commit` باید روی PC یا `server360` انجام شود)*
- **فایل‌های تغییریافته / ایجادشده:**
  1. `.gitignore` *(افزودن ۸ الگوی جدیدِ داده‌های کاربری/اجرایی/لاگ؛ ۲ الگو از قبل موجود بودند؛ ۳ الگو به‌دلیل وجود فایل روی دیسک و نبود `.git` دست‌نخورده و نیازمند بررسی `git ls-files` روی مخزن واقعی)*
  2. `scripts/check_server.sh` *(گسترش مرحله‌ی `secrets` برای RED شدن در صورت ردیابی‌شدن `accounts.json` و `accounts.json.*`)*
  3. `docs/phase_reports/REL6.md` *(جدید)*
  4. `docs/phase_reports/INDEX.md`

---

## ۱. بررسی الگوهای `.gitignore` پیش از افزودن

در کانتینر، دستور `git pull origin main` و `git ls-files` با خطای `fatal: not a git repository (or any of the parent directories): .git` روبه‌رو می‌شود؛ بنابراین فهرست فایل‌های موجود روی دیسک کانتینر بررسی شد:

### الف) الگوهای اضافه‌شده / موجود با وضعیت صفر فایل روی دیسک کانتینر
| الگو | وضعیت قبلی در `.gitignore` | فایل منطبق روی دیسک کانتینر | اقدام در `.gitignore` |
|---|---|---|---|
| `accounts.json` | نبود | هیچ | **اضافه شد** |
| `accounts.json.*` | نبود | هیچ | **اضافه شد** |
| `telegram_login*.json` | نبود | هیچ | **اضافه شد** |
| `device_health.json` | از قبل موجود (خط `87`) | هیچ | **از قبل پوشیده است** |
| `delivery_journal.json*` | فقط فایل‌های خاص (`delivery_journal.json`, `.tmp`, `.bad`) | هیچ | **اضافه شد** |
| `outbox*.json` | فقط `fcm_outbox.json` | هیچ | **اضافه شد** |
| `user_profiles*.json` | فقط `user_profiles.json` | هیچ | **اضافه شد** |
| `alerts_data*.json` | فقط `alerts_data.json` و `.empty` | هیچ | **اضافه شد** |
| `server.log*` | فقط `*.log` (لاگ‌های چرخشی `.log.1` را نمی‌گرفت) | هیچ | **اضافه شد** |
| `*.bak` | از قبل موجود (خط `88`) | هیچ | **از قبل پوشیده است** |

### ب) ۳ الگوی دارای فایل ردیابی‌شده در `git ls-files` روی `server360` (گزارش‌شده و دست‌نخورده)
خروجی واقعی `git ls-files` روی `server360`:
```text
$ git ls-files -- 'accounts.json' 'accounts.json.*' 'telegram_login*.json' 'device_health.json' 'delivery_journal.json*' 'outbox*.json' 'user_profiles*.json' 'alerts_data*.json' 'server.log*' '*.lock' '*.bak' 'snapshots/' 'catalog_snapshots/'
bun.lock
catalog_snapshots/snapshot_v1_20261012_141747.json
catalog_snapshots/snapshot_v2_20261026_145150.json
pubspec.lock
snapshots/baseline_phase3_20261011T161047Z.json
snapshots/golden_phase0.json
```
مطابق دستور صریح («قبل از افزودن هر الگو، با `git ls-files` بررسی کن که فایلی با آن الگو الان ردیابی نمی‌شود؛ اگر شد، فقط گزارش کن و دست نزن»)، این ۳ الگو به `.gitignore` اضافه **نشدند** و دست‌نخورده ماندند:
1. **`*.lock`:** فایل‌های `bun.lock` و `pubspec.lock` هم‌اکنون در `git ls-files` ردیابی می‌شوند.
2. **`snapshots/`:** فایل‌های `snapshots/baseline_phase3_20261011T161047Z.json` و `snapshots/golden_phase0.json` در `git ls-files` ردیابی می‌شوند.
3. **`catalog_snapshots/`:** فایل‌های `catalog_snapshots/snapshot_v1_20261012_141747.json` و `catalog_snapshots/snapshot_v2_20261026_145150.json` در `git ls-files` ردیابی می‌شوند.

---

## ۲. تغییرات `scripts/check_server.sh`

- در مرحله‌ی `2) secrets` (`scripts/check_server.sh:350`) الگوی بررسی `git ls-files` از:
  `(^|/)(google-services\.json|serviceAccountKey\.json|key\.properties|\.env)$|\.(jks|keystore)$`
  به:
  `(^|/)(google-services\.json|serviceAccountKey\.json|key\.properties|\.env|accounts\.json(\..*)?)$|\.(jks|keystore)$`
  گسترش یافت تا در صورت ردیابی‌شدن `accounts.json` (یا نسخه‌های `accounts.json.*` در ریشه یا زیرپوشه‌ها) مرحله‌ی `secrets` خطای `[FAIL]` و نتیجه‌ی کلی **`RESULT : RED`** (کد خروج `1`) برگرداند — بدون تطبیق اشتباه با فایل‌های کد مثل `app/accounts.py`.

---

## ۳. خروجی واقعی بررسی‌ها در کانتینر

### ۳.۱ بررسی نحو و آزمون `scripts/check_server.sh` در مخزن موقت `/tmp`
```text
bash -n OK (exit 0)
=== Case A (clean: server.py, app/accounts.py, scripts/check_server.sh) ===
[SKIP] test           : not selected
[OK]   secrets        : no secret/key/user-data files tracked
[SKIP] single_process : not selected
RESULT : GREEN
exit_A=0

=== Case B (accounts.json tracked) ===
[SKIP] test           : not selected
[FAIL] secrets        : 1 secret/key/user-data file(s) tracked by git
[SKIP] single_process : not selected
--- tracked secret/key/user-data files (names only) ---
  accounts.json
RESULT : RED
exit_B=1
```

### ۳.۲ آزمون `git check-ignore -v` روی `.gitignore` در مخزن موقت `/tmp`
```text
.gitignore:99:accounts.json	accounts.json
.gitignore:100:accounts.json.*	accounts.json.bak
.gitignore:100:accounts.json.*	accounts.json.1
.gitignore:101:telegram_login*.json	telegram_login_state.json
.gitignore:87:device_health.json	device_health.json
.gitignore:102:delivery_journal.json*	delivery_journal.json
.gitignore:102:delivery_journal.json*	delivery_journal.json.bak
.gitignore:103:outbox*.json	outbox_pending.json
.gitignore:104:user_profiles*.json	user_profiles_v2.json
.gitignore:105:alerts_data*.json	alerts_data_backup.json
.gitignore:106:server.log*	server.log
.gitignore:106:server.log*	server.log.1
.gitignore:88:*.bak	test.bak
```

---

## ۴. کارهای مانده روی سیستم مالک / `server360` پیش از Commit و Push

1. دریافت آخرین `main` و بررسی `git ls-files` روی تمام ۱۳ الگو:
   ```bash
   git pull origin main
   git ls-files -- 'accounts.json' 'accounts.json.*' 'telegram_login*.json' 'device_health.json' 'delivery_journal.json*' 'outbox*.json' 'user_profiles*.json' 'alerts_data*.json' 'server.log*' '*.lock' '*.bak' 'snapshots/' 'catalog_snapshots/'
   ```
   - برای هر الگویی که در `git ls-files` فایلی برگرداند، فایل‌ها را دست نزنید و گزارش را نگه دارید (در صورت نیاز، مثلاً اگر فقط `pubspec.lock` ردیابی می‌شود، طبق دستور از افزودن `*.lock` صرف‌نظر کنید).
2. اجرای گیت‌های اجباری سرور (یا کلاینت) پیش از push:
   - روی `server360`: `bash scripts/check_server.sh --skip-pull` و `IRAN_BOURSE_ENABLED=0 python3 -m pytest -q tests`
   - روی PC: `flutter analyze --no-pub lib test` و `flutter test --no-pub`
3. ثبت کامیت:
   ```bash
   git add .gitignore scripts/check_server.sh docs/phase_reports/REL6.md docs/phase_reports/INDEX.md
   git commit -m "chore(security): ignore runtime user data files and guard accounts.json in check_server.sh (REL6)"
   ```
