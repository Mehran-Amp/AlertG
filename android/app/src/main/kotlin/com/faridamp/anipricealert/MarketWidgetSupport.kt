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
import org.json.JSONObject
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap

/**
 * Shared client-side market filtering, active-alert filtering, and scrollable rendering engine
 * for the 4 specialized Home Screen Market Widgets:
 *   1. Crypto (`crypto`)
 *   2. US & Global Stocks (`us_stocks`)
 *   3. Tehran Bourse (`tehran_bourse`)
 *   4. Gold & FX (`gold_fx`)
 *
 * ZERO EXTRA SERVER LOAD:
 * - Reads exclusively from the single shared `FlutterSharedPreferences["flutter.widget_alerts_json"]` cache
 * - All manual refresh taps go through `AniPriceAlertAppWidgetProvider.refreshPricesInBackground(isManual = true)`
 *   using the exact same global 60s cooldown (`KEY_LAST_NETWORK_REFRESH_MS`).
 * - Scrollable `ListView` (`mkt_listview`) of fixed-height `76dp` 2-column Bento pair rows (`anipricealert_bento_row_item.xml`)
 *   with zero pagination buttons or tabs.
 */
object MarketWidgetSupport {

    const val MARKET_CRYPTO = "crypto"
    const val MARKET_US_STOCKS = "us_stocks"
    const val MARKET_TEHRAN_BOURSE = "tehran_bourse"
    const val MARKET_GOLD_FX = "gold_fx"

    private val lastBoundStructuralState = ConcurrentHashMap<Int, String>()
    private val lastNotifiedListSignature = ConcurrentHashMap<Int, String>()

    fun invalidateBoundState() {
        lastBoundStructuralState.clear()
        lastNotifiedListSignature.clear()
    }

    data class MarketSpec(
        val group: String,
        val titleFa: String,
        val emptyMsgFa: String,
        val accentDark: Int,
        val accentLight: Int,
        val actionRefresh: String,
        val requestCodeBase: Int
    )

    private val CRYPTO_MACRO_SYMBOLS = setOf(
        "TOTAL", "TOTAL2", "TOTAL3", "BTC.D", "USDT.D", "ETH.D", "CRYPTO_FGI"
    )
    private val BOURSE_IRAN_SYMBOLS = setOf(
        "TEDPIX", "TEDPIX_EQUAL", "IFX",
        "AYAR", "TALA", "ZAR", "KAHROBA", "GOHAR", "NAAB", "NAFIS", "TALT", "ALTUN",
        "MESGHAL_ETF", "JAVAHER", "ZARFAM",
        "AHRAM", "JAHESH", "TAVAN", "SHETAB", "MOJ", "BIDAR",
        "PALAYESH", "DARA1", "FIRUZEH", "SERVO", "TEMESHK", "KARAMAD", "ATLAS",
        "FOOLAD", "FEMELLI", "FARES", "SHEPNA", "SHETRAN", "VEBMELAT", "KHODRO",
        "KHASAPA", "SHASTA", "VEBSADER", "VETEJARAT", "VEPASAR", "VEBANK", "VESEPAH",
        "VEGHADIR", "VEMAADEN", "KEGOL", "KECHAD", "NOURI", "PARSAN", "TAPICO",
        "SHEPDIS", "ZAGROS", "SHESEPA", "FAKHOOZ", "FASMIN", "FAYRA", "AKHABER",
        "HAMRAH", "KHAVAR", "KHEGOSTAR", "KHATOUR", "HATOKA", "KERMAN", "SHABANDAR",
        "SHABRIZ", "LOTUS"
    )
    private val GLOBAL_GOLD_FX_SYMBOLS = setOf(
        "GOLD", "GC=F", "SILVER", "SI=F", "XAUUSD", "XAGUSD", "XAU", "XAG",
        "XAU_USD", "XAG_USD", "PLATINUM", "PL=F", "PALLADIUM", "PA=F",
        "DXY", "DX-Y.NYB", "EURUSD", "GBPUSD", "USDJPY", "USDCHF", "USDCAD",
        "AUDUSD", "NZDUSD", "EURGBP", "EURJPY", "GBPJPY", "USDTRY", "USDAED"
    )

    fun isTrulyActiveItem(item: JSONObject): Boolean {
        if (item.has("isTrulyActive")) {
            return item.optBoolean("isTrulyActive", true)
        }
        val isActive = item.optBoolean("isActive", true)
        val isTriggered = item.optBoolean("isTriggered", false)
        val isPaused = item.optBoolean("isPaused", false)
        val isDone = item.optBoolean("isDone", false)
        return isActive && !isTriggered && !isPaused && !isDone
    }

    fun resolveMarketGroup(item: JSONObject): String {
        val explicit = item.optString("marketGroup", "").trim()
        if (explicit == MARKET_CRYPTO ||
            explicit == MARKET_US_STOCKS ||
            explicit == MARKET_TEHRAN_BOURSE ||
            explicit == MARKET_GOLD_FX
        ) {
            return explicit
        }

        val ex = item.optString("exchangeId", "").lowercase(Locale.ROOT).trim()
        val sym = item.optString("rawSymbol", "").uppercase(Locale.ROOT).trim()
        val curr = item.optString("counterCurrency", "").uppercase(Locale.ROOT).trim()
        val isBourse = item.optBoolean("isBourseAsset", false)

        if (isBourse || ex == "tsetmc" || ex == "iran_bourse" || curr == "IRR" || curr.contains("ریال") || ex == "tse") {
            return MARKET_TEHRAN_BOURSE
        }
        if (ex == "iran_market" || ex == "iran_domestic") {
            if (sym in BOURSE_IRAN_SYMBOLS) return MARKET_TEHRAN_BOURSE
            if (sym.startsWith("USDT_")) return MARKET_CRYPTO
            return MARKET_GOLD_FX
        }
        if (ex == "forex" || ex == "metals" || ex == "commodities") {
            return MARKET_GOLD_FX
        }
        if (ex == "tabdeal" || ex == "kifpool") {
            if (sym.startsWith("GOLD_") || sym.startsWith("XAUT") || sym.startsWith("PAXG")) {
                return MARKET_GOLD_FX
            }
            return MARKET_CRYPTO
        }
        if (sym in CRYPTO_MACRO_SYMBOLS) return MARKET_CRYPTO
        if (ex == "global_stocks" || ex == "stocks" || ex == "wallstreet" || ex == "yahoo" || ex == "macro" || ex == "bonds") {
            if (sym in GLOBAL_GOLD_FX_SYMBOLS || sym.endsWith("=X")) {
                return MARKET_GOLD_FX
            }
            return MARKET_US_STOCKS
        }
        return MARKET_CRYPTO
    }

    fun readThemeAndPayload(context: Context): Triple<Boolean, JSONObject?, List<JSONObject>> {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val jsonStr = prefs.getString("flutter.widget_alerts_json", null)
        val hasAuthoritativeTheme = prefs.contains("flutter.widget_is_dark")
        var isDark = if (hasAuthoritativeTheme) prefs.getBoolean("flutter.widget_is_dark", true) else true
        var root: JSONObject? = null
        val activeItems = ArrayList<JSONObject>()

        if (!jsonStr.isNullOrEmpty()) {
            try {
                val parsed = JSONObject(jsonStr)
                root = parsed
                if (!hasAuthoritativeTheme) {
                    val t = parsed.optJSONObject("theme")
                    isDark = when {
                        t != null && t.has("isDark") -> t.optInt("isDark", 1) != 0
                        parsed.has("isDark") -> parsed.optBoolean("isDark", true)
                        else -> true
                    }
                }
                val arr = parsed.optJSONArray("items")
                if (arr != null) {
                    for (i in 0 until arr.length()) {
                        val obj = arr.optJSONObject(i) ?: continue
                        if (isTrulyActiveItem(obj)) {
                            activeItems.add(obj)
                        }
                    }
                }
            } catch (_: Exception) {}
        }
        return Triple(isDark, root, activeItems)
    }

    fun setRefreshingState(
        context: Context,
        providerClass: Class<out AppWidgetProvider>,
        refreshing: Boolean
    ) {
        try {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, providerClass))
            if (ids != null && ids.isNotEmpty()) {
                for (id in ids) {
                    val views = RemoteViews(context.packageName, R.layout.anipricealert_market_widget_layout)
                    views.setTextViewText(R.id.mkt_refresh_btn, if (refreshing) "…" else "⟳")
                    manager.partiallyUpdateAppWidget(id, views)
                }
            }
        } catch (_: Exception) {}
    }

    fun showCooldownHint(
        context: Context,
        providerClass: Class<out AppWidgetProvider>
    ) {
        try {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, providerClass))
            if (ids != null && ids.isNotEmpty()) {
                for (id in ids) {
                    val views = RemoteViews(context.packageName, R.layout.anipricealert_market_widget_layout)
                    views.setTextViewText(R.id.mkt_refresh_btn, "⏳")
                    manager.partiallyUpdateAppWidget(id, views)
                }
                Handler(Looper.getMainLooper()).postDelayed({
                    setRefreshingState(context, providerClass, false)
                }, 1500L)
            }
        } catch (_: Exception) {}
    }

    fun updateAllWidgets(
        context: Context,
        providerClass: Class<out AppWidgetProvider>,
        spec: MarketSpec
    ) {
        try {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, providerClass))
            if (ids != null && ids.isNotEmpty()) {
                for (id in ids) {
                    updateAppWidget(context, manager, id, providerClass, spec)
                }
            }
        } catch (_: Exception) {}
    }

    fun clearBoundStateForWidget(appWidgetId: Int) {
        lastBoundStructuralState.remove(appWidgetId)
    }

    fun updateAppWidget(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        providerClass: Class<out AppWidgetProvider>,
        spec: MarketSpec,
        forceFullRebind: Boolean = false
    ) {
        try {
            val (isDark, root, allActiveItems) = readThemeAndPayload(context)
            val marketItems = allActiveItems.filter { resolveMarketGroup(it) == spec.group }
            val lastUpdated = root?.optString("lastUpdated", "").orEmpty()
            val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val usePersianDigits = if (prefs.contains("flutter.widget_persian_digits")) {
                prefs.getBoolean("flutter.widget_persian_digits", false)
            } else {
                root?.optBoolean("persianDigits", false) ?: false
            }

            val rawCount = marketItems.size.toString()
            val countStr = if (usePersianDigits) AniPriceAlertCalendarHelper.toPersianDigits(rawCount) else rawCount
            val timeStr = if (usePersianDigits) AniPriceAlertCalendarHelper.toPersianDigits(lastUpdated) else lastUpdated
            val metaText = if (timeStr.isNotEmpty()) {
                "• $countStr فعال • $timeStr"
            } else {
                "• $countStr فعال"
            }

            val isLocked = AniPriceAlertAppWidgetProvider.isWidgetLocked(context)
            val isEmpty = marketItems.isEmpty()
            val structuralState = "${spec.group}|$isDark|$isLocked|$isEmpty"
            val listSig = buildString(marketItems.size * 48 + 16) {
                append(spec.group).append('|').append(isDark).append('|')
                for (item in marketItems) {
                    append(item.optString("symbol", "")).append(':')
                        .append(item.optString("price", "")).append(':')
                        .append(item.optString("targetText", "")).append(':')
                        .append(item.optString("badge", "")).append(':')
                        .append(item.optBoolean("isNeutral", false)).append(':')
                        .append(item.optBoolean("isNearTarget", false)).append(':')
                        .append(item.optBoolean("isPositive", false)).append(':')
                        .append(item.optInt("proximity", 0)).append(';')
                }
            }

            if (!forceFullRebind && !isLocked && !isEmpty && lastBoundStructuralState[appWidgetId] == structuralState) {
                val partialViews = RemoteViews(context.packageName, R.layout.anipricealert_market_widget_layout)
                partialViews.setTextViewText(R.id.mkt_header_title, spec.titleFa)
                partialViews.setTextViewText(R.id.mkt_time_text, metaText)
                partialViews.setTextViewText(R.id.mkt_refresh_btn, "⟳")
                appWidgetManager.partiallyUpdateAppWidget(appWidgetId, partialViews)
                if (lastNotifiedListSignature[appWidgetId] != listSig) {
                    lastNotifiedListSignature[appWidgetId] = listSig
                    appWidgetManager.notifyAppWidgetViewDataChanged(appWidgetId, R.id.mkt_listview)
                }
                return
            }

            val views = RemoteViews(context.packageName, R.layout.anipricealert_market_widget_layout)

            val refreshIntent = Intent(context, providerClass).apply {
                action = spec.actionRefresh
            }
            val refreshPending = PendingIntent.getBroadcast(
                context,
                spec.requestCodeBase + 1,
                refreshIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.mkt_refresh_btn, refreshPending)

            val addIntent = Intent(context, MainActivity::class.java).apply {
                action = AniPriceAlertAppWidgetProvider.ACTION_OPEN_CREATE_ALERT
                putExtra(AniPriceAlertAppWidgetProvider.EXTRA_OPEN_CREATE_ALERT, true)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            val addPending = PendingIntent.getActivity(
                context,
                spec.requestCodeBase + 2,
                addIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.mkt_add_btn, addPending)
            views.setOnClickPendingIntent(R.id.mkt_empty_cta, addPending)
            views.setOnClickPendingIntent(R.id.mkt_empty_container, addPending)

            val openAppIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            val openAppPending = PendingIntent.getActivity(
                context,
                spec.requestCodeBase + 3,
                openAppIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.mkt_header_brand, openAppPending)

            // Theme styling
            views.setInt(
                R.id.mkt_root,
                "setBackgroundResource",
                if (isDark) R.drawable.widget_background_dark else R.drawable.widget_background_light
            )
            views.setInt(
                R.id.mkt_add_btn,
                "setBackgroundResource",
                if (isDark) R.drawable.widget_add_pill_dark else R.drawable.widget_add_pill_light
            )
            views.setInt(
                R.id.mkt_refresh_btn,
                "setBackgroundResource",
                if (isDark) R.drawable.widget_live_pill_dark else R.drawable.widget_live_pill_light
            )

            val primaryTextColor = if (isDark) 0xFFF8FAFC.toInt() else 0xFF0F172A.toInt()
            val secondaryTextColor = if (isDark) 0xFF94A3B8.toInt() else 0xFF64748B.toInt()
            val accentColor = if (isDark) spec.accentDark else spec.accentLight
            val addColor = if (isDark) 0xFF38BDF8.toInt() else 0xFF0284C7.toInt()
            val refreshColor = if (isDark) 0xFF10B981.toInt() else 0xFF059669.toInt()

            views.setTextColor(R.id.mkt_live_dot, accentColor)
            views.setTextColor(R.id.mkt_header_title, primaryTextColor)
            views.setTextColor(R.id.mkt_time_text, secondaryTextColor)
            views.setTextColor(R.id.mkt_add_btn, addColor)
            views.setTextColor(R.id.mkt_refresh_btn, refreshColor)

            views.setTextViewText(R.id.mkt_header_title, spec.titleFa)
            views.setTextViewText(R.id.mkt_refresh_btn, "⟳")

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
                    spec.requestCodeBase + 4,
                    openPlansIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setViewVisibility(R.id.mkt_grid_container, View.GONE)
                views.setViewVisibility(R.id.mkt_empty_container, View.GONE)
                views.setViewVisibility(R.id.mkt_add_btn, View.GONE)
                views.setViewVisibility(R.id.mkt_refresh_btn, View.GONE)
                views.setViewVisibility(R.id.mkt_locked_container, View.VISIBLE)
                views.setTextColor(
                    R.id.mkt_live_dot,
                    if (isDark) 0xFFFBBF24.toInt() else 0xFFB45309.toInt()
                )
                views.setTextViewText(R.id.mkt_time_text, "• ویژه Plus و Premium")
                views.setTextColor(R.id.mkt_locked_title, primaryTextColor)
                views.setTextColor(R.id.mkt_locked_subtitle, secondaryTextColor)
                views.setInt(
                    R.id.mkt_locked_cta,
                    "setBackgroundResource",
                    if (isDark) R.drawable.badge_done_dark else R.drawable.badge_done_light
                )
                views.setTextColor(
                    R.id.mkt_locked_cta,
                    if (isDark) 0xFFFBBF24.toInt() else 0xFFB45309.toInt()
                )
                views.setOnClickPendingIntent(R.id.mkt_locked_container, openPlansPending)
                views.setOnClickPendingIntent(R.id.mkt_locked_cta, openPlansPending)
                lastBoundStructuralState[appWidgetId] = structuralState
                appWidgetManager.updateAppWidget(appWidgetId, views)
                return
            }

            views.setViewVisibility(R.id.mkt_locked_container, View.GONE)
            views.setViewVisibility(R.id.mkt_add_btn, View.VISIBLE)
            views.setViewVisibility(R.id.mkt_refresh_btn, View.VISIBLE)
            views.setTextViewText(R.id.mkt_time_text, metaText)

            if (isEmpty) {
                views.setViewVisibility(R.id.mkt_grid_container, View.GONE)
                views.setViewVisibility(R.id.mkt_empty_container, View.VISIBLE)
                views.setTextViewText(R.id.mkt_empty_title, spec.emptyMsgFa)
                views.setTextColor(R.id.mkt_empty_title, primaryTextColor)
                views.setTextColor(R.id.mkt_empty_subtitle, secondaryTextColor)
                views.setInt(
                    R.id.mkt_empty_cta,
                    "setBackgroundResource",
                    if (isDark) R.drawable.widget_add_pill_dark else R.drawable.widget_add_pill_light
                )
                views.setTextColor(R.id.mkt_empty_cta, addColor)
                lastBoundStructuralState[appWidgetId] = structuralState
                appWidgetManager.updateAppWidget(appWidgetId, views)
                return
            }

            views.setViewVisibility(R.id.mkt_empty_container, View.GONE)
            views.setViewVisibility(R.id.mkt_grid_container, View.VISIBLE)

            val serviceIntent = Intent(context, AniPriceAlertWidgetService::class.java).apply {
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
                putExtra(AniPriceAlertWidgetService.EXTRA_WIDGET_MODE, AniPriceAlertWidgetService.MODE_MARKET)
                putExtra(AniPriceAlertWidgetService.EXTRA_MARKET_GROUP, spec.group)
                data = Uri.parse(toUri(Intent.URI_INTENT_SCHEME))
            }
            views.setRemoteAdapter(R.id.mkt_listview, serviceIntent)

            val rowClickTemplateIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            val rowClickPending = PendingIntent.getActivity(
                context,
                spec.requestCodeBase + 500 + appWidgetId,
                rowClickTemplateIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
            )
            views.setPendingIntentTemplate(R.id.mkt_listview, rowClickPending)

            lastBoundStructuralState[appWidgetId] = structuralState
            lastNotifiedListSignature[appWidgetId] = listSig

            appWidgetManager.updateAppWidget(appWidgetId, views)
            appWidgetManager.notifyAppWidgetViewDataChanged(appWidgetId, R.id.mkt_listview)
        } catch (_: Exception) {}
    }
}

abstract class BaseMarketWidgetProvider : AppWidgetProvider() {

    protected abstract val marketSpec: MarketWidgetSupport.MarketSpec

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            marketSpec.actionRefresh -> {
                if (AniPriceAlertAppWidgetProvider.isWidgetLocked(context)) {
                    AniPriceAlertAppWidgetProvider.updateAllWidgets(context)
                    return
                }
                val cooldownSec = AniPriceAlertAppWidgetProvider.remainingManualCooldownSec(context)
                if (cooldownSec > 0) {
                    MarketWidgetSupport.showCooldownHint(context, this::class.java)
                    return
                }
                MarketWidgetSupport.setRefreshingState(context, this::class.java, true)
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
                MarketWidgetSupport.updateAllWidgets(context, this::class.java, marketSpec)
            }
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            MarketWidgetSupport.clearBoundStateForWidget(appWidgetId)
            MarketWidgetSupport.updateAppWidget(
                context,
                appWidgetManager,
                appWidgetId,
                this::class.java,
                marketSpec,
                forceFullRebind = true
            )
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
}
