package com.faridamp.anipricealert_native

import android.content.Context
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Registers the com.faridamp.anipricealert/app_lifecycle channel on every
 * FlutterEngine (main UI, FCM background, foreground service). This is what
 * MainActivity used to do, but only for its own engine.
 */
class AniPriceAlertNativePlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var context: Context? = null

    // FLASH-3: SOS flash pattern state (native, survives FCM isolate teardown)
    private var flashHandler: android.os.Handler? = null
    private var flashRunnable: Runnable? = null
    private var flashStopRunnable: Runnable? = null
    private var flashCameraId: String? = null

    // FLASH-3: hard ceiling — never flash longer than 10s, even if Dart dies.
    private val FLASH_HARD_CEILING_MS = 10_000L

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "com.faridamp.anipricealert/app_lifecycle")
        channel?.setMethodCallHandler(this)
        context?.let { ctx ->
            // Delay TTS init slightly so the engine is fully bound in FCM isolates
            android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
                AniPriceAlertTtsEngine.init(ctx)
            }, 500)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        context = null
        // FLASH-3: never leave the torch on when the engine goes away.
        stopFlashSOS()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "speak" -> {
                val text = call.argument<String>("text") ?: ""
                val langCode = call.argument<String>("lang") ?: "en"
                val rate = (call.argument<Double>("rate") ?: 1.0).toFloat()
                val pitch = (call.argument<Double>("pitch") ?: 1.0).toFloat()
                context?.let { ctx ->
                    AniPriceAlertTtsEngine.speak(ctx, text, langCode, rate, pitch)
                }
                result.success(true)
            }
            "stopSpeak" -> {
                AniPriceAlertTtsEngine.stop()
                result.success(true)
            }
            "playAlarm" -> {
                val soundName = call.argument<String>("sound") ?: "alarm_siren"
                val vibrate = call.argument<Boolean>("vibrate") ?: true
                val soundEnabled = call.argument<Boolean>("soundEnabled") ?: true
                val volume = (call.argument<Double>("volume") ?: 1.0).toFloat()
                context?.let { ctx ->
                    AniPriceAlertAlertPlayer.playAlarm(ctx, soundName, vibrate, volume, soundEnabled)
                }
                result.success(true)
            }
            "vibrate" -> {
                context?.let { ctx ->
                    AniPriceAlertAlertPlayer.triggerVibration(ctx)
                }
                result.success(true)
            }
            "stopAlarm" -> {
                AniPriceAlertAlertPlayer.stop(context)
                AniPriceAlertTtsEngine.stop()
                result.success(true)
            }
            "startFlashSOS" -> {
                startFlashSOS()
                result.success(true)
            }
            "stopFlashSOS" -> {
                stopFlashSOS()
                result.success(true)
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
                val langExplicit = call.argument<Boolean>("langExplicit") ?: false
                val explicitLang = call.argument<String>("lang")
                val themeOnly = call.argument<Boolean>("themeOnly") ?: false
                context?.let { ctx ->
                    val prefs = ctx.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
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

                    editor.putString("flutter.widget_alerts_json", finalJson).apply()
                    try {
                        val updateIntent = android.content.Intent("com.faridamp.anipricealert.ACTION_WIDGET_DATA_UPDATED").apply {
                            component = android.content.ComponentName(
                                ctx.packageName,
                                "com.faridamp.anipricealert.AniPriceAlertAppWidgetProvider"
                            )
                        }
                        ctx.sendBroadcast(updateIntent)
                    } catch (_: Exception) {}
                }
                result.success(true)
            }
            "shareImage" -> {
                val filePath = call.argument<String>("filePath") ?: ""
                val text = call.argument<String>("text") ?: ""
                val ctx = context
                if (ctx == null) {
                    result.success(false)
                    return
                }
                try {
                    val file = java.io.File(filePath)
                    if (!file.exists()) {
                        result.error("FILE_NOT_FOUND", "File does not exist: $filePath", null)
                        return
                    }
                    val uri = androidx.core.content.FileProvider.getUriForFile(
                        ctx,
                        "${ctx.packageName}.fileprovider",
                        file
                    )
                    val shareIntent = android.content.Intent(android.content.Intent.ACTION_SEND).apply {
                        type = "image/png"
                        putExtra(android.content.Intent.EXTRA_STREAM, uri)
                        putExtra(android.content.Intent.EXTRA_TEXT, text)
                        clipData = android.content.ClipData.newRawUri("Social Alert", uri)
                        addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    val chooser = android.content.Intent.createChooser(shareIntent, "Share Social Alert").apply {
                        addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    ctx.startActivity(chooser)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("SHARE_FAILED", e.localizedMessage, null)
                }
            }
            "openTelegramBot" -> {
                val ctx = context
                if (ctx == null) {
                    result.success(false)
                    return
                }
                val botArg = call.argument<String>("bot")?.trim()?.removePrefix("@")
                val startArg = call.argument<String>("start")?.trim()
                val cleanDomain = if (!botArg.isNullOrEmpty()) botArg else "ANIPriceAlert_bot"
                val encodedStart = if (!startArg.isNullOrEmpty()) android.net.Uri.encode(startArg) else null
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
                var opened = false
                try {
                    val tgIntent = android.content.Intent(
                        android.content.Intent.ACTION_VIEW,
                        android.net.Uri.parse(tgUrl)
                    ).apply {
                        addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    ctx.startActivity(tgIntent)
                    opened = true
                } catch (_: Exception) {
                    try {
                        val webIntent = android.content.Intent(
                            android.content.Intent.ACTION_VIEW,
                            android.net.Uri.parse(httpsUrl)
                        ).apply {
                            addCategory(android.content.Intent.CATEGORY_BROWSABLE)
                            addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        ctx.startActivity(webIntent)
                        opened = true
                    } catch (_: Exception) {}
                }
                result.success(opened)
            }
            "openExternalUrl" -> {
                val ctx = context
                val rawUrl = call.argument<String>("url")?.trim() ?: ""
                if (ctx == null || rawUrl.isEmpty()) {
                    result.success(false)
                    return
                }
                try {
                    val intent = android.content.Intent(
                        android.content.Intent.ACTION_VIEW,
                        android.net.Uri.parse(rawUrl)
                    ).apply {
                        addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    ctx.startActivity(intent)
                    result.success(true)
                } catch (_: Exception) {
                    result.success(false)
                }
            }
            else -> {
                result.notImplemented()
            }
        }
    }

    // FLASH-3: SOS flash pattern (3 short, 3 long, 3 short, repeat),
    // self-terminating after FLASH_HARD_CEILING_MS. This runs entirely on the
    // native side, so it survives the Dart isolate being torn down (FCM
    // background handler, app swiped from recents).
    private fun startFlashSOS() {
        val ctx = context ?: return
        // Restart cleanly: cancel any in-flight pattern and torch state.
        stopFlashSOS()

        val cameraManager = ctx.getSystemService(android.content.Context.CAMERA_SERVICE)
                as? android.hardware.camera2.CameraManager ?: return
        val cameraId = try {
            cameraManager.cameraIdList.firstOrNull { id ->
                val chars = cameraManager.getCameraCharacteristics(id)
                chars.get(android.hardware.camera2.CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
            }
        } catch (e: Exception) { null } ?: return

        flashCameraId = cameraId
        val handler = android.os.Handler(android.os.Looper.getMainLooper())
        flashHandler = handler

        // SOS pattern: 3 short (200ms), 3 long (600ms), 3 short (200ms).
        // Values alternate ON/OFF; the first entry is the first ON duration.
        val pattern = longArrayOf(
            200, 200, 200, 200, 200, 1000,
            600, 200, 600, 200, 600, 1000,
            200, 200, 200, 200, 200, 2000
        )
        var index = 0
        var isOn = true
        // First ON is immediate, so the torch lights up right away.
        try { cameraManager.setTorchMode(cameraId, true) } catch (_: Exception) { stopFlashSOS(); return }

        val runnable = object : Runnable {
            override fun run() {
                try {
                    index = (index + 1) % pattern.size
                    isOn = !isOn
                    cameraManager.setTorchMode(cameraId, isOn)
                    handler.postDelayed(this, pattern[index])
                } catch (e: Exception) {
                    stopFlashSOS()
                }
            }
        }
        flashRunnable = runnable
        // We already turned the torch on; schedule the first OFF transition.
        handler.postDelayed(runnable, pattern[0])

        // FLASH-3: hard ceiling — force stop after 10s no matter what.
        val stopRunnable = Runnable {
            stopFlashSOS()
        }
        flashStopRunnable = stopRunnable
        handler.postDelayed(stopRunnable, FLASH_HARD_CEILING_MS)
    }

    private fun stopFlashSOS() {
        flashRunnable?.let { flashHandler?.removeCallbacks(it) }
        flashRunnable = null
        flashStopRunnable?.let { flashHandler?.removeCallbacks(it) }
        flashStopRunnable = null
        flashHandler = null
        flashCameraId?.let { id ->
            try {
                val ctx = context ?: return@let
                val cameraManager = ctx.getSystemService(android.content.Context.CAMERA_SERVICE)
                        as? android.hardware.camera2.CameraManager
                cameraManager?.setTorchMode(id, false)
            } catch (_: Exception) {}
        }
        flashCameraId = null
    }
}