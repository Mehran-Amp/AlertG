package com.faridamp.anipricealert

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
import java.util.concurrent.ConcurrentHashMap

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
class AniPriceAlertDateTickerWidgetProvider : AppWidgetProvider() {

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            ACTION_DATE_TICKER_REFRESH -> {
                if (AniPriceAlertAppWidgetProvider.isWidgetLocked(context)) {
                    AniPriceAlertAppWidgetProvider.updateAllWidgets(context)
                    return
                }
                val cooldownSec = AniPriceAlertAppWidgetProvider.remainingManualCooldownSec(context)
                if (cooldownSec > 0) {
                    showCooldownHint(context)
                    return
                }
                setRefreshingState(context, true)
                val pendingResult = goAsync()
                Thread {
                    try {
                        AniPriceAlertAppWidgetProvider.refreshPricesInBackground(context, isManual = true)
                    } catch (_: Exception) {
                    } finally {
                        AniPriceAlertAppWidgetProvider.updateAllWidgets(context)
                        try {
                            pendingResult.finish()
                        } catch (_: Exception) {}
                    }
                }.start()
            }
            Intent.ACTION_DATE_CHANGED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            AniPriceAlertAppWidgetProvider.ACTION_WIDGET_DATA_UPDATED -> {
                updateAllWidgets(context)
            }
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: android.os.Bundle
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        lastBoundStructuralState.remove(appWidgetId)
        updateAppWidget(context, appWidgetManager, appWidgetId, forceFullRebind = true)
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            lastBoundStructuralState.remove(appWidgetId)
            updateAppWidget(context, appWidgetManager, appWidgetId, forceFullRebind = true)
        }
        if (AniPriceAlertAppWidgetProvider.shouldAutoRefresh(context)) {
            val pendingResult = try {
                goAsync()
            } catch (_: Exception) {
                null
            }
            if (pendingResult != null) {
                Thread {
                    var changed = false
                    try {
                        changed = AniPriceAlertAppWidgetProvider.refreshPricesInBackground(context, isManual = false)
                    } catch (_: Exception) {
                    } finally {
                        if (changed) {
                            AniPriceAlertAppWidgetProvider.updateAllWidgets(context)
                        }
                        try {
                            pendingResult.finish()
                        } catch (_: Exception) {}
                    }
                }.start()
            }
        }
    }

    companion object {
        const val ACTION_DATE_TICKER_REFRESH = "com.faridamp.anipricealert.ACTION_DATE_TICKER_REFRESH"
        private const val REQUEST_CODE_BASE = 500000
        private val lastBoundStructuralState = ConcurrentHashMap<Int, String>()
        private val lastNotifiedListSignature = ConcurrentHashMap<Int, String>()

        fun invalidateBoundState() {
            lastBoundStructuralState.clear()
            lastNotifiedListSignature.clear()
        }

        private fun setRefreshingState(context: Context, refreshing: Boolean) {
            try {
                val manager = AppWidgetManager.getInstance(context)
                val ids = manager.getAppWidgetIds(
                    ComponentName(context, AniPriceAlertDateTickerWidgetProvider::class.java)
                )
                if (ids != null && ids.isNotEmpty()) {
                    for (id in ids) {
                        val views = RemoteViews(context.packageName, R.layout.anipricealert_date_ticker_widget_layout)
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
                    ComponentName(context, AniPriceAlertDateTickerWidgetProvider::class.java)
                )
                if (ids != null && ids.isNotEmpty()) {
                    for (id in ids) {
                        val views = RemoteViews(context.packageName, R.layout.anipricealert_date_ticker_widget_layout)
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
                    ComponentName(context, AniPriceAlertDateTickerWidgetProvider::class.java)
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
            appWidgetId: Int,
            forceFullRebind: Boolean = false
        ) {
            try {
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
                val fullDateText = AniPriceAlertCalendarHelper.formatTodayTitle(context, root)
                val showSecondary = AniPriceAlertCalendarHelper.readSecondaryCalendarsEnabled(context, root)
                val showDateTime = AniPriceAlertCalendarHelper.readShowDateTimeEnabled(context, root)
                val minWidthDp = try {
                    appWidgetManager.getAppWidgetOptions(appWidgetId)
                        .getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 300)
                } catch (_: Exception) {
                    300
                }
                val compactSecondary = minWidthDp in 1..269
                val secondaryParts = if (showSecondary) {
                    AniPriceAlertCalendarHelper.formatSecondaryDateParts(
                        context = context,
                        root = root,
                        compact = compactSecondary
                    )
                } else {
                    null
                }

                val primaryColor = if (isDark) 0xFFF8FAFC.toInt() else 0xFF0F172A.toInt()
                val secondaryColor = if (isDark) 0xFF94A3B8.toInt() else 0xFF64748B.toInt()
                val secondarySepColor = if (isDark) 0xFF64748B.toInt() else 0xFF94A3B8.toInt()
                val liveColor = if (isDark) 0xFF10B981.toInt() else 0xFF059669.toInt()
                val addColor = if (isDark) 0xFF38BDF8.toInt() else 0xFF0284C7.toInt()
                val clockSp = if (showSecondary) 33.0f else 31.0f
                val secondarySp = if (compactSecondary) 9.0f else 9.5f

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

                val isFa = lang.lowercase() == "fa"
                val isLocked = AniPriceAlertAppWidgetProvider.isWidgetLocked(context)
                val isEmpty = activeItems.isEmpty()
                val structuralState = "$isDark|$isLocked|$isEmpty|$lang|$showDateTime|$showSecondary|$compactSecondary"
                val listSig = "$isDark|${AniPriceAlertAppWidgetProvider.computeListItemsVisualSignature(root)}"

                if (!forceFullRebind && !isLocked && !isEmpty && lastBoundStructuralState[appWidgetId] == structuralState) {
                    val partialViews = RemoteViews(context.packageName, R.layout.anipricealert_date_ticker_widget_layout)
                    partialViews.setViewVisibility(
                        R.id.dt_clock_date_card,
                        if (showDateTime) View.VISIBLE else View.GONE
                    )
                    partialViews.setTextViewTextSize(R.id.dt_clock, TypedValue.COMPLEX_UNIT_SP, clockSp)
                    partialViews.setTextViewText(R.id.dt_date_title, styledDate)
                    partialViews.setTextViewTextSize(R.id.dt_date_title, TypedValue.COMPLEX_UNIT_SP, dateSp)
                    if (showSecondary && secondaryParts != null) {
                        partialViews.setViewVisibility(R.id.dt_secondary_dates_row, View.VISIBLE)
                        partialViews.setTextViewText(R.id.dt_sec_date_left, secondaryParts.first)
                        partialViews.setTextViewText(R.id.dt_sec_date_right, secondaryParts.second)
                        partialViews.setTextViewTextSize(R.id.dt_sec_date_left, TypedValue.COMPLEX_UNIT_SP, secondarySp)
                        partialViews.setTextViewTextSize(R.id.dt_sec_date_right, TypedValue.COMPLEX_UNIT_SP, secondarySp)
                    } else {
                        partialViews.setViewVisibility(R.id.dt_secondary_dates_row, View.GONE)
                    }
                    partialViews.setTextViewText(R.id.dt_refresh_btn, "⟳")

                    val nearestEvent = resolveNearestUpcomingEvent(
                        root = root,
                        lang = lang,
                        usePersianDigits = usePersianDigits,
                        isDark = isDark,
                        defaultDotColor = liveColor
                    )
                    if (nearestEvent != null) {
                        partialViews.setTextColor(R.id.dt_live_dot, nearestEvent.dotColor)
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
                        partialViews.setTextViewText(R.id.dt_sub_meta, styledEventLine)
                    } else {
                        partialViews.setTextColor(R.id.dt_live_dot, liveColor)
                        partialViews.setTextColor(R.id.dt_sub_meta, secondaryColor)
                        val rawCount = activeItems.size.toString()
                        val showFaDigits = isFa && usePersianDigits
                        val countStr = if (showFaDigits) AniPriceAlertCalendarHelper.toPersianDigits(rawCount) else rawCount
                        val timeStr = if (showFaDigits) AniPriceAlertCalendarHelper.toPersianDigits(lastUpdated) else lastUpdated
                        val meta = if (isFa) {
                            if (timeStr.isNotEmpty()) {
                                "$countStr آلارم فعال • بروزرسانی $timeStr"
                            } else {
                                "$countStr آلارم فعال"
                            }
                        } else {
                            if (timeStr.isNotEmpty()) {
                                "$countStr active alerts • Updated $timeStr"
                            } else {
                                "$countStr active alerts"
                            }
                        }
                        partialViews.setTextViewText(R.id.dt_sub_meta, meta)
                    }

                    appWidgetManager.partiallyUpdateAppWidget(appWidgetId, partialViews)
                    if (lastNotifiedListSignature[appWidgetId] != listSig) {
                        lastNotifiedListSignature[appWidgetId] = listSig
                        appWidgetManager.notifyAppWidgetViewDataChanged(appWidgetId, R.id.dt_listview)
                    }
                    return
                }

                val views = RemoteViews(context.packageName, R.layout.anipricealert_date_ticker_widget_layout)

                val refreshIntent = Intent(context, AniPriceAlertDateTickerWidgetProvider::class.java).apply {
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
                    action = AniPriceAlertAppWidgetProvider.ACTION_OPEN_CREATE_ALERT
                    putExtra(AniPriceAlertAppWidgetProvider.EXTRA_OPEN_CREATE_ALERT, true)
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
                // Collapse the clock/date header (View.GONE) when disabled so the controls bar
                // and ListView shift up cleanly to fill the space; individual ListView row heights stay fixed.
                views.setViewVisibility(
                    R.id.dt_clock_date_card,
                    if (showDateTime) View.VISIBLE else View.GONE
                )
                views.setOnClickPendingIntent(
                    R.id.dt_clock_date_card,
                    if (showDateTime) openAppPending else null
                )
                views.setOnClickPendingIntent(R.id.dt_sub_meta, openAppPending)
                views.setOnClickPendingIntent(R.id.dt_live_dot, openAppPending)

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

                views.setTextColor(R.id.dt_clock, primaryColor)
                views.setTextViewTextSize(R.id.dt_clock, TypedValue.COMPLEX_UNIT_SP, clockSp)
                views.setTextColor(R.id.dt_date_title, primaryColor)
                views.setTextColor(R.id.dt_sec_date_left, secondaryColor)
                views.setTextColor(R.id.dt_sec_date_sep, secondarySepColor)
                views.setTextColor(R.id.dt_sec_date_right, secondaryColor)
                views.setTextColor(R.id.dt_live_dot, liveColor)
                views.setTextColor(R.id.dt_sub_meta, secondaryColor)
                views.setTextColor(R.id.dt_add_btn, addColor)
                views.setTextColor(R.id.dt_refresh_btn, liveColor)

                views.setTextViewText(R.id.dt_date_title, styledDate)
                views.setTextViewTextSize(R.id.dt_date_title, TypedValue.COMPLEX_UNIT_SP, dateSp)
                if (showSecondary && secondaryParts != null) {
                    views.setViewVisibility(R.id.dt_secondary_dates_row, View.VISIBLE)
                    views.setTextViewText(R.id.dt_sec_date_left, secondaryParts.first)
                    views.setTextViewText(R.id.dt_sec_date_right, secondaryParts.second)
                    views.setTextViewTextSize(R.id.dt_sec_date_left, TypedValue.COMPLEX_UNIT_SP, secondarySp)
                    views.setTextViewTextSize(R.id.dt_sec_date_right, TypedValue.COMPLEX_UNIT_SP, secondarySp)
                } else {
                    views.setViewVisibility(R.id.dt_secondary_dates_row, View.GONE)
                }
                views.setTextViewText(R.id.dt_refresh_btn, "⟳")

                if (isLocked) {
                    val openPlansIntent = Intent(context, MainActivity::class.java).apply {
                        action = AniPriceAlertAppWidgetProvider.ACTION_OPEN_SUBSCRIPTION_PLANS
                        putExtra(AniPriceAlertAppWidgetProvider.EXTRA_OPEN_SUBSCRIPTION_PLANS, true)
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
                    views.setTextViewText(
                        R.id.dt_sub_meta,
                        if (isFa) "ویجت زنده • ویژه Plus و Premium" else "Live Widget • Plus & Premium"
                    )
                    views.setTextViewText(
                        R.id.dt_locked_title,
                        if (isFa) "ویجت ویژه اشتراک Plus و Premium" else "Plus & Premium Home Widget"
                    )
                    views.setTextViewText(
                        R.id.dt_locked_subtitle,
                        if (isFa) "برای نمایش ساعت، تاریخ و تیکر زنده بازارها اشتراک خود را ارتقا دهید"
                        else "Upgrade your plan to unlock the live clock, date & market ticker widget"
                    )
                    views.setTextViewText(
                        R.id.dt_locked_cta,
                        if (isFa) "مشاهده پلن‌ها" else "View Plans"
                    )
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
                    lastBoundStructuralState[appWidgetId] = structuralState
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
                    val showFaDigits = isFa && usePersianDigits
                    val countStr = if (showFaDigits) AniPriceAlertCalendarHelper.toPersianDigits(rawCount) else rawCount
                    val timeStr = if (showFaDigits) AniPriceAlertCalendarHelper.toPersianDigits(lastUpdated) else lastUpdated
                    val meta = if (isFa) {
                        if (timeStr.isNotEmpty()) {
                            "$countStr آلارم فعال • بروزرسانی $timeStr"
                        } else {
                            "$countStr آلارم فعال"
                        }
                    } else {
                        if (timeStr.isNotEmpty()) {
                            "$countStr active alerts • Updated $timeStr"
                        } else {
                            "$countStr active alerts"
                        }
                    }
                    views.setTextViewText(R.id.dt_sub_meta, meta)
                }

                if (isEmpty) {
                    views.setViewVisibility(R.id.dt_rows_container, View.GONE)
                    views.setViewVisibility(R.id.dt_empty_container, View.VISIBLE)
                    views.setTextViewText(
                        R.id.dt_empty_title,
                        if (isFa) "هیچ آلارم فعالی ثبت نشده است" else "No active alerts yet"
                    )
                    views.setTextViewText(
                        R.id.dt_empty_cta,
                        if (isFa) "＋ ثبت آلارم جدید" else "＋ Add New Alert"
                    )
                    views.setTextColor(R.id.dt_empty_title, primaryColor)
                    views.setInt(
                        R.id.dt_empty_cta,
                        "setBackgroundResource",
                        if (isDark) R.drawable.widget_add_pill_dark else R.drawable.widget_add_pill_light
                    )
                    views.setTextColor(R.id.dt_empty_cta, addColor)
                    lastBoundStructuralState[appWidgetId] = structuralState
                    appWidgetManager.updateAppWidget(appWidgetId, views)
                    return
                }

                views.setViewVisibility(R.id.dt_empty_container, View.GONE)
                views.setViewVisibility(R.id.dt_rows_container, View.VISIBLE)

                val serviceIntent = Intent(context, AniPriceAlertWidgetService::class.java).apply {
                    putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
                    putExtra(
                        AniPriceAlertWidgetService.EXTRA_WIDGET_MODE,
                        AniPriceAlertWidgetService.MODE_DATE_TICKER
                    )
                    data = Uri.parse(toUri(Intent.URI_INTENT_SCHEME))
                }
                views.setRemoteAdapter(R.id.dt_listview, serviceIntent)
                views.setPendingIntentTemplate(R.id.dt_listview, openAppPending)

                lastBoundStructuralState[appWidgetId] = structuralState
                lastNotifiedListSignature[appWidgetId] = listSig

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
         * Dynamically selects ONLY the single closest upcoming event from cached `upcomingEvents`
         * whose `startUtc` (epoch seconds) is strictly after `nowEpochSec` (minimum `startUtc`),
         * localizes known fallback titles if needed, and computes a natural localized countdown phrase.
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
            val rawId = chosen.optString("id", "").trim()
            val rawTitle = chosen.optString("title", "").trim()
            val title = localizeKnownEventTitle(rawId, rawTitle, lang)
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

        fun localizeKnownEventTitle(eventId: String, rawTitle: String, lang: String): String {
            val code = lang.trim().lowercase()
            return when (eventId) {
                "macro_fomc_rate" -> when (code) {
                    "fa" -> "تصمیم نرخ بهره فدرال رزرو (FOMC)"
                    "ar" -> "قرار سعر الفائدة الفيدرالي (FOMC)"
                    "ckb" -> "بڕیاری نرخی سوودی فیدراڵ (FOMC)"
                    "tr" -> "ABD Fed Faiz Kararı (FOMC)"
                    "de" -> "US-Fed Zinsentscheidung (FOMC)"
                    "fr" -> "Décision des taux de la Fed (FOMC)"
                    "es" -> "Decisión de tipos de la Fed (FOMC)"
                    "ru" -> "Решение ФРС США по ставке (FOMC)"
                    "zh" -> "美联储利率决议 (FOMC)"
                    "en" -> "US Fed Interest Rate Decision (FOMC)"
                    else -> rawTitle
                }
                "crypto_eth_upgrade" -> when (code) {
                    "fa" -> "ارتقای شبکه و هاردفورک اتریوم"
                    "ar" -> "ترقية شبكة إيثريوم"
                    "ckb" -> "نوێکردنەوەی تۆڕی ئێثەریۆم"
                    "tr" -> "Ethereum Ağ Güncellemesi"
                    "de" -> "Ethereum-Netzwerk-Upgrade"
                    "fr" -> "Mise à niveau du réseau Ethereum"
                    "es" -> "Actualización de la red Ethereum"
                    "ru" -> "Обновление сети Ethereum"
                    "zh" -> "以太坊网络升级与硬分叉"
                    "en" -> "Ethereum Network Upgrade & Hard Fork"
                    else -> rawTitle
                }
                "energy_eia_crude" -> when (code) {
                    "fa" -> "گزارش ذخایر نفت خام آمریکا (EIA)"
                    "ar" -> "تقرير مخزونات النفط الخام الأمريكية (EIA)"
                    "ckb" -> "ڕاپۆرتی یەدەگی نەوتی خاوی ئەمریکا (EIA)"
                    "tr" -> "EIA ABD Ham Petrol Stokları Raporu"
                    "de" -> "EIA US-Rohöllagerbestände"
                    "fr" -> "Stocks de pétrole brut EIA (USA)"
                    "es" -> "Inventarios de petróleo crudo EIA (EE.UU.)"
                    "ru" -> "Запасы сырой нефти в США (EIA)"
                    "zh" -> "美国EIA原油库存报告"
                    "en" -> "EIA US Crude Oil Inventories Report"
                    else -> rawTitle
                }
                "stocks_nvda_earnings" -> when (code) {
                    "fa" -> "گزارش درآمد فصلی انویدیا (NVDA)"
                    "ar" -> "تقرير أرباح إنفيديا الفصلية (NVDA)"
                    "ckb" -> "ڕاپۆرتی داهاتی وەرزی انڤیدیا (NVDA)"
                    "tr" -> "NVIDIA (NVDA) Çeyreklik Kazanç Raporu"
                    "de" -> "NVIDIA (NVDA) Quartalszahlen"
                    "fr" -> "Résultats trimestriels NVIDIA (NVDA)"
                    "es" -> "Resultados trimestrales de NVIDIA (NVDA)"
                    "ru" -> "Квартальный отчёт NVIDIA (NVDA)"
                    "zh" -> "英伟达 (NVDA) 季度财报发布"
                    "en" -> "NVIDIA (NVDA) Quarterly Earnings Release"
                    else -> rawTitle
                }
                else -> rawTitle
            }
        }

        fun formatCompactEventCountdown(
            remainingSec: Long,
            lang: String,
            usePersianDigits: Boolean
        ): String {
            if (remainingSec <= 0L) return ""
            val code = lang.trim().lowercase()
            val useFaDigits = code == "fa"
            fun fmtNum(n: Long): String {
                val s = n.toString()
                return if (useFaDigits) AniPriceAlertCalendarHelper.toPersianDigits(s) else s
            }

            if (remainingSec < 3600L) {
                val mins = (remainingSec / 60L).coerceAtLeast(1L)
                val mStr = fmtNum(mins)
                return when (code) {
                    "fa" -> "$mStr دقیقه دیگر"
                    "ar" -> "خلال $mStr دقيقة"
                    "ckb" -> "$mStr خولەکی تر"
                    "tr" -> "$mStr dk sonra"
                    "de" -> "in $mStr Min."
                    "fr" -> "dans $mStr min"
                    "es" -> "en $mStr min"
                    "ru" -> "через $mStr мин"
                    "zh" -> "${mStr}分钟后"
                    else -> {
                        val mWord = if (mins == 1L) "min" else "mins"
                        "$mStr $mWord"
                    }
                }
            }

            if (remainingSec < 86400L) {
                val hours = remainingSec / 3600L
                val mins = (remainingSec % 3600L) / 60L
                val hStr = fmtNum(hours)
                val mStr = fmtNum(mins)
                return when (code) {
                    "fa" -> if (mins > 0L) "$hStr ساعت و $mStr دقیقه دیگر" else "$hStr ساعت دیگر"
                    "ar" -> if (mins > 0L) "خلال $hStr ساعة و $mStr دقيقة" else "خلال $hStr ساعة"
                    "ckb" -> if (mins > 0L) "$hStr کاتژمێر و $mStr خولەکی تر" else "$hStr کاتژمێری تر"
                    "tr" -> if (mins > 0L) "$hStr sa ve $mStr dk sonra" else "$hStr saat sonra"
                    "de" -> if (mins > 0L) "in $hStr Std. und $mStr Min." else "in $hStr Std."
                    "fr" -> if (mins > 0L) "dans $hStr h et $mStr min" else "dans $hStr h"
                    "es" -> if (mins > 0L) "en $hStr h y $mStr min" else "en $hStr h"
                    "ru" -> if (mins > 0L) "через $hStr ч и $mStr мин" else "через $hStr ч"
                    "zh" -> if (mins > 0L) "${hStr}小时${mStr}分钟后" else "${hStr}小时后"
                    else -> {
                        val hWord = if (hours == 1L) "hour" else "hours"
                        val mWord = if (mins == 1L) "min" else "mins"
                        if (mins > 0L) "$hStr $hWord and $mStr $mWord" else "$hStr $hWord"
                    }
                }
            }

            val days = remainingSec / 86400L
            val hours = (remainingSec % 86400L) / 3600L
            val showHours = days <= 7L && hours > 0L
            val dStr = fmtNum(days)
            val hStr = fmtNum(hours)

            return when (code) {
                "fa" -> if (showHours) "$dStr روز و $hStr ساعت دیگر" else "$dStr روز دیگر"
                "ar" -> if (showHours) "خلال $dStr يوم و $hStr ساعة" else "خلال $dStr يوم"
                "ckb" -> if (showHours) "$dStr ڕۆژ و $hStr کاتژمێری تر" else "$dStr ڕۆژی تر"
                "tr" -> if (showHours) "$dStr gün ve $hStr saat sonra" else "$dStr gün sonra"
                "de" -> if (showHours) "in $dStr Tg. und $hStr Std." else "in $dStr Tg."
                "fr" -> if (showHours) "dans $dStr j et $hStr h" else "dans $dStr j"
                "es" -> if (showHours) "en $dStr d y $hStr h" else "en $dStr d"
                "ru" -> if (showHours) "через $dStr дн. и $hStr ч" else "через $dStr дн."
                "zh" -> if (showHours) "${dStr}天${hStr}小时后" else "${dStr}天后"
                else -> {
                    val dWord = if (days == 1L) "day" else "days"
                    val hWord = if (hours == 1L) "hour" else "hours"
                    if (showHours) "$dStr $dWord and $hStr $hWord" else "$dStr $dWord"
                }
            }
        }
    }
}
