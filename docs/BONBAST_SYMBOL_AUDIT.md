# گزارش ممیزی نمادهای بازار آزاد ایران (Phase 37a-0)

> **دامنه گزارش:** فقط تحلیل و ممیزی (بدون هیچ تغییری در کد، کاتالوگ، یا لیست نمادها).
> **بازار مورد بررسی:** بازار آزاد ایران (`iran_market`: ارز آزاد، طلا و سکه) بر مبنای سه منبع موجود در مخزن:
> - **(الف)** `BONBAST_MAP` و `BONBAST_UNIT_DIVISORS` در `app/markets/iran.py`
> - **(ب)** `iran_catalog.json` (کاتالوگ ایزوله‌ی سرور)
> - **(ج)** `IranDomesticExchange.predefinedAssets` در `lib/features/exchanges/stocks/iran_domestic_exchange.dart` (بخش‌های `freeMarketCurrency` و `goldAndCoin`)

---

## ۱. خلاصه‌ی عددی و شکاف‌ها

| منبع | ارز آزاد (+ حواله) | طلا و سکه | سایر کلیدهای بن‌بست / بومی | قالب نام‌گذاری ارز |
|---|---:|---:|---:|---|
| **(الف) `BONBAST_MAP` (`app/markets/iran.py`)** | **۳۰ نماد** (۲۸ ارز یکتا + ۲ حواله) | **۱۱ هدف** (شامل `GERAM24`، `GOLD_USED`، `GOLD_MELTED`، `OUNCE`) | ۲ مورد (`BOURSE`/`TEDPIX_BONBAST` و `BITCOIN_BONBAST`) | `XXX_TMN` و `XXXTMN` و `XXX` |
| **(ب) `iran_catalog.json`** | **۱۶ ارز** (فاقد ۱۲ ارز و ۲ حواله) | **۷ مورد** (`GOLD18`, `MITHQAL`, `EMAMI`, `AZADI`, `HALF`, `QUARTER`, `GRAM`) | ۲ مورد (`TEDPIX` و `USDT/TMN`) | اسلش `XXX/TMN` (و `id`: `XXX_TMN_BONBAST`) |
| **(ج) `iran_domestic_exchange.dart` (`predefinedAssets`)** | **۳۰ نماد** (هر ۲۸ ارز + ۲ حواله) | **۱۰ مورد** (همه بجز `OUNCE`) | تتر/طلای دیجیتال و نمادهای قدیمی بورس (جدا از بن‌بست) | آندرلاین `XXX_TMN` |

*(یادآوری: در `app/routes/prices.py` ثابت `CANONICAL_BONBAST_SYMBOLS` نیز وجود دارد که دقیقاً همان ۴۰ نماد بخش‌های طلا/سکه و ارز آزاد `iran_domestic_exchange.dart` را پوشش می‌دهد — یعنی شامل هر ۱۲ ارز اضافی و `GERAM24` و `GOLD_USED` هست، و فاقد `OUNCE` و `BITCOIN_BONBAST` است.)*

---

## ۲. جدول مقایسه‌ی کامل سه فهرست

### ۲-۱. ارزهای آزاد و حواله‌ها (۳۰ نماد)

| # | کلید بن‌بست (`bonbast.com`) | (الف) `BONBAST_MAP` (`iran.py`) + ضریب واحد | (ب) `iran_catalog.json` (`symbol` / `id` / برچسب و واحد) | (ج) `iran_domestic_exchange.dart` (`symbol` / برچسب و واحد) | وضعیت تطابق |
|---:|---|---|---|---|---|
| 1 | `usd1` | ✅ `USD_TMN`, `USDTMN`, `USD`, `DOLLAR` | ✅ `USD/TMN` (`USD_TMN_BONBAST`) — «دلار آزاد آمریکا (تهران)» / `ت` | ✅ `USD_TMN` — «دلار آزاد آمریکا (تهران)» / `تومان` | در هر ۳ فهرست (قالب `/` در کاتالوگ vs `_` در اپ) |
| 2 | `eur1` | ✅ `EUR_TMN`, `EURTMN`, `EUR` | ✅ `EUR/TMN` (`EUR_TMN_BONBAST`) — «یورو آزاد» / `ت` | ✅ `EUR_TMN` — «یورو اروپا (آزاد)» / `تومان` | در هر ۳ فهرست |
| 3 | `gbp1` | ✅ `GBP_TMN`, `GBPTMN`, `GBP` | ✅ `GBP/TMN` (`GBP_TMN_BONBAST`) — «پوند انگلیس» / `ت` | ✅ `GBP_TMN` — «پوند انگلیس» / `تومان` | در هر ۳ فهرست |
| 4 | `aed1` | ✅ `AED_TMN`, `AEDTMN`, `AED`, `DIRHAM` | ✅ `AED/TMN` (`AED_TMN_BONBAST`) — «درهم امارات (دبی)» / `ت` | ✅ `AED_TMN` — «درهم امارات (نقدی)» / `تومان` | در هر ۳ فهرست |
| 5 | `aed1` (حواله) | ✅ `AED_REMIT_DUB`, `AEDREMITDUB` | ❌ ندارد | ✅ `AED_REMIT_DUB` — «حواله درهم دبی» / `تومان` | فقط در (الف) و (ج) — در عمل به همان `aed1` وصل است |
| 6 | `try1` | ✅ `TRY_TMN`, `TRYTMN`, `TRY`, `LIRA` | ✅ `TRY/TMN` (`TRY_TMN_BONBAST`) — «لیر ترکیه» / `ت` | ✅ `TRY_TMN` — «لیر ترکیه» / `تومان` | در هر ۳ فهرست |
| 7 | `cad1` | ✅ `CAD_TMN`, `CADTMN`, `CAD` | ✅ `CAD/TMN` (`CAD_TMN_BONBAST`) — «دلار کانادا» / `ت` | ✅ `CAD_TMN` — «دلار کانادا» / `تومان` | در هر ۳ فهرست |
| 8 | `aud1` | ✅ `AUD_TMN`, `AUDTMN`, `AUD` | ✅ `AUD/TMN` (`AUD_TMN_BONBAST`) — «دلار استرالیا» / `ت` | ✅ `AUD_TMN` — «دلار استرالیا» / `تومان` | در هر ۳ فهرست |
| 9 | `cny1` | ✅ `CNY_TMN`, `CNYTMN`, `CNY` | ✅ `CNY/TMN` (`CNY_TMN_BONBAST`) — «یوان چین» / `ت` | ✅ `CNY_TMN` — «یوان چین» / `تومان` | در هر ۳ فهرست |
| 10 | `cny1` (حواله) | ✅ `CNY_REMIT`, `CNYREMIT` | ❌ ندارد | ✅ `CNY_REMIT` — «حواله یوان چین» / `تومان` | فقط در (الف) و (ج) — در عمل به همان `cny1` وصل است |
| 11 | `chf1` | ✅ `CHF_TMN`, `CHFTMN`, `CHF` | ✅ `CHF/TMN` (`CHF_TMN_BONBAST`) — «فرانک سوئیس» / `ت` | ✅ `CHF_TMN` — «فرانک سوئیس» / `تومان` | در هر ۳ فهرست |
| 12 | `sar1` | ✅ `SAR_TMN`, `SARTMN`, `SAR` | ✅ `SAR/TMN` (`SAR_TMN_BONBAST`) — «ریال عربستان» / `ت` | ✅ `SAR_TMN` — «ریال عربستان سعودی» / `تومان` | در هر ۳ فهرست |
| 13 | `kwd1` | ✅ `KWD_TMN`, `KWDTMN`, `KWD` | ✅ `KWD/TMN` (`KWD_TMN_BONBAST`) — «دینار کویت» / `ت` | ✅ `KWD_TMN` — «دینار کویت» / `تومان` | در هر ۳ فهرست |
| 14 | `bhd1` | ✅ `BHD_TMN`, `BHDTMN`, `BHD` | ❌ ندارد | ✅ `BHD_TMN` — «دینار بحرین» / `تومان` | فقط در (الف) و (ج) |
| 15 | `omr1` | ✅ `OMR_TMN`, `OMRTMN`, `OMR` | ✅ `OMR/TMN` (`OMR_TMN_BONBAST`) — «ریال عمان» / `ت` | ✅ `OMR_TMN` — «ریال عمان» / `تومان` | در هر ۳ فهرست |
| 16 | `qar1` | ✅ `QAR_TMN`, `QARTMN`, `QAR` | ✅ `QAR/TMN` (`QAR_TMN_BONBAST`) — «ریال قطر» / `ت` | ✅ `QAR_TMN` — «ریال قطر» / `تومان` | در هر ۳ فهرست |
| 17 | `iqd1` | ✅ `IQD_TMN`, `IQDTMN`, `IQD` (**÷ ۱۰۰ ⇒ هر ۱ دینار**) | ⚠️ `IQD/TMN` (`IQD_TMN_BONBAST`) — **«۱۰۰ دینار عراق» / `Iraqi Dinar (100)`** / `ت` | ✅ `IQD_TMN` — **«دینار عراق (هر ۱ دینار)» / `Iraqi Dinar (1 IQD)`** / `تومان` | **ناهمخوانی واحد ۱۰۰ برابری در `iran_catalog.json`** |
| 18 | `afn1` | ✅ `AFN_TMN`, `AFNTMN`, `AFN` | ✅ `AFN/TMN` (`AFN_TMN_BONBAST`) — «افغانی افغانستان» / `ت` | ✅ `AFN_TMN` — «افغانی افغانستان» / `تومان` | در هر ۳ فهرست |
| 19 | `sek1` | ✅ `SEK_TMN`, `SEKTMN`, `SEK` | ❌ ندارد | ✅ `SEK_TMN` — «کرون سوئد» / `تومان` | فقط در (الف) و (ج) |
| 20 | `nok1` | ✅ `NOK_TMN`, `NOKTMN`, `NOK` | ❌ ندارد | ✅ `NOK_TMN` — «کرون نروژ» / `تومان` | فقط در (الف) و (ج) |
| 21 | `dkk1` | ✅ `DKK_TMN`, `DKKTMN`, `DKK` | ❌ ندارد | ✅ `DKK_TMN` — «کرون دانمارک» / `تومان` | فقط در (الف) و (ج) |
| 22 | `hkd1` | ✅ `HKD_TMN`, `HKDTMN`, `HKD` | ❌ ندارد | ✅ `HKD_TMN` — «دلار هنگ‌کنگ» / `تومان` | فقط در (الف) و (ج) |
| 23 | `sgd1` | ✅ `SGD_TMN`, `SGDTMN`, `SGD` | ❌ ندارد | ✅ `SGD_TMN` — «دلار سنگاپور» / `تومان` | فقط در (الف) و (ج) |
| 24 | `myr1` | ✅ `MYR_TMN`, `MYRTMN`, `MYR` | ❌ ندارد | ✅ `MYR_TMN` — «رینگیت مالزی» / `تومان` | فقط در (الف) و (ج) |
| 25 | `thb1` | ✅ `THB_TMN`, `THBTMN`, `THB` | ❌ ندارد | ✅ `THB_TMN` — «بات تایلند» / `تومان` | فقط در (الف) و (ج) |
| 26 | `rub1` | ✅ `RUB_TMN`, `RUBTMN`, `RUB` | ❌ ندارد | ✅ `RUB_TMN` — «روبل روسیه» / `تومان` | فقط در (الف) و (ج) |
| 27 | `inr1` | ✅ `INR_TMN`, `INRTMN`, `INR` | ❌ ندارد | ✅ `INR_TMN` — «روپیه هند» / `تومان` | فقط در (الف) و (ج) |
| 28 | `jpy1` | ✅ `JPY_TMN`, `JPYTMN`, `JPY` (**÷ ۱۰ ⇒ هر ۱ ین**) | ⚠️ `JPY/TMN` (`JPY_TMN_BONBAST`) — **«۱۰ ین ژاپن» / `Japanese Yen (10)`** / `ت` | ✅ `JPY_TMN` — **«ین ژاپن (هر ۱ ین)» / `Japanese Yen (1 JPY)`** / `تومان` | **ناهمخوانی واحد ۱۰ برابری در `iran_catalog.json`** |
| 29 | `azn1` | ✅ `AZN_TMN`, `AZNTMN`, `AZN` | ❌ ندارد | ✅ `AZN_TMN` — «منات آذربایجان» / `تومان` | فقط در (الف) و (ج) |
| 30 | `amd1` | ✅ `AMD_TMN`, `AMDTMN`, `AMD` (**÷ ۱۰ ⇒ هر ۱ درام**) | ❌ ندارد | ✅ `AMD_TMN` — **«درام ارمنستان (هر ۱ درام)» / `Armenian Dram (1 AMD)`** / `تومان` | فقط در (الف) و (ج) — واحد در اپ و سرور همخوان |

### ۲-۲. طلا، سکه و سایر کلیدهای بن‌بست (۱۴ ردیف)

| # | کلید بن‌بست / منبع | (الف) `BONBAST_MAP` (`iran.py`) | (ب) `iran_catalog.json` (`symbol` / `id` / برچسب و واحد) | (ج) `iran_domestic_exchange.dart` (`symbol` / برچسب و واحد) | وضعیت تطابق / نکات |
|---:|---|---|---|---|---|
| 1 | `gol18` | ✅ `GERAM18`, `GOLD18`, `GOLD18TMN`, `GERAM18TMN` | ✅ `GOLD18` (`GOLD18_BONBAST`) — «طلای ۱۸ عیار (گرم)» / `ت` | ✅ `GERAM18` — «طلای ۱۸ عیار (هر گرم)» / `تومان` | در هر ۳ فهرست (نام متفاوت: `GOLD18` vs `GERAM18`) |
| 2 | `gol18` (محاسبه‌ای `× 24/18`) | ✅ `GERAM24`, `GOLD24` | ❌ ندارد | ✅ `GERAM24` — «طلای ۲۴ عیار (هر گرم)» / `تومان` | فقط در (الف) و (ج) |
| 3 | `mithqal` | ✅ `MESGHAL`, `MITHQAL`, `MESGHALTMN`, `MITHQALTMN` | ✅ `MITHQAL` (`MITHQAL_BONBAST`) — «مثقال طلای بازار» / `ت` | ✅ `MESGHAL` — «مثقال طلا (آب‌شده بازار)» / `تومان` | در هر ۳ فهرست (نام متفاوت: `MITHQAL` vs `MESGHAL`) |
| 4 | `gol18` (محاسبه‌ای `× 740/750`) | ✅ `GOLD_USED`, `GOLDUSED` | ❌ ندارد | ✅ `GOLD_USED` — «طلای دست دوم (بدون اجرت)» / `تومان` | فقط در (الف) و (ج) |
| 5 | `mithqal` | ✅ `GOLD_MELTED`, `GOLDMELTED` | ❌ ندارد | ✅ `GOLD_MELTED` — «طلای آب‌شده نقدی (مثقال)» / `تومان` | فقط در (الف) و (ج) |
| 6 | `emami1` | ✅ `COIN_EMAMI`, `COINEMAMI`, `EMAMI` | ✅ `EMAMI` (`EMAMI_BONBAST`) — «سکه تمام امامی (طرح جدید)» / `ت` | ✅ `COIN_EMAMI` — «سکه تمام امامی (طرح جدید)» / `تومان` | در هر ۳ فهرست (`EMAMI` vs `COIN_EMAMI`) |
| 7 | `azadi1` | ✅ `COIN_BAHAR`, `COINBAHAR`, `BAHAR` | ⚠️ `AZADI` (`BAHAR_BONBAST`) — «سکه بهار آزادی (طرح قدیم)» / `ت` | ✅ `COIN_BAHAR` — «سکه بهار آزادی (طرح قدیم)» / `تومان` | **خطای نگاشت:** رشته `AZADI` اصلاً در `BONBAST_MAP` نیست! |
| 8 | `azadi1_2` | ✅ `COIN_HALF`, `COINHALF`, `HALF_COIN`, `HALFCOIN`, `COIN_NIM`, `COINNIM`, `NIM_SEKKEH`, `NIMSEKKEH` | ⚠️ `HALF` (`HALF_BONBAST`) — «نیم سکه بهار آزادی» / `ت` | ✅ `COIN_HALF` — «نیم‌سکه بهار آزادی» / `تومان` | **خطای نگاشت:** رشته خالی `HALF` در `BONBAST_MAP` نیست! |
| 9 | `azadi1_4` | ✅ `COIN_QUARTER`, `COINQUARTER`, `QUARTER_COIN`, `QUARTERCOIN`, `COIN_ROB`, `COINROB`, `ROB_SEKKEH`, `ROBSEKKEH` | ⚠️ `QUARTER` (`QUARTER_BONBAST`) — «ربع سکه بهار آزادی» / `ت` | ✅ `COIN_QUARTER` — «ربع‌سکه بهار آزادی» / `تومان` | **خطای نگاشت:** رشته خالی `QUARTER` در `BONBAST_MAP` نیست! |
| 10 | `azadi1g` | ✅ `COIN_GRAM`, `COINGRAM`, `GRAM_COIN`, `GRAMCOIN`, `COIN_GERAMI`, `COINGERAMI`, `SEKKEH_GERAMI`, `SEKKEHGERAMI` | ⚠️ `GRAM` (`GRAM_BONBAST`) — «سکه گرمی» / `ت` | ✅ `COIN_GRAM` — «سکه یک گرمی» / `تومان` | **خطای نگاشت:** رشته خالی `GRAM` در `BONBAST_MAP` نیست! |
| 11 | `ounce` | ✅ `OUNCE`, `GOLD_OUNCE`, `GOLDOUNCE` | ❌ ندارد | ❌ ندارد | فقط در (الف) — **نکته مهم:** مقدار بن‌بست دلاری (USD) است ولی سرور با `currency: 'TMN'` برمی‌گرداند! |
| 12 | `bitcoin` | ✅ `BITCOIN_BONBAST`, `BITCOINBONBAST` | ❌ ندارد | ❌ ندارد | فقط در (الف) — **نکته مهم:** مقدار بن‌بست دلاری (USD) است ولی سرور با `currency: 'TMN'` برمی‌گرداند! |
| 13 | `bourse` | ✅ `BOURSE`, `TEDPIX_BONBAST`, `TEDPIXBONBAST` | ✅ `TEDPIX` (`BOURSE_BONBAST`) — «شاخص کل بورس تهران» / `واحد` | ✅ `TEDPIX` (در دسته‌ی قدیمی `bourseIndices`) / `واحد` | در سرور `TEDPIX` ابتدا از مسیر TSETMC/Bridge خوانده می‌شود نه `BONBAST_MAP` |
| 14 | Nobitex / Wallex / Tabdeal | ❌ در `BONBAST_MAP` نیست (در شاخه‌ی ۱-۴ `fetch_iran` هندل می‌شود) | ✅ `USDT/TMN` (`USDT_TMN`) — «تتر به تومان» / `ت` | ✅ `USDT_TABDEAL`, `USDT_KIFPOOL` (در دسته‌ی `tetherAndDigitalGold`) | در تست `test_phase6_catalog_corrections_and_multisource.py:89` وجود `USDT_TMN` در `iran_catalog.json` بررسی می‌شود |

---

## ۳. مصرف‌کنندگان واقعی `iran_catalog.json` و `load_iran_symbols` (مبتنی بر `grep`)

نتیجه‌ی جست‌وجوی کامل روی `app/`، `server.py`، `scripts/`، `lib/` و `tests/`:

### ۳-۱. سمت سرور (`app/`)
`iran_catalog.json` و `load_iran_symbols()` **فقط در یک فایل** (`app/routes/symbols.py`) استفاده می‌شوند:
1. **`app/routes/symbols.py:61`** — تعریف `load_iran_symbols()` (خواندن `iran_catalog.json`).
2. **`app/routes/symbols.py:117`** — داخل `load_golden_legacy_wallstreet_macro()` (برای `GET /api/symbols/wallstreet-macro`)، آن هم **فقط به‌عنوان فال‌بک اضطراری** اگر فایل `snapshots/golden_phase0.json` روی دیسک موجود نباشد.
3. **`app/routes/symbols.py:165`** — داخل `get_symbols_catalog_filtered()` (`GET /api/symbols`) برای ادغام نمادهای ایران با `catalog.json` در جست‌وجو و فیلتر سرور (مثل `/api/symbols?q=طلا` یا `/api/symbols?class=iran_market`).

**مسیرهایی که اصلاً از `iran_catalog.json` استفاده نمی‌کنند:**
- `GET /api/symbols/catalog` (فقط `catalog.json` را برای `CatalogSyncService` فلاتر برمی‌گرداند)
- `GET /api/symbols/global`، `GET /api/symbols/changes`، `GET /api/symbols/detail`
- `GET /api/price/{exchange}/{symbol}` (`app/routes/prices.py`)
- `GET /api/markets/status` (`app/routes/prices.py` — از `CANONICAL_BONBAST_SYMBOLS` استفاده می‌کند)
- `POST /api/alerts` (`app/routes/alerts.py`)، `app/engine/checker.py`، `app/engine/calendar.py` و `app/markets/iran.py`

### ۳-۲. سمت تست‌ها (`tests/`)
- `tests/test_phase6_catalog_corrections_and_multisource.py:85-89`: فایل `iran_catalog.json` را مستقیم باز می‌کند و وجود `id == 'USDT_TMN'` را چک می‌کند.
- `tests/test_phase10_stage10_api_and_load.py:276-283`: روی `GET /api/symbols?q=طلا` و `GET /api/symbols?q=بن‌\u200cبست` کوئری می‌زند که داده‌ی آن‌ها از ادغام `load_iran_symbols()` می‌آید.

### ۳-۳. سمت اپلیکیشن فلاتر (`lib/`)
- **صفر ارجاع** به `iran_catalog.json` و **صفر فراخوانی** به `GET /api/symbols` (به‌جز `/api/symbols/catalog` و `/api/symbols/detail` در `CatalogSyncService` که هر دو به `catalog.json` وصل‌اند، نه `iran_catalog.json`).
- تمام بخش‌های بازار آزاد ایران در اپ فلاتر مستقیم از آرایه‌ی ثابت `IranDomesticExchange.predefinedAssets` می‌خوانند:
  - انتخاب و ساخت/ویرایش آلارم: `lib/features/watchlist/pages/create_alert_flow.dart` (خطوط ۲۱۰ و ۲۹۱۱)
  - دریافت قیمت زنده: `lib/features/exchanges/stocks/iran_domestic_exchange.dart:1107` و `create_alert_flow.dart:462, 572` ← `GET /api/price/iran_market/<SYM>`
  - نمایش تاریخچه‌ی نوتیفیکیشن: `lib/features/notifications/utils/history_log_presenter.dart:69`
  - ویجت بومی اندروید: `lib/core/services/native_widget_sync_service.dart` (خطوط ۱۰۵، ۲۰۸، ۲۸۷ — حتی `'AMD_TMN': 'درام ارمنستان'` در آن هاردکد شده است)

---

## ۴. پاسخ صریح به ۴ پرسش کلیدی

### پرسش ۱: آیا اپ فلاتر برای نمایش یا ساخت آلارم بازار آزاد ایران به `iran_catalog.json` نیاز دارد؟
**خیر.** اپ فلاتر برای نمایش نمادهای بازار آزاد ایران (ارز، طلا و سکه) و ساخت هشدار روی آن‌ها اصلاً به کاتالوگ سرور (`iran_catalog.json`) وابسته نیست و ۱۰۰٪ از فهرست ثابت `IranDomesticExchange.predefinedAssets` در `iran_domestic_exchange.dart` استفاده می‌کند. کاربر همین حالا می‌تواند همه‌ی ۱۲ ارز اضافه (`AMD_TMN`، `SEK_TMN`، `THB_TMN`، `BHD_TMN`، `NOK_TMN`، `DKK_TMN`، `HKD_TMN`، `SGD_TMN`، `MYR_TMN`، `RUB_TMN`، `INR_TMN`، `AZN_TMN`) و ۲ حواله و ۳ نماد طلا (`GERAM24`، `GOLD_USED`، `GOLD_MELTED`) را در اپ ببیند و انتخاب کند.

### پرسش ۲: آیا ساخت و ارزیابی هشدار برای `AMD_TMN` همین الان از ابتدا تا انتها (`اپ ← سرور ← قیمت`) کار می‌کند؟
**بر اساس خواندن کد، مسیر کامل کدنویسی‌شده و متصل است (به‌شرط بازگرداندن کلید `amd1` از سوی خود `bonbast.com/json` روی سرور واقعی):**
1. **اپ فلاتر:** `AMD_TMN` در `IranDomesticExchange.predefinedAssets` موجود است (`iran_domestic_exchange.dart`) ← کاربر آن را انتخاب می‌کند و `exchange = 'iran_market'`، `symbol = 'AMD_TMN'` ثبت می‌شود.
2. **پیش‌نمایش قیمت (`GET /api/price/iran_market/AMD_TMN`):**
   - `app/routes/prices.py` اعتبارسنجی `_validate_market_args` را رد می‌کند.
   - `resolve_symbol_category('iran_market', 'AMD_TMN')` در `app/engine/categories.py:110` دسته‌ی `'iran_market'` برمی‌گرداند.
   - `app/markets/base.py:273` درخواست را به `fetch_iran()` هدایت می‌کند.
   - `app/markets/iran.py:329-355`: `BONBAST_MAP.get('AMDTMN')` کلید `'amd1'` را برمی‌گرداند ← `resolve_direct_bonbast_bulk()` از `https://bonbast.com/json` داده می‌گیرد ← `compute_bonbast_symbol_price('AMDTMN', 'amd1', bb_map)` مقدار `amd1` را بر `BONBAST_UNIT_DIVISORS['amd1'] = 10.0` تقسیم می‌کند و قیمت **هر ۱ درام به تومان** را برمی‌گرداند.
   - نکته: `market-bridge.php` ارزهای بن‌بست را سرو نمی‌کند (فقط TSETMC و صرافی‌های رمزارز ایرانی)، بنابراین `AMD_TMN` مستقیماً از طریق اتصال سرور به `bonbast.com/json` تأمین می‌شود.
3. **ساخت و ارزیابی هشدار (`POST /api/alerts` + `checker.py`):**
   - `POST /api/alerts` نماد را با `iran_catalog.json` چک نمی‌کند؛ فقط regex نماد و صرافی را می‌سنجد.
   - `is_market_open('iran_market', 'AMD_TMN')` در `app/engine/calendar.py:273` به‌خاطر عضویت در `BONBAST_MAP` همیشه `(True, 'OPEN')` برمی‌گرداند؛ پس `checker.py` آن را مرتب با `get_cached_price('iran_market', 'AMD_TMN')` ارزیابی می‌کند.
4. **دستور راستی‌آزمایی زنده روی سرور واقعی (`server360`)** (برای اطمینان از اینکه `bonbast.com/json` کلید `amd1` با مقدار عددی معتبر برمی‌گرداند):
   ```bash
   curl -s "http://127.0.0.1:8000/api/price/iran_market/AMD_TMN" | python3 -m json.tool
   ```
   و برای بررسی مقدار خام `amd1` از بن‌بست (با هدر کلید API سرور):
   ```bash
   curl -s -H "X-API-Key: $API_KEY" "http://127.0.0.1:8000/api/bonbast" | python3 -c "import sys,json; d=json.load(sys.stdin); print({k: d.get(k) for k in ('amd1','amd2','jpy1','iqd1','usd1','last_modified')})"
   ```

### پرسش ۳: ناهمخوانی‌های واحد، برچسب و کلید بین سه منبع
1. **ین ژاپن (`JPY` — `jpy1`, مقسوم‌علیه `10.0`):**
   - قیمت محاسبه‌شده‌ی سرور: **هر ۱ ین** (`jpy1 / 10.0`).
   - `iran_catalog.json`: `"name": "Japanese Yen (10)"` و `"name_fa": "۱۰ ین ژاپن"` ← **ناهمخوان (۱۰ برابر اختلاف با قیمت سرور)**.
   - `iran_domestic_exchange.dart`: `"Japanese Yen (1 JPY)"` و `"ین ژاپن (هر ۱ ین)"` ← **همخوان با سرور**.
2. **دینار عراق (`IQD` — `iqd1`, مقسوم‌علیه `100.0`):**
   - قیمت محاسبه‌شده‌ی سرور: **هر ۱ دینار** (`iqd1 / 100.0`).
   - `iran_catalog.json`: `"name": "Iraqi Dinar (100)"` و `"name_fa": "۱۰۰ دینار عراق"` ← **ناهمخوان (۱۰۰ برابر اختلاف با قیمت سرور)**.
   - `iran_domestic_exchange.dart`: `"Iraqi Dinar (1 IQD)"` و `"دینار عراق (هر ۱ دینار)"` ← **همخوان با سرور**.
3. **درام ارمنستان (`AMD` — `amd1`, مقسوم‌علیه `10.0`):**
   - قیمت محاسبه‌شده‌ی سرور: **هر ۱ درام** (`amd1 / 10.0`).
   - `iran_catalog.json`: **اصلاً وجود ندارد**.
   - `iran_domestic_exchange.dart`: `"Armenian Dram (1 AMD)"` و `"درام ارمنستان (هر ۱ درام)"` ← **همخوان با سرور**.
4. **ناهمخوانی کلید ۴ سکه در `iran_catalog.json` با `BONBAST_MAP` (یافته‌ی مهم جانبی):**
   - در `iran_catalog.json` فیلد `symbol` برای چهار سکه برابر `AZADI`، `HALF`، `QUARTER` و `GRAM` است، در حالی که هیچ‌کدام از این ۴ رشته در `BONBAST_MAP` تعریف نشده‌اند (`BONBAST_MAP` فقط `COIN_BAHAR`/`BAHAR`، `COIN_HALF`/`HALF_COIN`/`COIN_NIM`/`NIM_SEKKEH`، `COIN_QUARTER`/`QUARTER_COIN`/`COIN_ROB`/`ROB_SEKKEH` و `COIN_GRAM`/`GRAM_COIN`/`COIN_GERAMI`/`SEKKEH_GERAMI` را می‌شناسد). یعنی هر کلاینتی که `symbol` را از `GET /api/symbols` بردارد و به `/api/price/iran_market/AZADI` (یا `HALF`/`QUARTER`/`GRAM`) بفرستد، در `BONBAST_MAP` پیدا نمی‌شود.
5. **اختلاف قالب نام‌گذاری (`/` در برابر `_`):**
   - `iran_catalog.json` ارزها را با `/` (`USD/TMN`) می‌نویسد و اپ با `_` (`USD_TMN`). به‌لطف `normalize_symbol` (که `/` و `_` را حذف می‌کند و به `USDTMN` تبدیل می‌کند)، هر دو شکل در `BONBAST_MAP` مچ می‌شوند، ولی شناسه‌ی نمایشی بین `GET /api/symbols` و اپ یکدست نیست.
6. **باگ واحد پولی برای `OUNCE` و `BITCOIN_BONBAST` در `fetch_iran`:**
   - هر دو مقدار در `bonbast.com/json` دلاری (`USD`) هستند، اما `app/markets/iran.py:347, 356` برای کل شاخه‌ی بن‌بست به‌صورت ثابت `'currency': 'TMN'` برمی‌گرداند.

### پرسش ۴: وضعیت دقیق `OUNCE`، `bitcoin` (`BITCOIN_BONBAST`)، `GOLD_USED` و `GERAM24` در هر سه فهرست

| نماد | (الف) `BONBAST_MAP` (`app/markets/iran.py`) | (ب) `iran_catalog.json` | (ج) `iran_domestic_exchange.dart` | جزئیات فنی |
|---|---|---|---|---|
| **`OUNCE`** | ✅ موجود (`OUNCE`, `GOLD_OUNCE`, `GOLDOUNCE` ← `ounce`) | ❌ ندارد | ❌ ندارد | در `CANONICAL_BONBAST_SYMBOLS` هم نیست. انس جهانی در اپ از مسیر کامودیتی جهانی (`GC=F`) سرو می‌شود. همچنین `fetch_iran` واحد آن را اشتباهاً `'TMN'` برمی‌گرداند در حالی که خروجی بن‌بست دلاری است. |
| **`bitcoin` (`BITCOIN_BONBAST`)** | ✅ موجود (`BITCOIN_BONBAST`, `BITCOINBONBAST` ← `bitcoin`) | ❌ ندارد | ❌ ندارد | در `CANONICAL_BONBAST_SYMBOLS` هم نیست. بیت‌کوین در اپ از صرافی‌های رمزارز جهانی/ایرانی سرو می‌شود. خروجی بن‌بست دلاری است اما `fetch_iran` واحد آن را `'TMN'` می‌زند. |
| **`GOLD_USED`** | ✅ موجود (`GOLD_USED`, `GOLDUSED` ← `gol18`، محاسبه: `round(val * 740 / 750)`) | ❌ ندارد | ✅ موجود (`GOLD_USED` — «طلای دست دوم (بدون اجرت)» / `تومان`) | در `CANONICAL_BONBAST_SYMBOLS` نیز هست و از ابتدا تا انتها برای کاربر فعال است. |
| **`GERAM24`** | ✅ موجود (`GERAM24`, `GOLD24` ← `gol18`، محاسبه: `round(val * 24 / 18)`) | ❌ ندارد | ✅ موجود (`GERAM24` — «طلای ۲۴ عیار (هر گرم)» / `تومان`) | در `CANONICAL_BONBAST_SYMBOLS` نیز هست و از ابتدا تا انتها برای کاربر فعال است. |
