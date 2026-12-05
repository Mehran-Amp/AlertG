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
import org.json.JSONObject
import java.util.Locale

/**
 * Shared client-side market filtering, active-alert filtering, and rendering engine
 * for the 4 specialized Home Screen Market Widgets:
 *   1. Crypto (`crypto`)
 *   2. US & Global Stocks (`us_stocks`)
 *   3. Tehran Bourse (`tehran_bourse`)
 *   4. Gold & FX (`gold_fx`)
 *
 * ZERO EXTRA SERVER LOAD:
 * - Reads exclusively from the single shared `FlutterSharedPreferences["flutter.widget_alerts_json"]` cache
 * - All manual refresh taps go through `AlarmerAppWidgetProvider.refreshPricesInBackground(isManual = true)`
 *   using the exact same global 60s cooldown (`KEY_LAST_NETWORK_REFRESH_MS`).
 */
object MarketWidgetSupport {

    const val MARKET_CRYPTO = "crypto"
    const val MARKET_US_STOCKS = "us_stocks"
    const val MARKET_TEHRAN_BOURSE = "tehran_bourse"
    const val MARKET_GOLD_FX = "gold_fx"

    private const val PREFS_MARKET = "AlarmerMarketWidgetsPrefs"
    private const val TILES_PER_PAGE = 4

    data class MarketSpec(
        val group: String,
        val titleFa: String,
        val emptyMsgFa: String,
        val accentDark: Int,
        val accentLight: Int,
        val actionRefresh: String,
        val actionNext: String,
        val actionPrev: String,
        val requestCodeBase: Int
    )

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
        val barGoldLight: Int
    )

    private val SLOTS = arrayOf(
        TileSlots(
            tileId = R.id.mkt_tile_0,
            contentId = R.id.mkt_content_0,
            emptyId = R.id.mkt_empty_0,
            emptyPlusId = R.id.mkt_empty_plus_0,
            emptyLabelId = R.id.mkt_empty_label_0,
            symbolId = R.id.mkt_symbol_0,
            badgeId = R.id.mkt_badge_0,
            priceId = R.id.mkt_price_0,
            targetId = R.id.mkt_target_0,
            barGreenDark = R.id.mkt_bar_green_0,
            barRedDark = R.id.mkt_bar_red_0,
            barGoldDark = R.id.mkt_bar_gold_0,
            barGreenLight = R.id.mkt_bar_green_light_0,
            barRedLight = R.id.mkt_bar_red_light_0,
            barGoldLight = R.id.mkt_bar_gold_light_0
        ),
        TileSlots(
            tileId = R.id.mkt_tile_1,
            contentId = R.id.mkt_content_1,
            emptyId = R.id.mkt_empty_1,
            emptyPlusId = R.id.mkt_empty_plus_1,
            emptyLabelId = R.id.mkt_empty_label_1,
            symbolId = R.id.mkt_symbol_1,
            badgeId = R.id.mkt_badge_1,
            priceId = R.id.mkt_price_1,
            targetId = R.id.mkt_target_1,
            barGreenDark = R.id.mkt_bar_green_1,
            barRedDark = R.id.mkt_bar_red_1,
            barGoldDark = R.id.mkt_bar_gold_1,
            barGreenLight = R.id.mkt_bar_green_light_1,
            barRedLight = R.id.mkt_bar_red_light_1,
            barGoldLight = R.id.mkt_bar_gold_light_1
        ),
        TileSlots(
            tileId = R.id.mkt_tile_2,
            contentId = R.id.mkt_content_2,
            emptyId = R.id.mkt_empty_2,
            emptyPlusId = R.id.mkt_empty_plus_2,
            emptyLabelId = R.id.mkt_empty_label_2,
            symbolId = R.id.mkt_symbol_2,
            badgeId = R.id.mkt_badge_2,
            priceId = R.id.mkt_price_2,
            targetId = R.id.mkt_target_2,
            barGreenDark = R.id.mkt_bar_green_2,
            barRedDark = R.id.mkt_bar_red_2,
            barGoldDark = R.id.mkt_bar_gold_2,
            barGreenLight = R.id.mkt_bar_green_light_2,
            barRedLight = R.id.mkt_bar_red_light_2,
            barGoldLight = R.id.mkt_bar_gold_light_2
        ),
        TileSlots(
            tileId = R.id.mkt_tile_3,
            contentId = R.id.mkt_content_3,
            emptyId = R.id.mkt_empty_3,
            emptyPlusId = R.id.mkt_empty_plus_3,
            emptyLabelId = R.id.mkt_empty_label_3,
            symbolId = R.id.mkt_symbol_3,
            badgeId = R.id.mkt_badge_3,
            priceId = R.id.mkt_price_3,
            targetId = R.id.mkt_target_3,
            barGreenDark = R.id.mkt_bar_green_3,
            barRedDark = R.id.mkt_bar_red_3,
            barGoldDark = R.id.mkt_bar_gold_3,
            barGreenLight = R.id.mkt_bar_green_light_3,
            barRedLight = R.id.mkt_bar_red_light_3,
            barGoldLight = R.id.mkt_bar_gold_light_3
        )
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

    fun handleReceive(
        context: Context,
        intent: Intent,
        providerClass: Class<out AppWidgetProvider>,
        spec: MarketSpec
    ) {
        when (intent.action) {
            spec.actionRefresh -> {
                if (AlarmerAppWidgetProvider.isWidgetLocked(context)) {
                    AlarmerAppWidgetProvider.updateAllWidgets(context)
                    return
                }
                val cooldownSec = AlarmerAppWidgetProvider.remainingManualCooldownSec(context)
                if (cooldownSec > 0) {
                    showCooldownHint(context, providerClass)
                    return
                }
                MarketWidgetSupport.setRefreshingState(context, providerClass, true)
                Thread {
                    try {
                        AlarmerAppWidgetProvider.refreshPricesInBackground(context, isManual = true)
                    } catch (_: Exception) {
                    } finally {
                        AlarmerAppWidgetProvider.updateAllWidgets(context)
                    }
                }.start()
            }
            spec.actionNext, spec.actionPrev -> {
                if (AlarmerAppWidgetProvider.isWidgetLocked(context)) return
                val appWidgetId = intent.getIntExtra(
                    AppWidgetManager.EXTRA_APPWIDGET_ID,
                    AppWidgetManager.INVALID_APPWIDGET_ID
                )
                if (appWidgetId != AppWidgetManager.INVALID_APPWIDGET_ID) {
                    val delta = if (intent.action == spec.actionNext) 1 else -1
                    stepPage(context, appWidgetId, spec.group, delta)
                    updateAppWidget(context, AppWidgetManager.getInstance(context), appWidgetId, providerClass, spec)
                }
            }
            AlarmerAppWidgetProvider.ACTION_WIDGET_DATA_UPDATED -> {
                updateAllWidgets(context, providerClass, spec)
            }
        }
    }

    fun stepPage(context: Context, appWidgetId: Int, marketGroup: String, delta: Int) {
        try {
            val (_, _, activeItems) = readThemeAndPayload(context)
            val filteredCount = activeItems.count { resolveMarketGroup(it) == marketGroup }
            val totalPages = ((filteredCount + TILES_PER_PAGE - 1) / TILES_PER_PAGE).coerceAtLeast(1)
            val mktPrefs = context.getSharedPreferences(PREFS_MARKET, Context.MODE_PRIVATE)
            val key = "${marketGroup}_page_$appWidgetId"
            val current = mktPrefs.getInt(key, 0)
            val next = ((current + delta) % totalPages + totalPages) % totalPages
            mktPrefs.edit().putInt(key, next).apply()
        } catch (_: Exception) {}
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
                    val views = RemoteViews(context.packageName, R.layout.alarmer_market_widget_layout)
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
                    val views = RemoteViews(context.packageName, R.layout.alarmer_market_widget_layout)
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

    fun onDeleted(context: Context, appWidgetIds: IntArray, marketGroup: String) {
        try {
            val prefs = context.getSharedPreferences(PREFS_MARKET, Context.MODE_PRIVATE)
            val editor = prefs.edit()
            for (id in appWidgetIds) {
                editor.remove("${marketGroup}_page_$id")
            }
            editor.apply()
        } catch (_: Exception) {}
    }

    fun updateAppWidget(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        providerClass: Class<out AppWidgetProvider>,
        spec: MarketSpec
    ) {
        try {
            val views = RemoteViews(context.packageName, R.layout.alarmer_market_widget_layout)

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
                action = AlarmerAppWidgetProvider.ACTION_OPEN_CREATE_ALERT
                putExtra(AlarmerAppWidgetProvider.EXTRA_OPEN_CREATE_ALERT, true)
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

            val prevIntent = Intent(context, providerClass).apply {
                action = spec.actionPrev
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
            }
            val prevPending = PendingIntent.getBroadcast(
                context,
                spec.requestCodeBase + 100 + appWidgetId * 2,
                prevIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.mkt_prev_btn, prevPending)

            val nextIntent = Intent(context, providerClass).apply {
                action = spec.actionNext
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
            }
            val nextPending = PendingIntent.getBroadcast(
                context,
                spec.requestCodeBase + 101 + appWidgetId * 2,
                nextIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.mkt_next_btn, nextPending)

            val (isDark, root, allActiveItems) = readThemeAndPayload(context)
            val marketItems = allActiveItems.filter { resolveMarketGroup(it) == spec.group }
            val lastUpdated = root?.optString("lastUpdated", "").orEmpty()
            val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val usePersianDigits = if (prefs.contains("flutter.widget_persian_digits")) {
                prefs.getBoolean("flutter.widget_persian_digits", false)
            } else {
                root?.optBoolean("persianDigits", false) ?: false
            }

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
            views.setInt(
                R.id.mkt_prev_btn,
                "setBackgroundResource",
                if (isDark) R.drawable.widget_add_pill_dark else R.drawable.widget_add_pill_light
            )
            views.setInt(
                R.id.mkt_next_btn,
                "setBackgroundResource",
                if (isDark) R.drawable.widget_add_pill_dark else R.drawable.widget_add_pill_light
            )

            val primaryTextColor = if (isDark) 0xFFF8FAFC.toInt() else 0xFF0F172A.toInt()
            val secondaryTextColor = if (isDark) 0xFF94A3B8.toInt() else 0xFF64748B.toInt()
            val accentColor = if (isDark) spec.accentDark else spec.accentLight
            val addColor = if (isDark) 0xFF38BDF8.toInt() else 0xFF0284C7.toInt()
            val refreshColor = if (isDark) 0xFF10B981.toInt() else 0xFF059669.toInt()

            views.setTextColor(R.id.mkt_live_dot, accentColor)
            views.setTextColor(R.id.mkt_header_title, primaryTextColor)
            views.setTextColor(R.id.mkt_time_text, secondaryTextColor)
            views.setTextColor(R.id.mkt_prev_btn, secondaryTextColor)
            views.setTextColor(R.id.mkt_next_btn, secondaryTextColor)
            views.setTextColor(R.id.mkt_page_label, secondaryTextColor)
            views.setTextColor(R.id.mkt_add_btn, addColor)
            views.setTextColor(R.id.mkt_refresh_btn, refreshColor)

            views.setTextViewText(R.id.mkt_header_title, spec.titleFa)
            views.setTextViewText(R.id.mkt_refresh_btn, "⟳")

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
                    spec.requestCodeBase + 4,
                    openPlansIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setViewVisibility(R.id.mkt_grid_container, View.GONE)
                views.setViewVisibility(R.id.mkt_empty_container, View.GONE)
                views.setViewVisibility(R.id.mkt_pager_group, View.GONE)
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
                appWidgetManager.updateAppWidget(appWidgetId, views)
                return
            }

            views.setViewVisibility(R.id.mkt_locked_container, View.GONE)
            views.setViewVisibility(R.id.mkt_add_btn, View.VISIBLE)
            views.setViewVisibility(R.id.mkt_refresh_btn, View.VISIBLE)

            val rawCount = marketItems.size.toString()
            val countStr = if (usePersianDigits) AlarmerCalendarHelper.toPersianDigits(rawCount) else rawCount
            val timeStr = if (usePersianDigits) AlarmerCalendarHelper.toPersianDigits(lastUpdated) else lastUpdated
            val metaText = if (timeStr.isNotEmpty()) {
                "• $countStr فعال • $timeStr"
            } else {
                "• $countStr فعال"
            }
            views.setTextViewText(R.id.mkt_time_text, metaText)

            if (marketItems.isEmpty()) {
                views.setViewVisibility(R.id.mkt_grid_container, View.GONE)
                views.setViewVisibility(R.id.mkt_pager_group, View.GONE)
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
                appWidgetManager.updateAppWidget(appWidgetId, views)
                return
            }

            views.setViewVisibility(R.id.mkt_empty_container, View.GONE)
            views.setViewVisibility(R.id.mkt_grid_container, View.VISIBLE)

            val totalItems = marketItems.size
            val totalPages = ((totalItems + TILES_PER_PAGE - 1) / TILES_PER_PAGE).coerceAtLeast(1)
            val mktPrefs = context.getSharedPreferences(PREFS_MARKET, Context.MODE_PRIVATE)
            val safePage = mktPrefs.getInt("${spec.group}_page_$appWidgetId", 0).coerceIn(0, totalPages - 1)

            if (totalPages > 1) {
                views.setViewVisibility(R.id.mkt_pager_group, View.VISIBLE)
                views.setTextViewText(R.id.mkt_page_label, "${safePage + 1}/$totalPages")
            } else {
                views.setViewVisibility(R.id.mkt_pager_group, View.GONE)
            }

            val startIndex = safePage * TILES_PER_PAGE
            for (slotIndex in 0 until TILES_PER_PAGE) {
                val slot = SLOTS[slotIndex]
                val itemIndex = startIndex + slotIndex
                if (itemIndex < totalItems) {
                    bindAlertTile(
                        views = views,
                        slot = slot,
                        item = marketItems[itemIndex],
                        isDark = isDark,
                        openAppPending = openAppPending
                    )
                } else {
                    bindEmptyTile(
                        views = views,
                        slot = slot,
                        isDark = isDark,
                        addPending = addPending
                    )
                }
            }

            appWidgetManager.updateAppWidget(appWidgetId, views)
        } catch (_: Exception) {}
    }

    private fun bindAlertTile(
        views: RemoteViews,
        slot: TileSlots,
        item: JSONObject,
        isDark: Boolean,
        openAppPending: PendingIntent
    ) {
        val symbol = item.optString("symbol", "—")
        val price = item.optString("price", "—")
        val targetText = item.optString("targetText", "").ifBlank {
            item.optString("subtitle", "آلارم فعال")
        }
        val badge = item.optString("badge", "• 0.00%")
        val isNeutral = item.optBoolean("isNeutral", false)
        val isNearTarget = item.optBoolean("isNearTarget", false)
        val isPositive = item.optBoolean("isPositive", false)
        val proximity = item.optInt("proximity", 0).coerceIn(0, 100)
        val isGoldState = isNearTarget || proximity >= 85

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

        val primaryColor = if (isDark) 0xFFF8FAFC.toInt() else 0xFF0F172A.toInt()
        val secondaryColor = if (isDark) 0xFF94A3B8.toInt() else 0xFF475569.toInt()

        val priceSp = when {
            price.length <= 8 -> 20f
            price.length <= 11 -> 17.5f
            price.length <= 14 -> 15.5f
            else -> 13.5f
        }

        views.setTextViewText(slot.symbolId, symbol)
        views.setTextColor(slot.symbolId, primaryColor)
        views.setTextViewText(slot.priceId, price)
        views.setTextColor(slot.priceId, primaryColor)
        views.setTextViewTextSize(slot.priceId, TypedValue.COMPLEX_UNIT_SP, priceSp)
        views.setTextViewText(slot.targetId, targetText)
        views.setTextColor(slot.targetId, secondaryColor)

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

        val allBars = intArrayOf(
            slot.barGreenDark,
            slot.barRedDark,
            slot.barGoldDark,
            slot.barGreenLight,
            slot.barRedLight,
            slot.barGoldLight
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
        addPending: PendingIntent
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

abstract class BaseMarketWidgetProvider : AppWidgetProvider() {

    protected abstract val marketSpec: MarketWidgetSupport.MarketSpec

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            marketSpec.actionRefresh -> {
                if (AlarmerAppWidgetProvider.isWidgetLocked(context)) {
                    AlarmerAppWidgetProvider.updateAllWidgets(context)
                    return
                }
                val cooldownSec = AlarmerAppWidgetProvider.remainingManualCooldownSec(context)
                if (cooldownSec > 0) {
                    MarketWidgetSupport.showCooldownHint(context, this::class.java)
                    return
                }
                MarketWidgetSupport.setRefreshingState(context, this::class.java, true)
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
            marketSpec.actionNext, marketSpec.actionPrev -> {
                MarketWidgetSupport.handleReceive(context, intent, this::class.java, marketSpec)
            }
            AlarmerAppWidgetProvider.ACTION_WIDGET_DATA_UPDATED -> {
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
            MarketWidgetSupport.updateAppWidget(
                context,
                appWidgetManager,
                appWidgetId,
                this::class.java,
                marketSpec
            )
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
        MarketWidgetSupport.onDeleted(context, appWidgetIds, marketSpec.group)
    }
}
