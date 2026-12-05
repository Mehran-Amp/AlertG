package com.example.bitcoin_checker

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.text.SpannableString
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject

/**
 * Home Screen Widget 5: Dedicated Clock & Single-Line Date Hero Card + Single-Row Market Ticker Widget.
 *
 * - Top separate card displays a large, auto-updating system `TextClock` on the left and
 *   Today's Weekday + Date on a single larger readable line on the right (matching user's calendar
 *   setting: `auto` / `jalali` / `gregorian` / `hijri` + Hijri offset).
 * - Below the Clock & Date frame, displays 1 active alert per full-width slim row (3 per page
 *   with pagination) showing sentiment-tinted card + vertical accent + Symbol + large Price + % Pill.
 * - Zero extra server load: shares the single cached `flutter.widget_alerts_json` and global 60s cooldown.
 */
class AlarmerDateTickerWidgetProvider : AppWidgetProvider() {

    private data class RowSlot(
        val rowId: Int,
        val accentId: Int,
        val symbolId: Int,
        val priceId: Int,
        val badgeId: Int
    )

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
            ACTION_DATE_TICKER_NEXT_PAGE, ACTION_DATE_TICKER_PREV_PAGE -> {
                if (AlarmerAppWidgetProvider.isWidgetLocked(context)) return
                val appWidgetId = intent.getIntExtra(
                    AppWidgetManager.EXTRA_APPWIDGET_ID,
                    AppWidgetManager.INVALID_APPWIDGET_ID
                )
                if (appWidgetId != AppWidgetManager.INVALID_APPWIDGET_ID) {
                    val delta = if (intent.action == ACTION_DATE_TICKER_NEXT_PAGE) 1 else -1
                    stepPage(context, appWidgetId, delta)
                    updateAppWidget(context, AppWidgetManager.getInstance(context), appWidgetId)
                }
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

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        try {
            val prefs = context.getSharedPreferences(PREFS_DATE_TICKER, Context.MODE_PRIVATE)
            val editor = prefs.edit()
            for (id in appWidgetIds) {
                editor.remove("$KEY_PAGE_PREFIX$id")
            }
            editor.apply()
        } catch (_: Exception) {}
    }

    companion object {
        const val ACTION_DATE_TICKER_REFRESH = "com.example.bitcoin_checker.ACTION_DATE_TICKER_REFRESH"
        const val ACTION_DATE_TICKER_NEXT_PAGE = "com.example.bitcoin_checker.ACTION_DATE_TICKER_NEXT_PAGE"
        const val ACTION_DATE_TICKER_PREV_PAGE = "com.example.bitcoin_checker.ACTION_DATE_TICKER_PREV_PAGE"

        private const val PREFS_DATE_TICKER = "AlarmerDateTickerWidgetPrefs"
        private const val KEY_PAGE_PREFIX = "dt_page_"
        private const val ITEMS_PER_PAGE = 3
        private const val REQUEST_CODE_BASE = 500000

        private val ROW_SLOTS = arrayOf(
            RowSlot(R.id.dt_row_0, R.id.dt_accent_0, R.id.dt_symbol_0, R.id.dt_price_0, R.id.dt_badge_0),
            RowSlot(R.id.dt_row_1, R.id.dt_accent_1, R.id.dt_symbol_1, R.id.dt_price_1, R.id.dt_badge_1),
            RowSlot(R.id.dt_row_2, R.id.dt_accent_2, R.id.dt_symbol_2, R.id.dt_price_2, R.id.dt_badge_2)
        )

        private fun stepPage(context: Context, appWidgetId: Int, delta: Int) {
            try {
                val (_, _, activeItems) = MarketWidgetSupport.readThemeAndPayload(context)
                val totalPages = ((activeItems.size + ITEMS_PER_PAGE - 1) / ITEMS_PER_PAGE).coerceAtLeast(1)
                val dtPrefs = context.getSharedPreferences(PREFS_DATE_TICKER, Context.MODE_PRIVATE)
                val current = dtPrefs.getInt("$KEY_PAGE_PREFIX$appWidgetId", 0)
                val next = ((current + delta) % totalPages + totalPages) % totalPages
                dtPrefs.edit().putInt("$KEY_PAGE_PREFIX$appWidgetId", next).apply()
            } catch (_: Exception) {}
        }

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

                val prevIntent = Intent(context, AlarmerDateTickerWidgetProvider::class.java).apply {
                    action = ACTION_DATE_TICKER_PREV_PAGE
                    putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
                }
                val prevPending = PendingIntent.getBroadcast(
                    context,
                    REQUEST_CODE_BASE + 100 + appWidgetId * 2,
                    prevIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setOnClickPendingIntent(R.id.dt_prev_btn, prevPending)

                val nextIntent = Intent(context, AlarmerDateTickerWidgetProvider::class.java).apply {
                    action = ACTION_DATE_TICKER_NEXT_PAGE
                    putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
                }
                val nextPending = PendingIntent.getBroadcast(
                    context,
                    REQUEST_CODE_BASE + 101 + appWidgetId * 2,
                    nextIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setOnClickPendingIntent(R.id.dt_next_btn, nextPending)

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
                views.setInt(
                    R.id.dt_prev_btn,
                    "setBackgroundResource",
                    if (isDark) R.drawable.widget_add_pill_dark else R.drawable.widget_add_pill_light
                )
                views.setInt(
                    R.id.dt_next_btn,
                    "setBackgroundResource",
                    if (isDark) R.drawable.widget_add_pill_dark else R.drawable.widget_add_pill_light
                )

                val primaryColor = if (isDark) 0xFFF8FAFC.toInt() else 0xFF0F172A.toInt()
                val secondaryColor = if (isDark) 0xFF94A3B8.toInt() else 0xFF64748B.toInt()
                val liveColor = if (isDark) 0xFF10B981.toInt() else 0xFF059669.toInt()
                val addColor = if (isDark) 0xFF38BDF8.toInt() else 0xFF0284C7.toInt()

                views.setTextColor(R.id.dt_clock, primaryColor)
                views.setTextColor(R.id.dt_date_title, primaryColor)
                views.setTextColor(R.id.dt_live_dot, liveColor)
                views.setTextColor(R.id.dt_sub_meta, secondaryColor)
                views.setTextColor(R.id.dt_prev_btn, secondaryColor)
                views.setTextColor(R.id.dt_next_btn, secondaryColor)
                views.setTextColor(R.id.dt_page_label, secondaryColor)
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
                    views.setViewVisibility(R.id.dt_pager_group, View.GONE)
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

                val rawCount = activeItems.size.toString()
                val countStr = if (usePersianDigits) AlarmerCalendarHelper.toPersianDigits(rawCount) else rawCount
                val timeStr = if (usePersianDigits) AlarmerCalendarHelper.toPersianDigits(lastUpdated) else lastUpdated
                val meta = if (timeStr.isNotEmpty()) {
                    "$countStr آلارم فعال • بروزرسانی $timeStr"
                } else {
                    "$countStr آلارم فعال"
                }
                views.setTextViewText(R.id.dt_sub_meta, meta)

                if (activeItems.isEmpty()) {
                    views.setViewVisibility(R.id.dt_rows_container, View.GONE)
                    views.setViewVisibility(R.id.dt_pager_group, View.GONE)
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

                val totalItems = activeItems.size
                val totalPages = ((totalItems + ITEMS_PER_PAGE - 1) / ITEMS_PER_PAGE).coerceAtLeast(1)
                val dtPrefs = context.getSharedPreferences(PREFS_DATE_TICKER, Context.MODE_PRIVATE)
                val safePage = dtPrefs.getInt("$KEY_PAGE_PREFIX$appWidgetId", 0).coerceIn(0, totalPages - 1)

                if (totalPages > 1) {
                    views.setViewVisibility(R.id.dt_pager_group, View.VISIBLE)
                    views.setTextViewText(R.id.dt_page_label, "${safePage + 1}/$totalPages")
                } else {
                    views.setViewVisibility(R.id.dt_pager_group, View.GONE)
                }

                val startIndex = safePage * ITEMS_PER_PAGE
                for (rowIdx in ROW_SLOTS.indices) {
                    val itemIndex = startIndex + rowIdx
                    val slot = ROW_SLOTS[rowIdx]
                    if (itemIndex < totalItems) {
                        bindRow(
                            views = views,
                            slot = slot,
                            item = activeItems[itemIndex],
                            isDark = isDark,
                            primaryColor = primaryColor,
                            openAppPending = openAppPending
                        )
                    } else {
                        views.setViewVisibility(slot.rowId, View.INVISIBLE)
                    }
                }

                appWidgetManager.updateAppWidget(appWidgetId, views)
            } catch (_: Exception) {}
        }

        private fun bindRow(
            views: RemoteViews,
            slot: RowSlot,
            item: JSONObject,
            isDark: Boolean,
            primaryColor: Int,
            openAppPending: PendingIntent
        ) {
            views.setViewVisibility(slot.rowId, View.VISIBLE)
            views.setOnClickPendingIntent(slot.rowId, openAppPending)

            val symbol = item.optString("symbol", "—")
            val price = item.optString("price", "—")
            val badge = item.optString("badge", "• 0.00%").trim()
            val isNeutral = item.optBoolean("isNeutral", false)
            val isPositive = item.optBoolean("isPositive", false)
            val isNearTarget = item.optBoolean("isNearTarget", false)
            val proximity = item.optInt("proximity", 0).coerceIn(0, 100)
            val isGoldState = isNearTarget || proximity >= 85

            val rowBgRes = when {
                isGoldState -> if (isDark) R.drawable.ticker_row_gold_dark else R.drawable.ticker_row_gold_light
                isNeutral -> if (isDark) R.drawable.ticker_row_neutral_dark else R.drawable.ticker_row_neutral_light
                isPositive -> if (isDark) R.drawable.ticker_row_green_dark else R.drawable.ticker_row_green_light
                else -> if (isDark) R.drawable.ticker_row_red_dark else R.drawable.ticker_row_red_light
            }
            views.setInt(slot.rowId, "setBackgroundResource", rowBgRes)

            val accentRes = when {
                isGoldState -> R.drawable.widget_accent_gold
                isNeutral -> R.drawable.widget_accent_neutral
                isPositive -> R.drawable.widget_accent_green
                else -> R.drawable.widget_accent_red
            }
            views.setInt(slot.accentId, "setBackgroundResource", accentRes)

            val priceSp = when {
                price.length <= 10 -> 16.5f
                price.length <= 13 -> 15f
                price.length <= 16 -> 13.5f
                else -> 12.5f
            }
            val badgeSp = if (badge.length > 10) 8.5f else 9.5f

            views.setTextViewText(slot.symbolId, symbol)
            views.setTextColor(slot.symbolId, primaryColor)

            views.setTextViewText(slot.priceId, price)
            views.setTextColor(slot.priceId, primaryColor)
            views.setTextViewTextSize(slot.priceId, TypedValue.COMPLEX_UNIT_SP, priceSp)

            views.setTextViewText(slot.badgeId, badge)
            views.setTextViewTextSize(slot.badgeId, TypedValue.COMPLEX_UNIT_SP, badgeSp)
            when {
                isGoldState -> {
                    views.setInt(
                        slot.badgeId,
                        "setBackgroundResource",
                        if (isDark) R.drawable.badge_done_dark else R.drawable.badge_done_light
                    )
                    views.setTextColor(
                        slot.badgeId,
                        if (isDark) 0xFFFBBF24.toInt() else 0xFFB45309.toInt()
                    )
                }
                isNeutral -> {
                    views.setInt(
                        slot.badgeId,
                        "setBackgroundResource",
                        if (isDark) R.drawable.badge_neutral_dark else R.drawable.badge_neutral_light
                    )
                    views.setTextColor(
                        slot.badgeId,
                        if (isDark) 0xFF94A3B8.toInt() else 0xFF475569.toInt()
                    )
                }
                isPositive -> {
                    views.setInt(
                        slot.badgeId,
                        "setBackgroundResource",
                        if (isDark) R.drawable.badge_green_dark else R.drawable.badge_green_light
                    )
                    views.setTextColor(
                        slot.badgeId,
                        if (isDark) 0xFF10B981.toInt() else 0xFF059669.toInt()
                    )
                }
                else -> {
                    views.setInt(
                        slot.badgeId,
                        "setBackgroundResource",
                        if (isDark) R.drawable.badge_red_dark else R.drawable.badge_red_light
                    )
                    views.setTextColor(
                        slot.badgeId,
                        if (isDark) 0xFFF43F5E.toInt() else 0xFFDC2626.toInt()
                    )
                }
            }
        }
    }
}
