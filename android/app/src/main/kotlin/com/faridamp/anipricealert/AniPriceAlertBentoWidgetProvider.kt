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
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.ConcurrentHashMap

/**
 * Modern 4x2 Scrollable Bento Grid Home Screen AppWidget Provider for ANI PriceAlert.
 *
 * - Vertical scrollable ListView (`bento_listview`) of 2-column Bento pair rows
 *   (`anipricealert_bento_row_item.xml`) with fixed standard row height (`76dp`)
 * - Zero pagination buttons or tabs
 * - Ultra-slim header with live indicator, Quick Add (`＋`), and Silent Parallel Refresh (`⟳`)
 * - Anti-flicker partial header updates + single `notifyAppWidgetViewDataChanged`
 * - Full Obsidian Dark & Crisp Light theme parity synced automatically from app settings
 */
class AniPriceAlertBentoWidgetProvider : AppWidgetProvider() {

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            ACTION_BENTO_REFRESH -> {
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
            AniPriceAlertAppWidgetProvider.ACTION_WIDGET_DATA_UPDATED -> {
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
        const val ACTION_BENTO_REFRESH = "com.faridamp.anipricealert.ACTION_BENTO_REFRESH"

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
                    ComponentName(context, AniPriceAlertBentoWidgetProvider::class.java)
                )
                if (ids != null && ids.isNotEmpty()) {
                    for (id in ids) {
                        val views = RemoteViews(context.packageName, R.layout.anipricealert_bento_widget_layout)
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
                    ComponentName(context, AniPriceAlertBentoWidgetProvider::class.java)
                )
                if (ids != null && ids.isNotEmpty()) {
                    for (id in ids) {
                        val views = RemoteViews(context.packageName, R.layout.anipricealert_bento_widget_layout)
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
                    ComponentName(context, AniPriceAlertBentoWidgetProvider::class.java)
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
                val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                val jsonStr = prefs.getString("flutter.widget_alerts_json", null)
                val hasAuthoritativeTheme = prefs.contains("flutter.widget_is_dark")
                var isDark = if (hasAuthoritativeTheme) {
                    prefs.getBoolean("flutter.widget_is_dark", true)
                } else {
                    true
                }
                var root: JSONObject? = null
                var items = JSONArray()
                var headerTitle = "ANI PriceAlert"
                var lastUpdated = ""
                var activeCount = 0

                if (!jsonStr.isNullOrEmpty()) {
                    try {
                        val parsed = JSONObject(jsonStr)
                        root = parsed
                        items = parsed.optJSONArray("items") ?: JSONArray()
                        if (!hasAuthoritativeTheme) {
                            val themeObj = parsed.optJSONObject("theme")
                            isDark = when {
                                themeObj != null && themeObj.has("isDark") -> themeObj.optInt("isDark", 1) != 0
                                parsed.has("isDark") -> parsed.optBoolean("isDark", true)
                                else -> true
                            }
                        }
                        headerTitle = parsed.optString("title", "ANI PriceAlert").ifBlank { "ANI PriceAlert" }
                        lastUpdated = parsed.optString("lastUpdated", "")
                        activeCount = parsed.optInt("activeCount", items.length())
                    } catch (_: Exception) {}
                }

                val isLocked = AniPriceAlertAppWidgetProvider.isWidgetLocked(context)
                val isEmpty = items.length() == 0
                val structuralState = "$isDark|$isLocked|$isEmpty"
                val listSig = "$isDark|${AniPriceAlertAppWidgetProvider.computeListItemsVisualSignature(root)}"
                val metaSuffix = if (lastUpdated.isNotEmpty()) {
                    "• $activeCount فعال • $lastUpdated"
                } else {
                    "• $activeCount فعال"
                }

                if (!forceFullRebind && !isLocked && !isEmpty && lastBoundStructuralState[appWidgetId] == structuralState) {
                    val partialViews = RemoteViews(context.packageName, R.layout.anipricealert_bento_widget_layout)
                    partialViews.setTextViewText(R.id.bento_header_title, headerTitle)
                    partialViews.setTextViewText(R.id.bento_time_text, metaSuffix)
                    partialViews.setTextViewText(R.id.bento_refresh_btn, "⟳")
                    appWidgetManager.partiallyUpdateAppWidget(appWidgetId, partialViews)
                    if (lastNotifiedListSignature[appWidgetId] != listSig) {
                        lastNotifiedListSignature[appWidgetId] = listSig
                        appWidgetManager.notifyAppWidgetViewDataChanged(appWidgetId, R.id.bento_listview)
                    }
                    return
                }

                val views = RemoteViews(context.packageName, R.layout.anipricealert_bento_widget_layout)

                // PendingIntents: Refresh, Quick Add, Open App
                val refreshIntent = Intent(context, AniPriceAlertBentoWidgetProvider::class.java).apply {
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
                    action = AniPriceAlertAppWidgetProvider.ACTION_OPEN_CREATE_ALERT
                    putExtra(AniPriceAlertAppWidgetProvider.EXTRA_OPEN_CREATE_ALERT, true)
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
                views.setOnClickPendingIntent(R.id.bento_empty_cta, addPending)
                views.setOnClickPendingIntent(R.id.bento_empty_container, addPending)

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

                val primaryTextColor = if (isDark) 0xFFF8FAFC.toInt() else 0xFF0F172A.toInt()
                val secondaryTextColor = if (isDark) 0xFF94A3B8.toInt() else 0xFF64748B.toInt()
                val liveColor = if (isDark) 0xFF10B981.toInt() else 0xFF059669.toInt()
                val addColor = if (isDark) 0xFF38BDF8.toInt() else 0xFF0284C7.toInt()

                views.setTextColor(R.id.bento_live_dot, liveColor)
                views.setTextColor(R.id.bento_header_title, primaryTextColor)
                views.setTextColor(R.id.bento_time_text, secondaryTextColor)
                views.setTextColor(R.id.bento_add_btn, addColor)
                views.setTextColor(R.id.bento_refresh_btn, liveColor)

                views.setTextViewText(R.id.bento_header_title, headerTitle)
                views.setTextViewText(R.id.bento_refresh_btn, "⟳")

                // Free-plan lock state: hide live tiles/controls and deep-link to SubscriptionPlansPage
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
                        204,
                        openPlansIntent,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                    )
                    views.setViewVisibility(R.id.bento_grid_container, View.GONE)
                    views.setViewVisibility(R.id.bento_empty_container, View.GONE)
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
                    lastBoundStructuralState[appWidgetId] = structuralState
                    appWidgetManager.updateAppWidget(appWidgetId, views)
                    return
                }

                views.setViewVisibility(R.id.bento_locked_container, View.GONE)
                views.setViewVisibility(R.id.bento_add_btn, View.VISIBLE)
                views.setViewVisibility(R.id.bento_refresh_btn, View.VISIBLE)
                views.setTextViewText(R.id.bento_time_text, metaSuffix)

                if (isEmpty) {
                    views.setViewVisibility(R.id.bento_grid_container, View.GONE)
                    views.setViewVisibility(R.id.bento_empty_container, View.VISIBLE)
                    views.setTextColor(R.id.bento_empty_title, primaryTextColor)
                    views.setInt(
                        R.id.bento_empty_cta,
                        "setBackgroundResource",
                        if (isDark) R.drawable.widget_add_pill_dark else R.drawable.widget_add_pill_light
                    )
                    views.setTextColor(R.id.bento_empty_cta, addColor)
                    lastBoundStructuralState[appWidgetId] = structuralState
                    appWidgetManager.updateAppWidget(appWidgetId, views)
                    return
                }

                views.setViewVisibility(R.id.bento_empty_container, View.GONE)
                views.setViewVisibility(R.id.bento_grid_container, View.VISIBLE)

                val serviceIntent = Intent(context, AniPriceAlertWidgetService::class.java).apply {
                    putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
                    putExtra(AniPriceAlertWidgetService.EXTRA_WIDGET_MODE, AniPriceAlertWidgetService.MODE_BENTO)
                    data = Uri.parse(toUri(Intent.URI_INTENT_SCHEME))
                }
                views.setRemoteAdapter(R.id.bento_listview, serviceIntent)

                val rowClickTemplateIntent = Intent(context, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP
                }
                val rowClickPending = PendingIntent.getActivity(
                    context,
                    2500 + appWidgetId,
                    rowClickTemplateIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                )
                views.setPendingIntentTemplate(R.id.bento_listview, rowClickPending)

                lastBoundStructuralState[appWidgetId] = structuralState
                lastNotifiedListSignature[appWidgetId] = listSig

                appWidgetManager.updateAppWidget(appWidgetId, views)
                appWidgetManager.notifyAppWidgetViewDataChanged(appWidgetId, R.id.bento_listview)
            } catch (_: Exception) {}
        }
    }
}
