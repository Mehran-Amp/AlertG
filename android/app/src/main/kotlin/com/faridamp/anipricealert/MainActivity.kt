package com.faridamp.anipricealert

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Main Activity for ANI PriceAlert.
 * Handles App Lifecycle, Background Minification, Widget State, Native Text-To-Speech (TTS),
 * and 1-Tap Direct OEM Autostart Launchers for Xiaomi, Samsung, Huawei, Oppo, Vivo, etc.
 */
class MainActivity : FlutterActivity() {
    // Only widget/settings/activity methods live here. TTS/alarm/vibrate are
    // handled by AniPriceAlertNativePlugin on app_lifecycle (registered on every
    // engine by GeneratedPluginRegistrant), so MainActivity must NOT use that
    // channel — otherwise it overwrites the plugin handler and playAlarm/speak
    // throw MissingPluginException.
    private val WIDGET_CHANNEL = "com.faridamp.anipricealert/widget"
    private var widgetMethodChannel: MethodChannel? = null
    private var pendingWidgetAction: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // TTS init is handled by AniPriceAlertNativePlugin.onAttachedToEngine,
        // which runs on every FlutterEngine (UI + background isolates).
        captureWidgetIntent(intent, dispatchNow = false)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureWidgetIntent(intent, dispatchNow = true)
    }

    private fun captureWidgetIntent(intent: Intent?, dispatchNow: Boolean) {
        if (intent == null) return
        val isOpenPlans =
            intent.action == AniPriceAlertAppWidgetProvider.ACTION_OPEN_SUBSCRIPTION_PLANS ||
                intent.getBooleanExtra(AniPriceAlertAppWidgetProvider.EXTRA_OPEN_SUBSCRIPTION_PLANS, false)
        if (isOpenPlans) {
            pendingWidgetAction = "open_subscription_plans"
            if (dispatchNow) {
                try {
                    widgetMethodChannel?.invokeMethod("openSubscriptionPlans", null)
                } catch (_: Exception) {}
            }
            return
        }
        val isOpenCreate =
            intent.action == AniPriceAlertAppWidgetProvider.ACTION_OPEN_CREATE_ALERT ||
                intent.getBooleanExtra(AniPriceAlertAppWidgetProvider.EXTRA_OPEN_CREATE_ALERT, false)
        if (isOpenCreate) {
            pendingWidgetAction = "open_create_alert"
            if (dispatchNow) {
                try {
                    widgetMethodChannel?.invokeMethod("openCreateAlert", null)
                } catch (_: Exception) {}
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WIDGET_CHANNEL)
        widgetMethodChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumePendingWidgetAction" -> {
                    val action = pendingWidgetAction
                    pendingWidgetAction = null
                    result.success(action)
                }
                "sendToBackground" -> {
                    val moved = moveTaskToBack(true)
                    result.success(moved)
                }
                "shareImage" -> {
                    val filePath = call.argument<String>("filePath") ?: ""
                    val text = call.argument<String>("text") ?: ""
                    try {
                        val file = java.io.File(filePath)
                        if (!file.exists()) {
                            result.error("FILE_NOT_FOUND", "File does not exist: $filePath", null)
                            return@setMethodCallHandler
                        }
                        val uri = androidx.core.content.FileProvider.getUriForFile(
                            applicationContext,
                            "${applicationContext.packageName}.fileprovider",
                            file
                        )
                        val shareIntent = Intent(Intent.ACTION_SEND).apply {
                            type = "image/png"
                            putExtra(Intent.EXTRA_STREAM, uri)
                            putExtra(Intent.EXTRA_TEXT, text)
                            clipData = android.content.ClipData.newRawUri("Social Alert", uri)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        val chooser = Intent.createChooser(shareIntent, "Share Social Alert").apply {
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(chooser)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SHARE_FAILED", e.localizedMessage, null)
                    }
                }
                "shareText" -> {
                    val text = call.argument<String>("text")?.trim() ?: ""
                    val subject = call.argument<String>("subject")?.trim() ?: ""
                    if (text.isEmpty()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    try {
                        val shareIntent = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, text)
                            if (subject.isNotEmpty()) {
                                putExtra(Intent.EXTRA_SUBJECT, subject)
                            }
                        }
                        val chooserTitle = if (subject.isNotEmpty()) subject else "Share"
                        val chooser = Intent.createChooser(shareIntent, chooserTitle).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(chooser)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "openTelegramBot" -> {
                    val botArg = call.argument<String>("bot")?.trim()?.removePrefix("@")
                    val startArg = call.argument<String>("start")?.trim()
                    val domain = if (!botArg.isNullOrEmpty()) botArg else "ANIPriceAlert_bot"
                    val opened = openTelegramBotDeepLink(domain, startArg)
                    result.success(opened)
                }
                "getDeviceOemInfo" -> {
                    val family = detectOemFamily()
                    val oemIntents = buildOemAutostartIntents(family)
                    val hasExact = oemIntents.any { isIntentLaunchable(it) }
                    result.success(
                        mapOf(
                            "manufacturer" to (Build.MANUFACTURER ?: ""),
                            "brand" to (Build.BRAND ?: ""),
                            "model" to (Build.MODEL ?: ""),
                            "sdkInt" to Build.VERSION.SDK_INT,
                            "oemFamily" to family,
                            "hasExactAutostart" to hasExact
                        )
                    )
                }
                "openAutostartSettings" -> {
                    val opened = openAutostartPermissionScreen()
                    result.success(opened)
                }
                "openNotificationSettings" -> {
                    val opened = openAppNotificationSettings()
                    result.success(opened)
                }
                "openAppSettings" -> {
                    result.success(openAppDetailsSettings())
                }
                "openBatteryOptimizationSettings" -> {
                    val opened = openBrandBatteryOptimizationSettings()
                    result.success(opened)
                }
                "openExternalUrl" -> {
                    val rawUrl = call.argument<String>("url")?.trim() ?: ""
                    if (rawUrl.isEmpty()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    try {
                        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(rawUrl)).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "updateWidgetList" -> {
                    val json = call.argument<String>("json") ?: ""
                    val themeExplicit = call.argument<Boolean>("themeExplicit") ?: false
                    val explicitIsDark = call.argument<Boolean>("isDark")
                    val planExplicit = call.argument<Boolean>("planExplicit") ?: false
                    val explicitLocked = call.argument<Boolean>("widgetLocked")
                    val digitsExplicit = call.argument<Boolean>("digitsExplicit") ?: false
                    val explicitPersianDigits = call.argument<Boolean>("persianDigits")
                    val calendarExplicit = call.argument<Boolean>("calendarExplicit") ?: false
                    val explicitCalendarPref = call.argument<String>("calendarPref")
                    val hijriOffsetExplicit = call.argument<Boolean>("hijriOffsetExplicit") ?: false
                    val explicitHijriOffset = call.argument<Int>("hijriOffsetDays")
                    val secondaryCalendarsExplicit = call.argument<Boolean>("showSecondaryCalendarsExplicit") ?: false
                    val explicitShowSecondaryCalendars = call.argument<Boolean>("showSecondaryCalendars")
                    val showDateTimeExplicit = call.argument<Boolean>("showDateTimeExplicit") ?: false
                    val explicitShowDateTime = call.argument<Boolean>("showDateTime")
                    val langExplicit = call.argument<Boolean>("langExplicit") ?: false
                    val explicitLang = call.argument<String>("lang")
                    val themeOnly = call.argument<Boolean>("themeOnly") ?: false
                    val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                    val editor = prefs.edit()
                    val resolvedIsDark: Boolean = when {
                        themeExplicit && explicitIsDark != null -> {
                            editor.putBoolean("flutter.widget_is_dark", explicitIsDark)
                            explicitIsDark
                        }
                        prefs.contains("flutter.widget_is_dark") -> {
                            prefs.getBoolean("flutter.widget_is_dark", true)
                        }
                        else -> {
                            try {
                                val parsed = org.json.JSONObject(json)
                                val t = parsed.optJSONObject("theme")
                                when {
                                    t != null && t.has("isDark") -> t.optInt("isDark", 1) != 0
                                    parsed.has("isDark") -> parsed.optBoolean("isDark", true)
                                    else -> true
                                }
                            } catch (_: Exception) {
                                explicitIsDark ?: true
                            }
                        }
                    }

                    val resolvedLocked: Boolean = when {
                        planExplicit && explicitLocked != null -> {
                            editor.putBoolean("flutter.widget_plan_locked", explicitLocked)
                            explicitLocked
                        }
                        prefs.contains("flutter.widget_plan_locked") -> {
                            prefs.getBoolean("flutter.widget_plan_locked", false)
                        }
                        else -> {
                            try {
                                org.json.JSONObject(json).optBoolean("widgetLocked", false)
                            } catch (_: Exception) {
                                explicitLocked ?: false
                            }
                        }
                    }

                    val resolvedPersianDigits: Boolean = when {
                        digitsExplicit && explicitPersianDigits != null -> {
                            editor.putBoolean("flutter.widget_persian_digits", explicitPersianDigits)
                            explicitPersianDigits
                        }
                        prefs.contains("flutter.widget_persian_digits") -> {
                            prefs.getBoolean("flutter.widget_persian_digits", false)
                        }
                        else -> {
                            try {
                                org.json.JSONObject(json).optBoolean("persianDigits", false)
                            } catch (_: Exception) {
                                explicitPersianDigits ?: false
                            }
                        }
                    }

                    val resolvedCalendarPref: String = when {
                        calendarExplicit && !explicitCalendarPref.isNullOrBlank() -> {
                            editor.putString("flutter.widget_calendar_pref", explicitCalendarPref)
                            explicitCalendarPref
                        }
                        prefs.contains("flutter.widget_calendar_pref") -> {
                            prefs.getString("flutter.widget_calendar_pref", "auto") ?: "auto"
                        }
                        else -> {
                            try {
                                org.json.JSONObject(json).optString("calendarPref", "auto").ifBlank { "auto" }
                            } catch (_: Exception) {
                                explicitCalendarPref ?: "auto"
                            }
                        }
                    }

                    val resolvedHijriOffset: Int = when {
                        hijriOffsetExplicit && explicitHijriOffset != null -> {
                            val clamped = explicitHijriOffset.coerceIn(-1, 1)
                            editor.putInt("flutter.widget_hijri_offset", clamped)
                            clamped
                        }
                        prefs.contains("flutter.widget_hijri_offset") -> {
                            prefs.getInt("flutter.widget_hijri_offset", 0).coerceIn(-1, 1)
                        }
                        else -> {
                            try {
                                org.json.JSONObject(json).optInt("hijriOffsetDays", 0).coerceIn(-1, 1)
                            } catch (_: Exception) {
                                (explicitHijriOffset ?: 0).coerceIn(-1, 1)
                            }
                        }
                    }

                    val resolvedLang: String = when {
                        langExplicit && !explicitLang.isNullOrBlank() -> {
                            editor.putString("flutter.widget_lang", explicitLang)
                            explicitLang
                        }
                        prefs.contains("flutter.widget_lang") -> {
                            prefs.getString("flutter.widget_lang", "fa") ?: "fa"
                        }
                        else -> {
                            try {
                                org.json.JSONObject(json).optString("lang", "fa").ifBlank { "fa" }
                            } catch (_: Exception) {
                                explicitLang ?: "fa"
                            }
                        }
                    }

                    val resolvedShowSecondaryCalendars: Boolean = when {
                        secondaryCalendarsExplicit && explicitShowSecondaryCalendars != null -> {
                            editor.putBoolean(
                                "flutter.widget_show_secondary_calendars",
                                explicitShowSecondaryCalendars
                            )
                            explicitShowSecondaryCalendars
                        }
                        prefs.contains("flutter.widget_show_secondary_calendars") -> {
                            prefs.getBoolean("flutter.widget_show_secondary_calendars", true)
                        }
                        else -> {
                            try {
                                val parsed = org.json.JSONObject(json)
                                if (parsed.has("showSecondaryCalendars")) {
                                    parsed.optBoolean("showSecondaryCalendars", true)
                                } else {
                                    explicitShowSecondaryCalendars ?: true
                                }
                            } catch (_: Exception) {
                                explicitShowSecondaryCalendars ?: true
                            }
                        }
                    }

                    val resolvedShowDateTime: Boolean = when {
                        showDateTimeExplicit && explicitShowDateTime != null -> {
                            editor.putBoolean(
                                "flutter.widget_show_date_time",
                                explicitShowDateTime
                            )
                            explicitShowDateTime
                        }
                        prefs.contains("flutter.widget_show_date_time") -> {
                            prefs.getBoolean("flutter.widget_show_date_time", true)
                        }
                        else -> {
                            try {
                                val parsed = org.json.JSONObject(json)
                                if (parsed.has("showDateTime")) {
                                    parsed.optBoolean("showDateTime", true)
                                } else {
                                    explicitShowDateTime ?: true
                                }
                            } catch (_: Exception) {
                                explicitShowDateTime ?: true
                            }
                        }
                    }

                    val existingJson = prefs.getString("flutter.widget_alerts_json", null)
                    val finalJson = try {
                        val baseJson = if (themeOnly && !existingJson.isNullOrEmpty()) existingJson else json
                        if (baseJson.isNotEmpty()) {
                            val root = org.json.JSONObject(baseJson)
                            root.put("isDark", resolvedIsDark)
                            root.put("widgetLocked", resolvedLocked)
                            root.put("persianDigits", resolvedPersianDigits)
                            root.put("calendarPref", resolvedCalendarPref)
                            root.put("hijriOffsetDays", resolvedHijriOffset)
                            root.put("showSecondaryCalendars", resolvedShowSecondaryCalendars)
                            root.put("showDateTime", resolvedShowDateTime)
                            root.put("lang", resolvedLang)
                            if (themeOnly && json.isNotEmpty()) {
                                try {
                                    val incomingRoot = org.json.JSONObject(json)
                                    if (incomingRoot.has("upcomingEvents")) {
                                        root.put(
                                            "upcomingEvents",
                                            incomingRoot.optJSONArray("upcomingEvents") ?: org.json.JSONArray()
                                        )
                                    }
                                } catch (_: Exception) {}
                            }
                            val themeObj = root.optJSONObject("theme") ?: org.json.JSONObject()
                            themeObj.put("isDark", if (resolvedIsDark) 1 else 0)
                            root.put("theme", themeObj)
                            root.toString()
                        } else {
                            baseJson
                        }
                    } catch (_: Exception) {
                        if (themeOnly && !existingJson.isNullOrEmpty()) existingJson else json
                    }

                    editor
                        .putString("flutter.widget_alerts_json", finalJson)
                        .apply()

                    val hasExplicitSettingChange = themeExplicit ||
                        planExplicit ||
                        digitsExplicit ||
                        calendarExplicit ||
                        hijriOffsetExplicit ||
                        secondaryCalendarsExplicit ||
                        showDateTimeExplicit ||
                        langExplicit ||
                        themeOnly
                    val previousVisualSig = AniPriceAlertAppWidgetProvider.computeVisualSignature(existingJson)
                    val newVisualSig = AniPriceAlertAppWidgetProvider.computeVisualSignature(finalJson)

                    if (hasExplicitSettingChange) {
                        AniPriceAlertAppWidgetProvider.invalidateBoundState()
                        AniPriceAlertAppWidgetProvider.updateAllWidgets(this)
                    } else if (previousVisualSig != newVisualSig) {
                        AniPriceAlertAppWidgetProvider.updateAllWidgets(this)
                    }
                    result.success(true)
                }
                "updateWidget" -> {
                    val symbol = call.argument<String>("symbol") ?: "BTC/USDT"
                    val price = call.argument<String>("price") ?: "$87,420.00"
                    val change = call.argument<String>("change") ?: "+3.52% ▲"
                    val exchange = call.argument<String>("exchange") ?: "Binance • Live"
                    val status = call.argument<String>("status") ?: "⚡ Active Alerts Monitored"

                    val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                    prefs.edit()
                        .putString("flutter.widget_symbol", symbol)
                        .putString("flutter.widget_price", price)
                        .putString("flutter.widget_change", change)
                        .putString("flutter.widget_exchange", exchange)
                        .putString("flutter.widget_status", status)
                        .apply()

                    AniPriceAlertAppWidgetProvider.updateAllWidgets(this)
                    result.success(true)
                }
                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    private fun detectOemFamily(): String {
        val raw = "${Build.MANUFACTURER} ${Build.BRAND}".lowercase()
        return when {
            raw.contains("samsung") -> "samsung"
            raw.contains("xiaomi") || raw.contains("redmi") || raw.contains("poco") || raw.contains("blackshark") -> "xiaomi"
            raw.contains("huawei") || raw.contains("honor") -> "huawei"
            raw.contains("oppo") || raw.contains("realme") -> "oppo"
            raw.contains("oneplus") -> "oneplus"
            raw.contains("vivo") || raw.contains("iqoo") -> "vivo"
            raw.contains("asus") -> "asus"
            raw.contains("meizu") -> "meizu"
            raw.contains("lenovo") || raw.contains("letv") -> "lenovo"
            raw.contains("nokia") || raw.contains("hmd") -> "nokia"
            else -> "stock"
        }
    }

    private fun isIntentLaunchable(intent: Intent): Boolean {
        return try {
            val resolved = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.resolveActivity(
                    intent,
                    PackageManager.ResolveInfoFlags.of(PackageManager.MATCH_DEFAULT_ONLY.toLong())
                )
            } else {
                @Suppress("DEPRECATION")
                packageManager.resolveActivity(intent, PackageManager.MATCH_DEFAULT_ONLY)
            }
            resolved?.activityInfo?.exported == true
        } catch (_: Exception) {
            false
        }
    }

    private fun tryLaunchIntents(intents: List<Intent>): Boolean {
        for (intent in intents) {
            try {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                if (!isIntentLaunchable(intent)) continue
                startActivity(intent)
                return true
            } catch (_: Exception) {}
        }
        // Second pass without strict exported pre-check for ROMs where resolveActivity
        // omits exported flags on custom system intents.
        for (intent in intents) {
            try {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
                return true
            } catch (_: Exception) {}
        }
        return false
    }

    private fun buildOemAutostartIntents(oemFamily: String): List<Intent> {
        return when (oemFamily) {
            "samsung" -> listOf(
                // Samsung SmartManager CN exact Auto-run list
                Intent().setComponent(ComponentName("com.samsung.android.sm_cn", "com.samsung.android.sm.ui.ram.AutoRunActivity")),
                // Samsung One UI 4/5/6/7 Background usage limits / Sleeping & Never sleeping apps
                Intent().setComponent(ComponentName("com.samsung.android.lool", "com.samsung.android.sm.battery.ui.usage.UnusedAppActivity")),
                Intent().setComponent(ComponentName("com.samsung.android.lool", "com.samsung.android.sm.ui.battery.AppSleepListActivity")),
                Intent().setComponent(ComponentName("com.samsung.android.lool", "com.samsung.android.sm.battery.ui.BatteryActivity")),
                Intent().setComponent(ComponentName("com.samsung.android.lool", "com.samsung.android.sm.ui.battery.BatteryActivity")),
                Intent().setComponent(ComponentName("com.samsung.android.sm", "com.samsung.android.sm.ui.battery.BatteryActivity")),
                Intent().setComponent(ComponentName("com.samsung.android.sm_cn", "com.samsung.android.sm.ui.battery.BatteryActivity")),
                Intent().setComponent(ComponentName("com.samsung.android.lool", "com.samsung.android.sm.ui.dashboard.SmartManagerDashBoardActivity")),
                Intent().setComponent(ComponentName("com.samsung.android.sm", "com.samsung.android.sm.app.dashboard.SmartManagerDashBoardActivity"))
            )
            "xiaomi" -> listOf(
                Intent().setComponent(ComponentName("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity")).apply {
                    putExtra("extra_pkgname", packageName)
                },
                Intent().setComponent(ComponentName("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartActivity")),
                Intent("miui.intent.action.OP_AUTO_START").addCategory(Intent.CATEGORY_DEFAULT),
                Intent().setComponent(ComponentName("com.miui.securitycenter", "com.miui.permcenter.permissions.PermissionsEditorActivity")).apply {
                    putExtra("extra_pkgname", packageName)
                }
            )
            "huawei" -> listOf(
                Intent().setComponent(ComponentName("com.huawei.systemmanager", "com.huawei.systemmanager.appcontrol.activity.StartupAppControlActivity")),
                Intent().setComponent(ComponentName("com.hihonor.systemmanager", "com.hihonor.systemmanager.appcontrol.activity.StartupAppControlActivity")),
                Intent().setComponent(ComponentName("com.huawei.systemmanager", "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity")),
                Intent().setComponent(ComponentName("com.hihonor.systemmanager", "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity")),
                Intent().setComponent(ComponentName("com.huawei.systemmanager", "com.huawei.systemmanager.optimize.process.ProtectActivity"))
            )
            "oppo" -> listOf(
                Intent().setComponent(ComponentName("com.coloros.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity")),
                Intent().setComponent(ComponentName("com.coloros.safecenter", "com.coloros.safecenter.startupapp.StartupAppListActivity")),
                Intent().setComponent(ComponentName("com.oplus.battery", "com.oplus.powermanager.fuelgaue.PowerUsageModelActivity")),
                Intent().setComponent(ComponentName("com.oppo.safe", "com.oppo.safe.permission.startup.StartupAppListActivity")),
                Intent().setComponent(ComponentName("com.coloros.oppoguardelf", "com.coloros.powermanager.fuelgaue.PowerUsageModelActivity"))
            )
            "oneplus" -> listOf(
                Intent().setComponent(ComponentName("com.oneplus.security", "com.oneplus.security.chainlaunch.view.ChainLaunchAppListAct")),
                Intent().setComponent(ComponentName("com.oplus.battery", "com.oplus.powermanager.fuelgaue.PowerUsageModelActivity")),
                Intent().setComponent(ComponentName("com.coloros.safecenter", "com.coloros.safecenter.startupapp.StartupAppListActivity"))
            )
            "vivo" -> listOf(
                Intent().setComponent(ComponentName("com.vivo.permissionmanager", "com.vivo.permissionmanager.activity.BgStartUpManagerActivity")),
                Intent().setComponent(ComponentName("com.iqoo.secure", "com.iqoo.secure.ui.phoneoptimize.BgStartUpManager")),
                Intent().setComponent(ComponentName("com.iqoo.secure", "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity")),
                Intent().setComponent(ComponentName("com.vivo.abe", "com.vivo.applicationbehaviorengine.ui.ExcessivePowerManagerActivity"))
            )
            "asus" -> listOf(
                Intent().setComponent(ComponentName("com.asus.mobilemanager", "com.asus.mobilemanager.autostart.AutoStartActivity")),
                Intent().setComponent(ComponentName("com.asus.mobilemanager", "com.asus.mobilemanager.powersaver.PowerSaverSettings"))
            )
            "meizu" -> listOf(
                Intent().setComponent(ComponentName("com.meizu.safe", "com.meizu.safe.permission.SmartBGActivity")),
                Intent("com.meizu.safe.security.SHOW_APPSEC").apply {
                    addCategory(Intent.CATEGORY_DEFAULT)
                    putExtra("packageName", packageName)
                }
            )
            "lenovo" -> listOf(
                Intent().setComponent(ComponentName("com.lenovo.security", "com.lenovo.security.purebackground.PureBackgroundActivity"))
            )
            "nokia" -> listOf(
                Intent().setComponent(ComponentName("com.evenwell.powersaving.g3", "com.evenwell.powersaving.g3.exception.PowerSaverExceptionActivity"))
            )
            else -> emptyList()
        }
    }

    private fun openAppDetailsSettings(): Boolean {
        return try {
            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.parse("package:$packageName")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openAppNotificationSettings(): Boolean {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(intent)
                return true
            }
        } catch (_: Exception) {}
        return openAppDetailsSettings()
    }

    private fun openBrandBatteryOptimizationSettings(): Boolean {
        val family = detectOemFamily()

        // 1. Xiaomi / MIUI / HyperOS: exact per-app Battery Saver screen ("No restrictions")
        if (family == "xiaomi") {
            val miuiBatteryIntents = listOf(
                Intent().setComponent(ComponentName("com.miui.powerkeeper", "com.miui.powerkeeper.ui.HiddenAppsConfigActivity")).apply {
                    putExtra("package_name", packageName)
                    putExtra("package_label", applicationInfo.loadLabel(packageManager).toString())
                }
            )
            if (tryLaunchIntents(miuiBatteryIntents)) return true
        }

        // 2. Direct 1-tap system dialog if not yet exempted from Doze
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            try {
                val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                if (pm != null && !pm.isIgnoringBatteryOptimizations(packageName)) {
                    val directReq = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                        data = Uri.parse("package:$packageName")
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(directReq)
                    return true
                }
            } catch (_: Exception) {}
        }

        // 3. Samsung / Stock Android: open App Details (where Battery -> Unrestricted is 1 tap)
        //    or global Battery Optimization settings list
        if (family == "samsung") {
            if (openAppDetailsSettings()) return true
        }

        try {
            val intent = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            return true
        } catch (_: Exception) {}

        return openAppDetailsSettings()
    }

    private fun openAutostartPermissionScreen(): Boolean {
        val family = detectOemFamily()
        val brandIntents = buildOemAutostartIntents(family)
        if (brandIntents.isNotEmpty() && tryLaunchIntents(brandIntents)) {
            return true
        }

        // Fallback: App Details Settings page (directly opens ANI PriceAlert -> Battery -> Unrestricted)
        return openAppDetailsSettings()
    }

    private fun openTelegramBotDeepLink(
        domain: String = "ANIPriceAlert_bot",
        startParam: String? = null
    ): Boolean {
        val cleanDomain = domain.trim().removePrefix("@").ifEmpty { "ANIPriceAlert_bot" }
        val cleanStart = startParam?.trim()
        val encodedStart = if (!cleanStart.isNullOrEmpty()) Uri.encode(cleanStart) else null
        val tgUrl = if (encodedStart != null) {
            "tg://resolve?domain=$cleanDomain&start=$encodedStart"
        } else {
            "tg://resolve?domain=$cleanDomain"
        }
        val httpsUrl = if (encodedStart != null) {
            "https://t.me/$cleanDomain?start=$encodedStart"
        } else {
            "https://t.me/$cleanDomain"
        }
        // 1. Prioritize native Telegram protocol deep link so Telegram opens directly.
        try {
            val tgIntent = Intent(Intent.ACTION_VIEW, Uri.parse(tgUrl)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(tgIntent)
            return true
        } catch (_: Exception) {
            // 2. Fallback: open system default browser without forcing Google Chrome or chooser.
            try {
                val webIntent = Intent(Intent.ACTION_VIEW, Uri.parse(httpsUrl)).apply {
                    addCategory(Intent.CATEGORY_BROWSABLE)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(webIntent)
                return true
            } catch (_: Exception) {
                return false
            }
        }
    }
}
