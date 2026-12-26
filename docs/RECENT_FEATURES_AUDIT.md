# گزارش ممیزی قابلیت‌های اخیر (Recent Features Technical Audit)

**تاریخ تهیه گزارش:** ۲۰۲۶-۱۲-۰۴  
**هدف:** بررسی فنی و دقیق سه قابلیت ۱) «حالت سکوت» (Silent Mode)، ۲) «اشتراک و پلن‌ها» (Subscription & Plans) و ۳) «فاصله‌ی روزانه‌ی هشدار بورس» (Bourse Daily Interval - `bb5578c`) بدون هیچ‌گونه تغییر در کدهای اجرایی.

---

## ۱. قابلیت «حالت سکوت» (Silent Mode)

### ۱.۱. عملکرد دقیق (فقط اپ؟ FCM و اعلان محلی؟ صدا؟ تلگرام؟)
- **ذخیره‌سازی و معماری (۱۰۰٪ محلی روی گوشی / بدون بار روی سرور):**
  - با فعال‌سازی حالت سکوت (بازه **۱ تا ۱۲ ساعت**)، فقط یک تایم‌استمپ UTC به نام `silentModeUntilUtc` در فایل محلی `<ApplicationDocumentsDirectory>/settings.json` ذخیره می‌شود.
  - **هیچ درخواستی (HTTP / WebSocket) به سرور ارسال نمی‌شود** و تنظیمات فردی هیچ‌کدام از آلارم‌ها (`soundEnabled`, `vibrationEnabled`, `ttsEnabled`, `flashEnabled`) دست‌کاری نمی‌شود.
  - پس از رسیدن زمان فعلی به `silentModeUntilUtc`، وضعیت `isSilentModeActive` و `AppSettings.isSilentUntilMapActive(masterJson)` به‌طور خودکار `false` شده و اپ بدون نیاز به اکشن، به حالت عادی برمی‌گردد. همچنین در زمان فعال بودن، لمس مجدد دکمه هدر **با یک لمس (`disableSilentMode`)** بلافاصله آن را خاموش می‌کند.

- **تأثیر روی انواع کانال‌های دریافت اعلان در گوشی (FCM، وب‌سوکت، اسکجولر محلی، یادآور رویدادها):**
  - تمامی مسیرهای نمایش اعلان در اپ شامل:
    1. **اسکجولر محلی (`SchedulerService`)**
    2. **پوش ناتیفیکیشن ابری سرور (`FCMNotificationService.handleAlertDataMap` — چه در Foreground و چه در ایزولیت Background/Killed)**
    3. **ارتباط آنی وب‌سوکت (`WebSocketClientService` -> `handleAlertDataMap`)**
    4. **یادآور تقویم اقتصادی (`EventReminderService`)**
    همگی در نهایت متد `NotificationService.enqueueCriticalAlert` (و `showCriticalAlert`) را صدا می‌زنند.
  - `NotificationService` در هر ایزولیت، فایل `settings.json` را از دیسک می‌خواند (`loadMasterSettingsFromDisk`) و با `AppSettings.isSilentUntilMapActive(master)` وضعیت سکوت را بررسی می‌کند.
  - **وقتی حالت سکوت فعال است (`isSilentMode == true`):**
    - **بنر ناتیفیکیشن تصویری (Visual Notification Banner):** **همچنان نمایش داده می‌شود** (`_plugin.show(...)` روی کانال بی‌صدا `alarmer_channel_silent_voice_v5`)، لاگ در تاریخچه اعلان‌ها ثبت می‌شود و ACK تحویل به سرور (`DeliveryAckService`) نیز به روال عادی ارسال می‌گردد تا سرور پیام را گم‌شده تلقی نکند.
    - **صدا (`effSound`):** کاملاً `false` می‌شود (متد بومی `playAlarm` و صدای سیستم iOS/Android اجرا نمی‌شوند).
    - **ویبره (`effVibration`):** کاملاً `false` می‌شود (نه ویبره موتور بومی `playAlarm` و نه `HapticFeedback.heavyImpact` اجرا نمی‌شوند).
    - **خوانش صوتی گویا (`effTts`):** کاملاً `false` می‌شود (`_enqueueSpeech` اصلاً فراخوانی نمی‌شود).
    - **فلش دوربین و چراغ LED (`effFlash`):** کاملاً `false` می‌شود (`startFlashSOS` و `enableLights` غیرفعال می‌شوند).
  - **استثنای تست دستی زنگ در تنظیمات:** در صفحه تنظیمات صدای زنگ (`alarm_sound_settings_page.dart`)، متد `_testAlarm` پارامتر `respectSilentMode: false` را پاس می‌دهد تا اگر کاربر خودش دستی دکمه پیش‌نمایش زنگ را زد، صدای زنگ را بشنود.

- **تأثیر روی تلگرام (Telegram Bot):**
  - **هیچ تأثیری روی ارسال پیام‌های تلگرام ندارد.** از آنجا که حالت سکوت طبق طراحی ۱۰۰٪ محلی و بدون ارتباط با سرور است و پیام‌های تلگرام مستقیماً از سمت سرور پایتون (`app/notifier/telegram.py`) به چت کاربر ارسال می‌شوند، پیام‌های تلگرام طبق تنظیمات تلگرام کاربر ارسال خواهند شد و حالت سکوت فقط خروجی صوتی/حرکتی/نوری خودِ گوشی را ساکت می‌کند.

### ۱.۲. فایل‌های درگیر در «حالت سکوت»
1. `lib/features/settings/models/app_settings.dart` — فیلد `silentModeUntilUtc`، متدهای `isSilentModeActiveAt`، `isSilentModeActive`، `silentModeRemainingAt`، `isSilentUntilMapActive` و سریال‌سازی JSON.
2. `lib/features/settings/services/settings_service.dart` — متدهای `enableSilentMode({required int hours, DateTime? nowUtc})` (محدود به ۱..۱۲ ساعت) و `disableSilentMode()`.
3. `lib/features/notifications/services/notification_service.dart` — گیت اصلی اعمال سکوت در `enqueueCriticalAlert` و `showCriticalAlert` با پارامتر `respectSilentMode = true`.
4. `lib/features/settings/pages/subpages/alarm_sound_settings_page.dart` — ارسال `respectSilentMode: false` هنگام تست دستی زنگ در تنظیمات.
5. `lib/features/watchlist/pages/watchlist_page.dart` — حذف هدر قدیمی (`Icons.alarm_on_rounded` و عنوان `My Alerts`) از `AppBar.title` و جایگزینی با `_buildSilentModeHeaderControl` (نمایش وضعیت، شمارش معکوس زنده، خاموش شدن با یک لمس) و شیت انتخاب زمان ۱ تا ۱۲ ساعت (`_showSilentModeDurationSheet`).
6. `lib/core/localization/locales/{fa,en,ar,tr,de,es,fr,ru,zh,ckb}.dart` — ۹ کلید ترجمه `silent_mode_*` در هر ۱۰ زبان.
7. `test/silent_mode_test.dart` — تست‌های واحد، سرویس، گیت ناتیفیکیشن، ویجت `WatchlistPage` و برابری کلیدهای ۱۰ زبان.

---

## ۲. قابلیت «اشتراک و پلن‌ها» (Subscription & Plans)

### ۲.۱. آیا فقط رشته‌های ترجمه است یا منطق محدودیت و پرداخت هم دارد؟
این بخش **صرفاً رشته‌های ترجمه نیست**؛ یک زیرساخت کامل مدل، موتور قوانین محدودیت (Entitlement & Policy Engine)، رابط کاربری مقایسه پلن‌ها، قفل ویجت اندروید و آداپتور درگاه‌های استور است، اما **قفل محدودیت‌ها (Paywall Enforcement) و SDKهای پرداخت استورها در حال حاضر پشت فلگ کامپایل غیرفعال (Pending Store Activation) هستند**:

1. **مدل کامل پلن‌ها و ماتریس دسترسی (`lib/features/subscription/models/subscription_tier.dart`):**
   - سه سطح `SubscriptionTier.free`، `SubscriptionTier.plus` و `SubscriptionTier.premium` به همراه ۵ کانال توزیع `StoreChannel` (`cafeBazaar`, `myket`, `googlePlay`, `appStore`, `direct`) و کلاس `SubscriptionSnapshot` (محاسبه انقضای UTC و بازگشت خودکار به `free`).
   - ماتریس دقیق `PlanEntitlements`:
     - **Free:** حداکثر ۵ آلارم فعال، فقط تک‌باره (One-Shot)، حداقل بازه ۵ دقیقه کریپتو / ۱۵ دقیقه غیرکریپتو، بدون تلگرام، بدون یادآور رویداد، ویجت صفحه اصلی قفل، ۲ تم پایه.
     - **Plus:** حداکثر ۲۵ آلارم فعال، تکرارشونده نامحدود، حداقل ۳۰ ثانیه کریپتو / ۳ دقیقه غیرکریپتو، زنگ دلخواه و مجزای سقف/کف، تلگرام، تا ۳ یادآور رویداد، ویجت زنده باز، هر ۱۰ تم.
     - **Premium:** حداکثر ۵۰ آلارم فعال، + کانال دوطرفه دائمی (Dual-Active) / صف خرید و فروش بورس / حجم / ماکرو، حداقل ۲ ثانیه کریپتو (وب‌سوکت) / ۳ دقیقه غیرکریپتو، + خوانش صوتی TTS و فلاش SOS، تلگرام + Fallback خودکار FCM، یادآور رویداد نامحدود، ویجت زنده باز، هر ۱۰ تم.

2. **موتور سیاست‌گذاری، محدودیت و تنزل پلن (`lib/features/subscription/services/subscription_policy.dart`):**
   - متدهای کامل بررسی مجوز ساخت/فعال‌سازی آلارم (`checkCreateOrEnableAlert`)، بررسی تلگرام (`checkTelegram`)، یادآور رویداد (`checkAddEventReminder`)، ویجت (`checkHomeWidget`) و پالت تم (`checkThemePalette`).
   - منطق کامل تنزل پلن (`applyDowngradePolicy`): در صورت انقضای اشتراک، هیچ آلارمی حذف نمی‌شود بلکه آلارم‌های مازاد بر سقف یا ناسازگار با پلن پایین‌تر فقط `isActive = false` (متوقف) می‌شوند.
   - **وضعیت فعلی اعمال محدودیت در اپ (`kSubscriptionPaywallEnforced`):**
     - در بالای `subscription_policy.dart` ثابت زیر تعریف شده است:
       ```dart
       const bool kSubscriptionPaywallEnforced =
           bool.fromEnvironment('ENFORCE_SUBSCRIPTION', defaultValue: false);
       ```
     - یعنی به صورت پیش‌فرض (`defaultValue: false`) محدودیت‌ها روی کاربر فعلی قفل نمی‌شوند تا زمانی که اپ با `--dart-define=ENFORCE_SUBSCRIPTION=true` بیلد شود (یا در تست‌ها `enforceOverride: true` داده شود).
     - **نکته مهم درباره ویجت صفحه اصلی:** سرویس `NativeWidgetSyncService` وضعیت `widgetLocked` را بر اساس `SubscriptionPolicy.checkHomeWidget(tier)` به کدهای Kotlin (`AniPriceAlertAppWidgetProvider.kt` و `AniPriceAlertBentoWidgetProvider.kt`) می‌فرستد؛ وقتی فلگ `ENFORCE_SUBSCRIPTION=true` باشد و پلن کاربر `free` باشد، ویجت اندروید نمای قفل نمایش می‌دهد و با لمس آن از طریق متد `openSubscriptionPlans` در `MainActivity.kt` و `app_shell.dart` مستقیماً صفحه `SubscriptionPlansPage` را باز می‌کند.

3. **وضعیت پرداخت استورها (`lib/features/subscription/services/billing_adapter.dart`):**
   - کاتالوگ SKUها (`anipricealert_plus_monthly`, `anipricealert_plus_yearly`, `anipricealert_premium_monthly`, `anipricealert_premium_yearly`) و کلاس‌های آداپتور برای **کافه‌بازار (`CafeBazaarBillingAdapter`)، مایکت (`MyketBillingAdapter`)، گوگل‌پلی (`GooglePlayBillingAdapter`) و اپ‌استور (`AppStoreBillingAdapter`)** پیاده‌سازی شده‌اند.
   - اما همه آن‌ها فعلاً از `_PendingStoreBillingAdapter` ارث‌بری می‌کنند (`isConfigured => false`) و هنگام زدن دکمه خرید یا بازیابی، به جای جعل خرید، وضعیت صادقانه `PurchaseStatus.unavailable` برمی‌گردانند و صفحه `SubscriptionPlansPage` اسنک‌بار «درگاه پرداخت {store} همزمان با انتشار در استور فعال می‌شود» را نمایش می‌دهد.

### ۲.۲. فایل‌های درگیر در «اشتراک و پلن‌ها»
- `lib/features/subscription/models/subscription_tier.dart`
- `lib/features/subscription/services/subscription_policy.dart`
- `lib/features/subscription/services/billing_adapter.dart`
- `lib/features/subscription/pages/subscription_plans_page.dart`
- `lib/features/settings/models/app_settings.dart` و `lib/features/settings/services/settings_service.dart` (ذخیره `subscriptionTier`, `subscriptionExpiresAtUtc`, `subscriptionStoreChannel`)
- `lib/core/services/native_widget_sync_service.dart`، `lib/app/navigation/app_shell.dart` و ویجت‌های Kotlin اندروید (همگام‌سازی قفل ویجت و دیپ‌لینک به صفحه اشتراک)
- `test/subscription_tiers_test.dart`

---

## ۳. فاصله‌ی روزانه‌ی هشدار بورس (`bb5578c`) — تغییر در منطق سرور یا فقط UI؟

### ۳.۱. آیا منطق سرور تغییر کرده یا فقط UI/کلاینت؟
**هیچ تغییری در کد یا منطق سرور پایتون داده نشده است**؛ تغییر صرفاً در **فرم و مدل سمت فلاتر (UI و تبدیل واحد به ثانیه)** بوده است، زیرا سرور از قبل به‌صورت ذاتی از بازه‌های روزانه (بر حسب ثانیه تا ۷ روز) پشتیبانی می‌کرد.

### ۳.۲. جزئیات فنی سمت کلاینت و سمت سرور
1. **آنچه در سمت فلاتر (UI و فرم بورس) انجام شده است:**
   - در `lib/features/iran_bourse/alerts/bourse_alert_form_page.dart`، واحد زمانی `BourseIntervalUnit.days` (کلید سگمنت `Key('bourse_unit_seg_days')` با برچسب «روز») در کنار «دقیقه» و «ساعت» قرار دارد.
   - وقتی کاربر واحد «روز» را انتخاب می‌کند، مقدار ورودی در `86400` ثانیه ضرب می‌شود (`value * 86400`) و در فیلد استاندارد `checkIntervalSeconds` مدل `AlertRule` و پیلود ارسالی به سرور (`check_interval_seconds`) قرار می‌گیرد.
   - هنگام باز کردن فرم در حالت **ویرایش (Edit Mode)**، اگر `rule.checkIntervalSeconds >= 86400 && rule.checkIntervalSeconds % 86400 == 0` باشد، فرم به‌طور خودکار واحد سگمنت را روی `BourseIntervalUnit.days` و عدد را روی `checkIntervalSeconds ~/ 86400` تنظیم می‌کند.
   - در کارت‌های صفحه آلارم‌ها (`watchlist_page.dart` متد `_formatInterval`) نیز اگر `seconds >= 86400 && seconds % 86400 == 0` باشد، برچسب تایمر به‌صورت `{d} روز` / `{d} Days` نمایش داده می‌شود.

2. **نحوه رفتار سرور پایتون با `check_interval_seconds = 86400` (بدون تغییر کد سرور):**
   - **اعتبارسنجی و سقف مجاز سرور (`app/security.py` خط ۱۰۷):**
     تابع `_clamp_interval(value, exchange)` در سرور از قبل مقدار `check_interval_seconds` را در بازه `max(min_interval, min(86400 * 7, v))` (از ۱۸۰ ثانیه تا حداکثر **۷ روز = ۶۰۴,۸۰۰ ثانیه**) می‌پذیرد:
     - بنابراین برای **۱ تا ۷ روز (`86400` تا `604800` ثانیه)**، سرور مقدار ارسالی اپ را عیناً و بدون تغییر ذخیره و اجرا می‌کند.
     - *(نکته ظریف فنی)*: در فرم فلاتر (`bourse_alert_form_page.dart` خط ۲۴۳ و ۲۵۷) سقف استپر برای واحد روز `30` روز (`86400 * 30`) گذاشته شده است، در حالی که سرور در `app/security.py` مقادیر بالای ۷ روز را روی **حداکثر ۷ روز (`86400 * 7`)** کلمپ (Clamp) می‌کند.
   - **ارزیابی اولین بار پس از ساخت آلارم (`app/engine/checker.py` خط ۲۰۵):**
     هنگام ثبت اولیه آلارم، سرور `alert.last_checked_at = current_time - max(0, alert.check_interval_seconds - 5)` را ست می‌کند تا اولین بررسی ۵ ثانیه بعد از ساخت انجام شود (نه اینکه کاربر ۲۴ ساعت برای اولین چک منتظر بماند).
   - **چرخه بررسی و کول‌داون تکرار (`app/engine/checker.py` خطوط ۳۶۸ و ۵۷۷):**
     پس از هر بررسی، شرط `(current_time - a.last_checked_at) >= a.check_interval_seconds` (در صورت باز بودن بازار `is_market_open`) و در حالت تکرارشونده `min_cooldown = max(30.0, float(alert.check_interval_seconds))` باعث می‌شود سرور دقیقاً هر ۲۴ ساعت (۸۶,۴۰۰ ثانیه) یک‌بار شرط را بررسی یا مجدداً تریگر کند.
   - **پیام تلگرام سرور (`app/notifier/telegram.py` خطوط ۲۱۶–۲۱۷):**
     فرمت‌کننده تلگرام در سرور نیز از قبل شرط `if interval_sec >= 86400 and interval_sec % 86400 == 0: features.append(f"⏱️ {interval_sec // 86400}d")` را دارد.
