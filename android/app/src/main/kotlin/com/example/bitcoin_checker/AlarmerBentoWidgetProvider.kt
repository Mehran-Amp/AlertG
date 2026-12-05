package com.example.bitcoin_checker

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject

/**
 * Modern 4x2 Bento Grid (2x2 Tiles) Home Screen AppWidget Provider for AlertG.
 *
 * Visual & UX design distinct from the scrollable list widget:
 * - 4 independent state-tinted glass-like Bento cards (Emerald / Rose / Gold / Neutral)
 * - Ultra-slim header with live indicator, compact page switcher (`‹ 1/2 ›` for >4 alerts),
 *   Quick Add (`＋`), and Silent Parallel Refresh (`⟳`)
 * - Bold, scannable hero price + concise target condition + clean directional progress strip
 *   (zero confusing percentage numbers next to the progress bar)
 * - Full Obsidian Dark & Crisp Light theme parity synced automatically from app settings
 */
class AlarmerBentoWidgetProvider : AppWidgetProvider() {

    private data class TileSlots(
        val tileId: Int,
        val contentId: Int,
        val emptyId: Int,
        val emptyPlusId: Int,
        val emptyLabelId: Int,
        val symbolId: Int,
        val badgeId: Int,
        val priceId: Int,
        val targetId: Int,
        val barGreenDark: Int,
        val barRedDark: Int,
        val barGoldDark: Int,
        val barGreenLight: Int,
        val barRedLight: Int,
        val barGoldLight: Int,
    )

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            ACTION_BENTO_REFRESH -> {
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
            ACTION_BENTO_NEXT_PAGE, ACTION_BENTO_PREV_PAGE -> {
                if (AlarmerAppWidgetProvider.isWidgetLocked(context)) return
                val appWidgetId = intent.getIntExtra(
                    AppWidgetManager.EXTRA_APPWIDGET_ID,
                    AppWidgetManager.INVALID_APPWIDGET_ID
                )
                if (appWidgetId != AppWidgetManager.INVALID_APPWIDGET_ID) {
                    val delta = if (intent.action == ACTION_BENTO_NEXT_PAGE) 1 else -1
                    stepPage(context, appWidgetId, delta)
                    val manager = AppWidgetManager.getInstance(context)
                    updateAppWidget(context, manager, appWidgetId)
                }
            }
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
                    var changed = false
                    try {
                        changed = AlarmerAppWidgetProvider.refreshPricesInBackground(context, isManual = false)
                    } catch (_: Exception) {
                    } finally {
                        if (changed) {
                            AlarmerAppWidgetProvider.updateAllWidgets(context)
                        }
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
            val prefs = context.getSharedPreferences(PREFS_BENTO, Context.MODE_PRIVATE)
            val editor = prefs.edit()
            for (id in appWidgetIds) {
                editor.remove("$KEY_PAGE_PREFIX$id")
            }
            editor.apply()
        } catch (_: Exception) {}
    }

    companion object {
        const val ACTION_BENTO_REFRESH = "com.example.bitcoin_checker.ACTION_BENTO_REFRESH"
        const val ACTION_BENTO_NEXT_PAGE = "com.example.bitcoin_checker.ACTION_BENTO_NEXT_PAGE"
        const val ACTION_BENTO_PREV_PAGE = "com.example.bitcoin_checker.ACTION_BENTO_PREV_PAGE"

        private const val PREFS_BENTO = "AlarmerBentoWidgetPrefs"
        private const val KEY_PAGE_PREFIX = "bento_page_"
        private const val TILES_PER_PAGE = 4

        private val SLOTS = arrayOf(
            TileSlots(
                tileId = R.id.bento_tile_0,
                contentId = R.id.bento_content_0,
                emptyId = R.id.bento_empty_0,
                emptyPlusId = R.id.bento_empty_plus_0,
                emptyLabelId = R.id.bento_empty_label_0,
                symbolId = R.id.bento_symbol_0,
                badgeId = R.id.bento_badge_0,
                priceId = R.id.bento_price_0,
                targetId = R.id.bento_target_0,
                barGreenDark = R.id.bento_bar_green_0,
                barRedDark = R.id.bento_bar_red_0,
                barGoldDark = R.id.bento_bar_gold_0,
                barGreenLight = R.id.bento_bar_green_light_0,
                barRedLight = R.id.bento_bar_red_light_0,
                barGoldLight = R.id.bento_bar_gold_light_0,
            ),
            TileSlots(
                tileId = R.id.bento_tile_1,
                contentId = R.id.bento_content_1,
                emptyId = R.id.bento_empty_1,
                emptyPlusId = R.id.bento_empty_plus_1,
                emptyLabelId = R.id.bento_empty_label_1,
                symbolId = R.id.bento_symbol_1,
                badgeId = R.id.bento_badge_1,
                priceId = R.id.bento_price_1,
                targetId = R.id.bento_target_1,
                barGreenDark = R.id.bento_bar_green_1,
                barRedDark = R.id.bento_bar_red_1,
                barGoldDark = R.id.bento_bar_gold_1,
                barGreenLight = R.id.bento_bar_green_light_1,
                barRedLight = R.id.bento_bar_red_light_1,
                barGoldLight = R.id.bento_bar_gold_light_1,
            ),
            TileSlots(
                tileId = R.id.bento_tile_2,
                contentId = R.id.bento_content_2,
                emptyId = R.id.bento_empty_2,
                emptyPlusId = R.id.bento_empty_plus_2,
                emptyLabelId = R.id.bento_empty_label_2,
                symbolId = R.id.bento_symbol_2,
                badgeId = R.id.bento_badge_2,
                priceId = R.id.bento_price_2,
                targetId = R.id.bento_target_2,
                barGreenDark = R.id.bento_bar_green_2,
                barRedDark = R.id.bento_bar_red_2,
                barGoldDark = R.id.bento_bar_gold_2,
                barGreenLight = R.id.bento_bar_green_light_2,
                barRedLight = R.id.bento_bar_red_light_2,
                barGoldLight = R.id.bento_bar_gold_light_2,
            ),
            TileSlots(
                tileId = R.id.bento_tile_3,
                contentId = R.id.bento_content_3,
                emptyId = R.id.bento_empty_3,
                emptyPlusId = R.id.bento_empty_plus_3,
                emptyLabelId = R.id.bento_empty_label_3,
                symbolId = R.id.bento_symbol_3,
                badgeId = R.id.bento_badge_3,
                priceId = R.id.bento_price_3,
                targetId = R.id.bento_target_3,
                barGreenDark = R.id.bento_bar_green_3,
                barRedDark = R.id.bento_bar_red_3,
                barGoldDark = R.id.bento_bar_gold_3,
                barGreenLight = R.id.bento_bar_green_light_3,
                barRedLight = R.id.bento_bar_red_light_3,
                barGoldLight = R.id.bento_bar_gold_light_3,
            ),
        )

        private fun stepPage(context: Context, appWidgetId: Int, delta: Int) {
            try {
                val flutterPrefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                val jsonStr = flutterPrefs.getString("flutter.widget_alerts_json", null)
                val totalItems = if (!jsonStr.isNullOrEmpty()) {
                    JSONObject(jsonStr).optJSONArray("items")?.length() ?: 0
                } else 0
                val totalPages = ((totalItems + TILES_PER_PAGE - 1) / TILES_PER_PAGE).coerceAtLeast(1)

                val bentoPrefs = context.getSharedPreferences(PREFS_BENTO, Context.MODE_PRIVATE)
                val current = bentoPrefs.getInt("$KEY_PAGE_PREFIX$appWidgetId", 0)
                val next = ((current + delta) % totalPages + totalPages) % totalPages
                bentoPrefs.edit().putInt("$KEY_PAGE_PREFIX$appWidgetId", next).apply()
            } catch (_: Exception) {}
        }

        private fun setRefreshingState(context: Context, refreshing: Boolean) {
            try {
                val manager = AppWidgetManager.getInstance(context)
                val ids = manager.getAppWidgetIds(
                    ComponentName(context, AlarmerBentoWidgetProvider::class.java)
                )
                if (ids != null && ids.isNotEmpty()) {
                    for (id in ids) {
                        val views = RemoteViews(context.packageName, R.layout.alarmer_bento_widget_layout)
                        views.setTextViewText(R.id.bento_refresh_btn, if (refreshing) "…" else "⟳")
                        manager.partiallyUpdateAppWidget(id, views)
                    }
                }
            } catch (_: Exception) {}
        }

        private fun showCooldownHint(context: Context) {
            try {
                val manager = AppWidgetManager.getInstance(context)
                val ids = manager.getAppWidgetIds(
                    ComponentName(context, AlarmerBentoWidgetProvider::class.java)
                )
                if (ids != null && ids.isNotEmpty()) {
                    for (id in ids) {
                        val views = RemoteViews(context.packageName, R.layout.alarmer_bento_widget_layout)
                        views.setTextViewText(R.id.bento_refresh_btn, "⏳")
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
                    ComponentName(context, AlarmerBentoWidgetProvider::class.java)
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
                val views = RemoteViews(context.packageName, R.layout.alarmer_bento_widget_layout)

                // PendingIntents: Refresh, Quick Add, Open App, Page Prev/Next
                val refreshIntent = Intent(context, AlarmerBentoWidgetProvider::class.java).apply {
                    action = ACTION_BENTO_REFRESH
                }
                val refreshPending = PendingIntent.getBroadcast(
                    context,
                    201,
                    refreshIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setOnClickPendingIntent(R.id.bento_refresh_btn, refreshPending)

                val addIntent = Intent(context, MainActivity::class.java).apply {
                    action = AlarmerAppWidgetProvider.ACTION_OPEN_CREATE_ALERT
                    putExtra(AlarmerAppWidgetProvider.EXTRA_OPEN_CREATE_ALERT, true)
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP
                }
                val addPending = PendingIntent.getActivity(
                    context,
                    202,
                    addIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setOnClickPendingIntent(R.id.bento_add_btn, addPending)

                val openAppIntent = Intent(context, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP
                }
                val openAppPending = PendingIntent.getActivity(
                    context,
                    203,
                    openAppIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setOnClickPendingIntent(R.id.bento_header_brand, openAppPending)

                val prevIntent = Intent(context, AlarmerBentoWidgetProvider::class.java).apply {
                    action = ACTION_BENTO_PREV_PAGE
                    putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
                }
                val prevPending = PendingIntent.getBroadcast(
                    context,
                    3000 + appWidgetId,
                    prevIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setOnClickPendingIntent(R.id.bento_prev_btn, prevPending)

                val nextIntent = Intent(context, AlarmerBentoWidgetProvider::class.java).apply {
                    action = ACTION_BENTO_NEXT_PAGE
                    putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
                }
                val nextPending = PendingIntent.getBroadcast(
                    context,
                    4000 + appWidgetId,
                    nextIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setOnClickPendingIntent(R.id.bento_next_btn, nextPending)

                // Read shared Flutter widget payload
                val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                val jsonStr = prefs.getString("flutter.widget_alerts_json", null)
                val hasAuthoritativeTheme = prefs.contains("flutter.widget_is_dark")
                var isDark = if (hasAuthoritativeTheme) {
                    prefs.getBoolean("flutter.widget_is_dark", true)
                } else {
                    true
                }
                var items = JSONArray()
                var headerTitle = "AlertG"
                var lastUpdated = ""
                var activeCount = 0

                if (!jsonStr.isNullOrEmpty()) {
                    try {
                        val root = JSONObject(jsonStr)
                        items = root.optJSONArray("items") ?: JSONArray()
                        if (!hasAuthoritativeTheme) {
                            val themeObj = root.optJSONObject("theme")
                            isDark = when {
                                themeObj != null && themeObj.has("isDark") -> themeObj.optInt("isDark", 1) != 0
                                root.has("isDark") -> root.optBoolean("isDark", true)
                                else -> true
                            }
                        }
                        headerTitle = root.optString("title", "AlertG").ifBlank { "AlertG" }
                        lastUpdated = root.optString("lastUpdated", "")
                        activeCount = root.optInt("activeCount", items.length())
                    } catch (_: Exception) {}
                }

                // Apply 2-Theme styling to shell & header
                views.setInt(
                    R.id.bento_root,
                    "setBackgroundResource",
                    if (isDark) R.drawable.widget_background_dark else R.drawable.widget_background_light
                )
                views.setInt(
                    R.id.bento_add_btn,
                    "setBackgroundResource",
                    if (isDark) R.drawable.widget_add_pill_dark else R.drawable.widget_add_pill_light
                )
                views.setInt(
                    R.id.bento_refresh_btn,
                    "setBackgroundResource",
                    if (isDark) R.drawable.widget_live_pill_dark else R.drawable.widget_live_pill_light
                )
                views.setInt(
                    R.id.bento_prev_btn,
                    "setBackgroundResource",
                    if (isDark) R.drawable.widget_add_pill_dark else R.drawable.widget_add_pill_light
                )
                views.setInt(
                    R.id.bento_next_btn,
                    "setBackgroundResource",
                    if (isDark) R.drawable.widget_add_pill_dark else R.drawable.widget_add_pill_light
                )

                val primaryTextColor = if (isDark) 0xFFF8FAFC.toInt() else 0xFF0F172A.toInt()
                val secondaryTextColor = if (isDark) 0xFF94A3B8.toInt() else 0xFF64748B.toInt()
                val liveColor = if (isDark) 0xFF10B981.toInt() else 0xFF059669.toInt()
                val addColor = if (isDark) 0xFF38BDF8.toInt() else 0xFF0284C7.toInt()

                views.setTextColor(R.id.bento_live_dot, liveColor)
                views.setTextColor(R.id.bento_header_title, primaryTextColor)
                views.setTextColor(R.id.bento_time_text, secondaryTextColor)
                views.setTextColor(R.id.bento_prev_btn, secondaryTextColor)
                views.setTextColor(R.id.bento_next_btn, secondaryTextColor)
                views.setTextColor(R.id.bento_page_label, secondaryTextColor)
                views.setTextColor(R.id.bento_add_btn, addColor)
                views.setTextColor(R.id.bento_refresh_btn, liveColor)

                views.setTextViewText(R.id.bento_header_title, headerTitle)
                views.setTextViewText(R.id.bento_refresh_btn, "⟳")

                // Free-plan lock state: hide live tiles/controls and deep-link to SubscriptionPlansPage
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
                        204,
                        openPlansIntent,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                    )
                    views.setViewVisibility(R.id.bento_grid_container, View.GONE)
                    views.setViewVisibility(R.id.bento_pager_group, View.GONE)
                    views.setViewVisibility(R.id.bento_add_btn, View.GONE)
                    views.setViewVisibility(R.id.bento_refresh_btn, View.GONE)
                    views.setViewVisibility(R.id.bento_locked_container, View.VISIBLE)
                    views.setTextColor(
                        R.id.bento_live_dot,
                        if (isDark) 0xFFFBBF24.toInt() else 0xFFB45309.toInt()
                    )
                    views.setTextViewText(R.id.bento_time_text, "• ویژه Plus و Premium")
                    views.setTextColor(R.id.bento_locked_title, primaryTextColor)
                    views.setTextColor(R.id.bento_locked_subtitle, secondaryTextColor)
                    views.setInt(
                        R.id.bento_locked_cta,
                        "setBackgroundResource",
                        if (isDark) R.drawable.badge_done_dark else R.drawable.badge_done_light
                    )
                    views.setTextColor(
                        R.id.bento_locked_cta,
                        if (isDark) 0xFFFBBF24.toInt() else 0xFFB45309.toInt()
                    )
                    views.setOnClickPendingIntent(R.id.bento_locked_container, openPlansPending)
                    views.setOnClickPendingIntent(R.id.bento_locked_cta, openPlansPending)
                    appWidgetManager.updateAppWidget(appWidgetId, views)
                    return
                }

                views.setViewVisibility(R.id.bento_locked_container, View.GONE)
                views.setViewVisibility(R.id.bento_grid_container, View.VISIBLE)
                views.setViewVisibility(R.id.bento_add_btn, View.VISIBLE)
                views.setViewVisibility(R.id.bento_refresh_btn, View.VISIBLE)

                val metaSuffix = if (lastUpdated.isNotEmpty()) {
                    "• $activeCount فعال • $lastUpdated"
                } else {
                    "• $activeCount فعال"
                }
                views.setTextViewText(R.id.bento_time_text, metaSuffix)

                // Compute pagination (4 tiles per page)
                val totalItems = items.length()
                val totalPages = ((totalItems + TILES_PER_PAGE - 1) / TILES_PER_PAGE).coerceAtLeast(1)
                val bentoPrefs = context.getSharedPreferences(PREFS_BENTO, Context.MODE_PRIVATE)
                val safePage = bentoPrefs.getInt("$KEY_PAGE_PREFIX$appWidgetId", 0).coerceIn(0, totalPages - 1)

                if (totalPages > 1) {
                    views.setViewVisibility(R.id.bento_pager_group, View.VISIBLE)
                    views.setTextViewText(R.id.bento_page_label, "${safePage + 1}/$totalPages")
                } else {
                    views.setViewVisibility(R.id.bento_pager_group, View.GONE)
                }

                // Bind each of the 4 Bento tiles
                val startIndex = safePage * TILES_PER_PAGE
                for (slotIndex in 0 until TILES_PER_PAGE) {
                    val slot = SLOTS[slotIndex]
                    val itemIndex = startIndex + slotIndex
                    if (itemIndex < totalItems) {
                        val item = items.optJSONObject(itemIndex)
                        if (item != null) {
                            bindAlertTile(
                                views = views,
                                slot = slot,
                                item = item,
                                isDark = isDark,
                                openAppPending = openAppPending,
                            )
                            continue
                        }
                    }
                    bindEmptyTile(
                        views = views,
                        slot = slot,
                        isDark = isDark,
                        addPending = addPending,
                    )
                }

                appWidgetManager.updateAppWidget(appWidgetId, views)
            } catch (_: Exception) {}
        }

        private fun bindAlertTile(
            views: RemoteViews,
            slot: TileSlots,
            item: JSONObject,
            isDark: Boolean,
            openAppPending: PendingIntent,
        ) {
            val symbol = item.optString("symbol", "—")
            val price = item.optString("price", "—")
            val targetText = item.optString("targetText", "").ifBlank {
                item.optString("subtitle", "آلارم فعال")
            }
            val badge = item.optString("badge", "• 0.00%")
            val isDone = item.optBoolean("isDone", false)
            val isNeutral = item.optBoolean("isNeutral", false)
            val isNearTarget = item.optBoolean("isNearTarget", false)
            val isPositive = item.optBoolean("isPositive", false)
            val proximity = item.optInt("proximity", if (isDone && !isNeutral) 100 else 0).coerceIn(0, 100)

            val isTriggered = isDone && !isNeutral
            val isGoldState = isTriggered || isNearTarget || proximity >= 85

            // State-tinted Bento card background
            val tileBgRes = when {
                isGoldState -> if (isDark) R.drawable.bento_tile_gold_dark else R.drawable.bento_tile_gold_light
                isNeutral -> if (isDark) R.drawable.bento_tile_neutral_dark else R.drawable.bento_tile_neutral_light
                isPositive -> if (isDark) R.drawable.bento_tile_green_dark else R.drawable.bento_tile_green_light
                else -> if (isDark) R.drawable.bento_tile_red_dark else R.drawable.bento_tile_red_light
            }
            views.setInt(slot.tileId, "setBackgroundResource", tileBgRes)
            views.setViewVisibility(slot.contentId, View.VISIBLE)
            views.setViewVisibility(slot.emptyId, View.GONE)
            views.setOnClickPendingIntent(slot.tileId, openAppPending)

            // Typography colors
            val symbolColor = when {
                isTriggered -> if (isDark) 0xFFFBBF24.toInt() else 0xFFB45309.toInt()
                isDark -> 0xFFF8FAFC.toInt()
                else -> 0xFF0F172A.toInt()
            }
            val priceColor = if (isDark) 0xFFF8FAFC.toInt() else 0xFF0F172A.toInt()
            val targetColor = if (isDark) 0xFF94A3B8.toInt() else 0xFF475569.toInt()

            val priceSp = when {
                price.length <= 8 -> 20f
                price.length <= 11 -> 17.5f
                price.length <= 14 -> 15.5f
                else -> 13.5f
            }

            views.setTextViewText(slot.symbolId, symbol)
            views.setTextColor(slot.symbolId, symbolColor)
            views.setTextViewText(slot.priceId, price)
            views.setTextColor(slot.priceId, priceColor)
            views.setTextViewTextSize(slot.priceId, TypedValue.COMPLEX_UNIT_SP, priceSp)
            views.setTextViewText(slot.targetId, targetText)
            views.setTextColor(slot.targetId, targetColor)

            // Compact badge
            views.setTextViewText(slot.badgeId, badge)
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

            // Clean directional progress strip (no confusing % text)
            val allBars = intArrayOf(
                slot.barGreenDark,
                slot.barRedDark,
                slot.barGoldDark,
                slot.barGreenLight,
                slot.barRedLight,
                slot.barGoldLight,
            )
            val activeBarId = when {
                isGoldState -> if (isDark) slot.barGoldDark else slot.barGoldLight
                isNeutral || isPositive -> if (isDark) slot.barGreenDark else slot.barGreenLight
                else -> if (isDark) slot.barRedDark else slot.barRedLight
            }
            for (barId in allBars) {
                views.setViewVisibility(barId, if (barId == activeBarId) View.VISIBLE else View.GONE)
            }
            views.setProgressBar(activeBarId, 100, proximity, false)
        }

        private fun bindEmptyTile(
            views: RemoteViews,
            slot: TileSlots,
            isDark: Boolean,
            addPending: PendingIntent,
        ) {
            views.setInt(
                slot.tileId,
                "setBackgroundResource",
                if (isDark) R.drawable.bento_tile_empty_dark else R.drawable.bento_tile_empty_light
            )
            views.setViewVisibility(slot.contentId, View.GONE)
            views.setViewVisibility(slot.emptyId, View.VISIBLE)
            val mutedColor = if (isDark) 0xFF64748B.toInt() else 0xFF94A3B8.toInt()
            views.setTextColor(slot.emptyPlusId, mutedColor)
            views.setTextColor(slot.emptyLabelId, mutedColor)
            views.setOnClickPendingIntent(slot.tileId, addPending)
        }
    }
}
