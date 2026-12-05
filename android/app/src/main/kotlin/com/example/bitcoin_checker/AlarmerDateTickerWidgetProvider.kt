package com.example.bitcoin_checker

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.text.SpannableString
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews

/**
 * Home Screen Widget 5: Dedicated Clock & Single-Line Date Hero Card + Scrollable Uniform-Height Market Ticker Widget.
 *
 * - Top separate card displays a large, auto-updating system `TextClock` on the left and
 *   Today's Weekday + Date on a single larger readable line on the right (matching user's calendar
 *   setting: `auto` / `jalali` / `gregorian` / `hijri` + Hijri offset).
 * - Below the Clock & Date frame, displays all active alerts in a scrollable ListView where every
 *   row shares the exact same minimal height while preserving current symbol/price/badge font sizes.
 * - Zero extra server load: shares the single cached `flutter.widget_alerts_json` and global 60s cooldown.
 */
class AlarmerDateTickerWidgetProvider : AppWidgetProvider() {

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            ACTION_DATE_TICKER_REFRESH -> {
                if (AlarmerAppWidgetProvider.isWidgetLocked(context)) {
                    AlarmerAppWidgetProvider.updateAllWidgets(context)
                    return
                }
                val cooldownSec = AlarmerAppWidgetProvider.remainingManualCooldownSec(context)
                if (cooldownSec > 0) {
                    showCooldownHint(context)
                    return
                }
                setRefreshingState(context, true)
                val pendingResult = goAsync()
                Thread {
                    try {
                        AlarmerAppWidgetProvider.refreshPricesInBackground(context, isManual = true)
                    } catch (_: Exception) {
                    } finally {
                        AlarmerAppWidgetProvider.updateAllWidgets(context)
                        try {
                            pendingResult.finish()
                        } catch (_: Exception) {}
                    }
                }.start()
            }
            Intent.ACTION_DATE_CHANGED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            AlarmerAppWidgetProvider.ACTION_WIDGET_DATA_UPDATED -> {
                updateAllWidgets(context)
            }
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            updateAppWidget(context, appWidgetManager, appWidgetId)
        }
        if (AlarmerAppWidgetProvider.shouldAutoRefresh(context)) {
            val pendingResult = try {
                goAsync()
            } catch (_: Exception) {
                null
            }
            if (pendingResult != null) {
                Thread {
                    try {
                        AlarmerAppWidgetProvider.refreshPricesInBackground(context, isManual = false)
                    } catch (_: Exception) {
                    } finally {
                        AlarmerAppWidgetProvider.updateAllWidgets(context)
                        try {
                            pendingResult.finish()
                        } catch (_: Exception) {}
                    }
                }.start()
            }
        }
    }

    companion object {
        const val ACTION_DATE_TICKER_REFRESH = "com.example.bitcoin_checker.ACTION_DATE_TICKER_REFRESH"
        private const val REQUEST_CODE_BASE = 500000

        private fun setRefreshingState(context: Context, refreshing: Boolean) {
            try {
                val manager = AppWidgetManager.getInstance(context)
                val ids = manager.getAppWidgetIds(
                    ComponentName(context, AlarmerDateTickerWidgetProvider::class.java)
                )
                if (ids != null && ids.isNotEmpty()) {
                    for (id in ids) {
                        val views = RemoteViews(context.packageName, R.layout.alarmer_date_ticker_widget_layout)
                        views.setTextViewText(R.id.dt_refresh_btn, if (refreshing) "…" else "⟳")
                        manager.partiallyUpdateAppWidget(id, views)
                    }
                }
            } catch (_: Exception) {}
        }

        private fun showCooldownHint(context: Context) {
            try {
                val manager = AppWidgetManager.getInstance(context)
                val ids = manager.getAppWidgetIds(
                    ComponentName(context, AlarmerDateTickerWidgetProvider::class.java)
                )
                if (ids != null && ids.isNotEmpty()) {
                    for (id in ids) {
                        val views = RemoteViews(context.packageName, R.layout.alarmer_date_ticker_widget_layout)
                        views.setTextViewText(R.id.dt_refresh_btn, "⏳")
                        manager.partiallyUpdateAppWidget(id, views)
                    }
                    Handler(Looper.getMainLooper()).postDelayed({
                        setRefreshingState(context, false)
                    }, 1500L)
                }
            } catch (_: Exception) {}
        }

        fun updateAllWidgets(context: Context) {
            try {
                val manager = AppWidgetManager.getInstance(context)
                val ids = manager.getAppWidgetIds(
                    ComponentName(context, AlarmerDateTickerWidgetProvider::class.java)
                )
                if (ids != null && ids.isNotEmpty()) {
                    for (id in ids) {
                        updateAppWidget(context, manager, id)
                    }
                    manager.notifyAppWidgetViewDataChanged(ids, R.id.dt_listview)
                }
            } catch (_: Exception) {}
        }

        fun updateAppWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int
        ) {
            try {
                val views = RemoteViews(context.packageName, R.layout.alarmer_date_ticker_widget_layout)

                val refreshIntent = Intent(context, AlarmerDateTickerWidgetProvider::class.java).apply {
                    action = ACTION_DATE_TICKER_REFRESH
                }
                val refreshPending = PendingIntent.getBroadcast(
                    context,
                    REQUEST_CODE_BASE + 1,
                    refreshIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setOnClickPendingIntent(R.id.dt_refresh_btn, refreshPending)

                val addIntent = Intent(context, MainActivity::class.java).apply {
                    action = AlarmerAppWidgetProvider.ACTION_OPEN_CREATE_ALERT
                    putExtra(AlarmerAppWidgetProvider.EXTRA_OPEN_CREATE_ALERT, true)
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP
                }
                val addPending = PendingIntent.getActivity(
                    context,
                    REQUEST_CODE_BASE + 2,
                    addIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setOnClickPendingIntent(R.id.dt_add_btn, addPending)
                views.setOnClickPendingIntent(R.id.dt_empty_cta, addPending)

                val openAppIntent = Intent(context, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP
                }
                val openAppPending = PendingIntent.getActivity(
                    context,
                    REQUEST_CODE_BASE + 3,
                    openAppIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setOnClickPendingIntent(R.id.dt_clock_date_card, openAppPending)
                views.setOnClickPendingIntent(R.id.dt_sub_meta, openAppPending)
                views.setOnClickPendingIntent(R.id.dt_live_dot, openAppPending)

                val (isDark, root, activeItems) = MarketWidgetSupport.readThemeAndPayload(context)
                val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                val usePersianDigits = try {
                    if (prefs.contains("flutter.widget_persian_digits")) {
                        prefs.getBoolean("flutter.widget_persian_digits", false)
                    } else {
                        root?.optBoolean("persianDigits", false) ?: false
                    }
                } catch (_: Exception) {
                    false
                }
                val lang = try {
                    if (prefs.contains("flutter.widget_lang")) {
                        prefs.getString("flutter.widget_lang", "fa")?.ifBlank { "fa" } ?: "fa"
                    } else {
                        root?.optString("lang", "fa")?.ifBlank { "fa" } ?: "fa"
                    }
                } catch (_: Exception) {
                    "fa"
                }
                val lastUpdated = root?.optString("lastUpdated", "").orEmpty()
                val fullDateText = AlarmerCalendarHelper.formatTodayTitle(context, root)

                // Theme styling
                views.setInt(
                    R.id.dt_root,
                    "setBackgroundResource",
                    if (isDark) R.drawable.widget_background_dark else R.drawable.widget_background_light
                )
                views.setInt(
                    R.id.dt_clock_date_card,
                    "setBackgroundResource",
                    if (isDark) R.drawable.widget_clock_card_dark else R.drawable.widget_clock_card_light
                )
                views.setInt(
                    R.id.dt_clock_divider,
                    "setBackgroundColor",
                    if (isDark) 0xFF26354F.toInt() else 0xFFCBD5E1.toInt()
                )
                views.setInt(
                    R.id.dt_add_btn,
                    "setBackgroundResource",
                    if (isDark) R.drawable.widget_add_pill_dark else R.drawable.widget_add_pill_light
                )
                views.setInt(
                    R.id.dt_refresh_btn,
                    "setBackgroundResource",
                    if (isDark) R.drawable.widget_live_pill_dark else R.drawable.widget_live_pill_light
                )

                val primaryColor = if (isDark) 0xFFF8FAFC.toInt() else 0xFF0F172A.toInt()
                val secondaryColor = if (isDark) 0xFF94A3B8.toInt() else 0xFF64748B.toInt()
                val liveColor = if (isDark) 0xFF10B981.toInt() else 0xFF059669.toInt()
                val addColor = if (isDark) 0xFF38BDF8.toInt() else 0xFF0284C7.toInt()

                views.setTextColor(R.id.dt_clock, primaryColor)
                views.setTextColor(R.id.dt_date_title, primaryColor)
                views.setTextColor(R.id.dt_live_dot, liveColor)
                views.setTextColor(R.id.dt_sub_meta, secondaryColor)
                views.setTextColor(R.id.dt_add_btn, addColor)
                views.setTextColor(R.id.dt_refresh_btn, liveColor)

                // Single-line Weekday + Date with two-tone editorial styling and larger legible font
                val sepIdx = fullDateText.indexOf(" · ")
                val styledDate: CharSequence = if (sepIdx > 0) {
                    SpannableString(fullDateText).apply {
                        setSpan(
                            ForegroundColorSpan(addColor),
                            0,
                            sepIdx,
                            Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
                        )
                        setSpan(
                            ForegroundColorSpan(secondaryColor),
                            sepIdx,
                            (sepIdx + 3).coerceAtMost(fullDateText.length),
                            Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
                        )
                    }
                } else {
                    fullDateText
                }
                val dateSp = when {
                    fullDateText.length <= 16 -> 16.5f
                    fullDateText.length <= 20 -> 15.5f
                    fullDateText.length <= 24 -> 14.5f
                    else -> 13.5f
                }
                views.setTextViewText(R.id.dt_date_title, styledDate)
                views.setTextViewTextSize(R.id.dt_date_title, TypedValue.COMPLEX_UNIT_SP, dateSp)
                views.setTextViewText(R.id.dt_refresh_btn, "⟳")

                if (AlarmerAppWidgetProvider.isWidgetLocked(context)) {
                    val openPlansIntent = Intent(context, MainActivity::class.java).apply {
                        action = AlarmerAppWidgetProvider.ACTION_OPEN_SUBSCRIPTION_PLANS
                        putExtra(AlarmerAppWidgetProvider.EXTRA_OPEN_SUBSCRIPTION_PLANS, true)
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP
                    }
                    val openPlansPending = PendingIntent.getActivity(
                        context,
                        REQUEST_CODE_BASE + 4,
                        openPlansIntent,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                    )
                    views.setViewVisibility(R.id.dt_rows_container, View.GONE)
                    views.setViewVisibility(R.id.dt_empty_container, View.GONE)
                    views.setViewVisibility(R.id.dt_add_btn, View.GONE)
                    views.setViewVisibility(R.id.dt_refresh_btn, View.GONE)
                    views.setViewVisibility(R.id.dt_locked_container, View.VISIBLE)
                    views.setTextColor(
                        R.id.dt_live_dot,
                        if (isDark) 0xFFFBBF24.toInt() else 0xFFB45309.toInt()
                    )
                    views.setTextViewText(R.id.dt_sub_meta, "ویجت زنده • ویژه Plus و Premium")
                    views.setTextColor(R.id.dt_locked_title, primaryColor)
                    views.setTextColor(R.id.dt_locked_subtitle, secondaryColor)
                    views.setInt(
                        R.id.dt_locked_cta,
                        "setBackgroundResource",
                        if (isDark) R.drawable.badge_done_dark else R.drawable.badge_done_light
                    )
                    views.setTextColor(
                        R.id.dt_locked_cta,
                        if (isDark) 0xFFFBBF24.toInt() else 0xFFB45309.toInt()
                    )
                    views.setOnClickPendingIntent(R.id.dt_locked_container, openPlansPending)
                    views.setOnClickPendingIntent(R.id.dt_locked_cta, openPlansPending)
                    appWidgetManager.updateAppWidget(appWidgetId, views)
                    return
                }

                views.setViewVisibility(R.id.dt_locked_container, View.GONE)
                views.setViewVisibility(R.id.dt_add_btn, View.VISIBLE)
                views.setViewVisibility(R.id.dt_refresh_btn, View.VISIBLE)

                val nearestEvent = resolveNearestUpcomingEvent(
                    root = root,
                    lang = lang,
                    usePersianDigits = usePersianDigits,
                    isDark = isDark,
                    defaultDotColor = liveColor
                )
                if (nearestEvent != null) {
                    views.setTextColor(R.id.dt_live_dot, nearestEvent.dotColor)
                    val fullEventLine = "${nearestEvent.title} · ${nearestEvent.countdownText}"
                    val titleEnd = nearestEvent.title.length
                    val sepEnd = (titleEnd + 3).coerceAtMost(fullEventLine.length)
                    val styledEventLine = SpannableString(fullEventLine).apply {
                        setSpan(
                            ForegroundColorSpan(primaryColor),
                            0,
                            titleEnd,
                            Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
                        )
                        setSpan(
                            ForegroundColorSpan(secondaryColor),
                            titleEnd,
                            sepEnd,
                            Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
                        )
                        setSpan(
                            ForegroundColorSpan(addColor),
                            sepEnd,
                            fullEventLine.length,
                            Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
                        )
                    }
                    views.setTextViewText(R.id.dt_sub_meta, styledEventLine)
                } else {
                    views.setTextColor(R.id.dt_live_dot, liveColor)
                    views.setTextColor(R.id.dt_sub_meta, secondaryColor)
                    val rawCount = activeItems.size.toString()
                    val countStr = if (usePersianDigits) AlarmerCalendarHelper.toPersianDigits(rawCount) else rawCount
                    val timeStr = if (usePersianDigits) AlarmerCalendarHelper.toPersianDigits(lastUpdated) else lastUpdated
                    val meta = if (timeStr.isNotEmpty()) {
                        "$countStr آلارم فعال • بروزرسانی $timeStr"
                    } else {
                        "$countStr آلارم فعال"
                    }
                    views.setTextViewText(R.id.dt_sub_meta, meta)
                }

                if (activeItems.isEmpty()) {
                    views.setViewVisibility(R.id.dt_rows_container, View.GONE)
                    views.setViewVisibility(R.id.dt_empty_container, View.VISIBLE)
                    views.setTextColor(R.id.dt_empty_title, primaryColor)
                    views.setInt(
                        R.id.dt_empty_cta,
                        "setBackgroundResource",
                        if (isDark) R.drawable.widget_add_pill_dark else R.drawable.widget_add_pill_light
                    )
                    views.setTextColor(R.id.dt_empty_cta, addColor)
                    appWidgetManager.updateAppWidget(appWidgetId, views)
                    return
                }

                views.setViewVisibility(R.id.dt_empty_container, View.GONE)
                views.setViewVisibility(R.id.dt_rows_container, View.VISIBLE)

                val serviceIntent = Intent(context, AlarmerWidgetService::class.java).apply {
                    putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
                    putExtra(
                        AlarmerWidgetService.EXTRA_WIDGET_MODE,
                        AlarmerWidgetService.MODE_DATE_TICKER
                    )
                    data = Uri.parse(toUri(Intent.URI_INTENT_SCHEME))
                }
                views.setRemoteAdapter(R.id.dt_listview, serviceIntent)
                views.setPendingIntentTemplate(R.id.dt_listview, openAppPending)

                appWidgetManager.updateAppWidget(appWidgetId, views)
                appWidgetManager.notifyAppWidgetViewDataChanged(appWidgetId, R.id.dt_listview)
            } catch (_: Exception) {}
        }

        data class NearestEventDisplay(
            val title: String,
            val countdownText: String,
            val dotColor: Int
        )

        /**
         * Dynamically selects the first upcoming event from cached `upcomingEvents` whose
         * `startUtc` (epoch seconds) is strictly after `nowEpochSec`, and computes a live
         * compact countdown phrase without any network request.
         */
        fun resolveNearestUpcomingEvent(
            root: org.json.JSONObject?,
            lang: String,
            usePersianDigits: Boolean,
            isDark: Boolean,
            defaultDotColor: Int,
            nowEpochSec: Long = System.currentTimeMillis() / 1000L
        ): NearestEventDisplay? {
            val arr = root?.optJSONArray("upcomingEvents") ?: return null
            if (arr.length() == 0) return null

            var bestObj: org.json.JSONObject? = null
            var bestStartUtc = Long.MAX_VALUE

            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val title = obj.optString("title", "").trim()
                val startUtc = obj.optLong("startUtc", 0L)
                if (title.isNotEmpty() && startUtc > nowEpochSec && startUtc < bestStartUtc) {
                    bestStartUtc = startUtc
                    bestObj = obj
                }
            }

            val chosen = bestObj ?: return null
            val title = chosen.optString("title", "").trim()
            val remainingSec = (bestStartUtc - nowEpochSec).coerceAtLeast(1L)
            val countdownText = formatCompactEventCountdown(
                remainingSec = remainingSec,
                lang = lang,
                usePersianDigits = usePersianDigits
            )
            if (countdownText.isEmpty()) return null

            val rawHex = chosen.optString("badgeColorHex", "").trim()
            val impact = chosen.optString("impact", "").trim().lowercase()
            val dotColor = try {
                if (rawHex.startsWith("#") && (rawHex.length == 7 || rawHex.length == 9)) {
                    android.graphics.Color.parseColor(rawHex)
                } else if (impact == "high") {
                    if (isDark) 0xFFEF4444.toInt() else 0xFFDC2626.toInt()
                } else {
                    defaultDotColor
                }
            } catch (_: Exception) {
                defaultDotColor
            }

            return NearestEventDisplay(
                title = title,
                countdownText = countdownText,
                dotColor = dotColor
            )
        }

        fun formatCompactEventCountdown(
            remainingSec: Long,
            lang: String,
            usePersianDigits: Boolean
        ): String {
            if (remainingSec <= 0L) return ""
            val useFaDigits = usePersianDigits || lang == "fa"
            fun fmtNum(n: Long): String {
                val s = n.toString()
                return if (useFaDigits) AlarmerCalendarHelper.toPersianDigits(s) else s
            }

            val compact = when {
                remainingSec < 3600L -> {
                    val m = (remainingSec / 60L).coerceAtLeast(1L)
                    "${fmtNum(m)}m"
                }
                remainingSec < 86400L -> {
                    val h = remainingSec / 3600L
                    val m = (remainingSec % 3600L) / 60L
                    "${fmtNum(h)}h ${fmtNum(m)}m"
                }
                remainingSec <= 7L * 86400L -> {
                    val d = remainingSec / 86400L
                    val h = (remainingSec % 86400L) / 3600L
                    "${fmtNum(d)}d ${fmtNum(h)}h"
                }
                else -> {
                    val d = remainingSec / 86400L
                    "${fmtNum(d)}d"
                }
            }

            return when (lang.lowercase()) {
                "fa" -> "در $compact"
                "ar" -> "خلال $compact"
                "ckb" -> "لە $compact"
                "tr" -> "$compact sonra"
                "fr" -> "dans $compact"
                "es" -> "en $compact"
                "ru" -> "через $compact"
                "zh" -> "${compact}后"
                else -> "in $compact"
            }
        }
    }
}
