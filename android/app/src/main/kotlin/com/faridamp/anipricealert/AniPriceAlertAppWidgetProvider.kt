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
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.text.DecimalFormat
import java.text.DecimalFormatSymbols
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Callable
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlin.math.roundToLong

/**
 * Native Android Home Screen AppWidget Provider for ANI PriceAlert.
 * - 1:1 semantic parity with WatchlistPage (true baseline % change, directional/both-way/volume progress bar)
 * - Full Iran Bourse (`tsetmc` Rial / ریال, volume, market open/closed) + Iran Domestic (Toman) + Global support
 * - Fast Parallel Silent Background Refresh ('⟳') AND automatic periodic refresh in `onUpdate`
 * - Direct Deep-Link Quick Add ('＋') that opens CreateAlertFlow immediately
 */
class AniPriceAlertAppWidgetProvider : AppWidgetProvider() {

    private data class LiveQuote(
        val price: Double,
        val currency: String?,
        val volume: Double?,
        val changePct: Double?,
        val marketOpen: Boolean?,
        val state: String?
    )

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            ACTION_REFRESH_WIDGET -> {
                if (isWidgetLocked(context)) {
                    updateAllWidgets(context)
                    return
                }
                val cooldownSec = remainingManualCooldownSec(context)
                if (cooldownSec > 0) {
                    showCooldownHint(context, cooldownSec)
                    return
                }
                setRefreshingState(context, true)
                val pendingResult = goAsync()
                Thread {
                    try {
                        refreshPricesInBackground(context, isManual = true)
                    } catch (_: Exception) {
                    } finally {
                        updateAllWidgets(context)
                        try {
                            pendingResult.finish()
                        } catch (_: Exception) {}
                    }
                }.start()
            }
            ACTION_WIDGET_DATA_UPDATED -> {
                updateAllWidgets(context)
            }
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        // 1. Paint cached state immediately so the widget is never blank
        for (appWidgetId in appWidgetIds) {
            lastBoundStructuralState.remove(appWidgetId)
            updateAppWidget(context, appWidgetManager, appWidgetId, forceFullRebind = true)
        }

        // 2. Periodically fetch fresh live prices from server when unlocked & due
        if (shouldAutoRefresh(context)) {
            val pendingResult = try {
                goAsync()
            } catch (_: Exception) {
                null
            }
            if (pendingResult != null) {
                Thread {
                    var changed = false
                    try {
                        changed = refreshPricesInBackground(context, isManual = false)
                    } catch (_: Exception) {
                    } finally {
                        if (changed) {
                            updateAllWidgets(context)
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
        const val ACTION_REFRESH_WIDGET = "com.faridamp.anipricealert.ACTION_REFRESH_WIDGET"
        const val ACTION_WIDGET_DATA_UPDATED = "com.faridamp.anipricealert.ACTION_WIDGET_DATA_UPDATED"
        const val ACTION_OPEN_CREATE_ALERT = "com.faridamp.anipricealert.ACTION_OPEN_CREATE_ALERT"
        const val EXTRA_OPEN_CREATE_ALERT = "open_create_alert"
        const val ACTION_OPEN_SUBSCRIPTION_PLANS = "com.faridamp.anipricealert.ACTION_OPEN_SUBSCRIPTION_PLANS"
        const val EXTRA_OPEN_SUBSCRIPTION_PLANS = "open_subscription_plans"

        private const val AUTO_REFRESH_MIN_INTERVAL_MS = 60_000L
        internal const val MANUAL_REFRESH_COOLDOWN_MS = 60_000L
        private const val KEY_LAST_NETWORK_REFRESH_MS = "flutter.widget_last_network_refresh_ms"
        private const val MAX_REFRESH_SYMBOLS = 25
        private val refreshLock = Any()

        private val NON_CRYPTO_EXCHANGES = setOf(
            "tsetmc",
            "iran_bourse",
            "iran_domestic",
            "iran_market",
            "tse",
            "global_stocks",
            "stocks",
            "forex",
            "bonds",
            "wallstreet",
            "macro",
            "yahoo",
            "metals",
            "commodities"
        )

        internal fun isNonCryptoMarket(rawExchange: String, apiExchange: String): Boolean {
            return rawExchange in NON_CRYPTO_EXCHANGES || apiExchange in NON_CRYPTO_EXCHANGES
        }

        internal fun isWidgetLocked(context: Context): Boolean {
            return try {
                val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                if (prefs.contains("flutter.widget_plan_locked")) {
                    return prefs.getBoolean("flutter.widget_plan_locked", false)
                }
                val jsonStr = prefs.getString("flutter.widget_alerts_json", null) ?: return false
                if (jsonStr.isEmpty()) return false
                JSONObject(jsonStr).optBoolean("widgetLocked", false)
            } catch (_: Exception) {
                false
            }
        }

        internal fun remainingManualCooldownSec(context: Context): Int {
            return try {
                val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                val lastNetMs = prefs.getLong(KEY_LAST_NETWORK_REFRESH_MS, 0L)
                if (lastNetMs <= 0L) return 0
                val elapsed = System.currentTimeMillis() - lastNetMs
                if (elapsed >= MANUAL_REFRESH_COOLDOWN_MS || elapsed < 0L) {
                    0
                } else {
                    (((MANUAL_REFRESH_COOLDOWN_MS - elapsed) + 999L) / 1000L).toInt().coerceAtLeast(1)
                }
            } catch (_: Exception) {
                0
            }
        }

        internal fun shouldAutoRefresh(context: Context): Boolean {
            return try {
                if (isWidgetLocked(context)) return false
                val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                val jsonStr = prefs.getString("flutter.widget_alerts_json", null) ?: return false
                if (jsonStr.isEmpty()) return false
                val root = JSONObject(jsonStr)
                val items = root.optJSONArray("items") ?: return false
                if (items.length() == 0) return false
                val lastNetMs = prefs.getLong(KEY_LAST_NETWORK_REFRESH_MS, 0L)
                val lastRefreshMs = maxOf(root.optLong("lastRefreshEpochMs", 0L), lastNetMs)
                (System.currentTimeMillis() - lastRefreshMs) >= AUTO_REFRESH_MIN_INTERVAL_MS
            } catch (_: Exception) {
                false
            }
        }

        private fun setRefreshingState(context: Context, refreshing: Boolean) {
            try {
                val appWidgetManager = AppWidgetManager.getInstance(context)
                val componentName = ComponentName(context, AniPriceAlertAppWidgetProvider::class.java)
                val appWidgetIds = appWidgetManager.getAppWidgetIds(componentName)
                if (appWidgetIds != null && appWidgetIds.isNotEmpty()) {
                    for (appWidgetId in appWidgetIds) {
                        val views = RemoteViews(context.packageName, R.layout.anipricealert_appwidget_layout)
                        views.setTextViewText(
                            R.id.widget_refresh_btn,
                            if (refreshing) "⟳ ..." else "⟳ بروزرسانی"
                        )
                        appWidgetManager.partiallyUpdateAppWidget(appWidgetId, views)
                    }
                }
            } catch (_: Exception) {}
        }

        private fun showCooldownHint(context: Context, remainingSec: Int) {
            try {
                val appWidgetManager = AppWidgetManager.getInstance(context)
                val componentName = ComponentName(context, AniPriceAlertAppWidgetProvider::class.java)
                val appWidgetIds = appWidgetManager.getAppWidgetIds(componentName)
                if (appWidgetIds != null && appWidgetIds.isNotEmpty()) {
                    for (appWidgetId in appWidgetIds) {
                        val views = RemoteViews(context.packageName, R.layout.anipricealert_appwidget_layout)
                        views.setTextViewText(R.id.widget_refresh_btn, "⏳ ${remainingSec}s")
                        appWidgetManager.partiallyUpdateAppWidget(appWidgetId, views)
                    }
                    Handler(Looper.getMainLooper()).postDelayed({
                        setRefreshingState(context, false)
                    }, 1500L)
                }
            } catch (_: Exception) {}
        }

        private fun mapApiExchange(rawExchange: String): String {
            return when (rawExchange.lowercase(Locale.ROOT).trim()) {
                "iran_domestic" -> "iran_market"
                "iran_bourse" -> "tsetmc"
                "tsetmc" -> "tsetmc"
                else -> rawExchange.lowercase(Locale.ROOT).trim()
            }
        }

        /**
         * Silently fetches latest quotes from server API in PARALLEL with:
         * - Free-plan lock guard (0 requests when locked)
         * - Shared 1-minute cooldown on manual refresh across both widgets
         * - Closed non-crypto market skip (0 wasted requests when markets are closed)
         * - Active + due checkIntervalSeconds filtering on automatic periodic updates
         * - Symbol deduplication & per-refresh cap
         */
        internal fun refreshPricesInBackground(context: Context, isManual: Boolean = false): Boolean {
            if (isWidgetLocked(context)) return false

            val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val jsonStr: String
            val root: JSONObject
            val serverUrl: String
            val items: org.json.JSONArray
            val now: Long
            val uniquePairs = LinkedHashSet<Pair<String, String>>()

            synchronized(refreshLock) {
                if (isWidgetLocked(context)) return false
                val lastNetMs = prefs.getLong(KEY_LAST_NETWORK_REFRESH_MS, 0L)
                now = System.currentTimeMillis()
                val minInterval = if (isManual) MANUAL_REFRESH_COOLDOWN_MS else AUTO_REFRESH_MIN_INTERVAL_MS
                if (lastNetMs > 0L && (now - lastNetMs) in 0 until minInterval) {
                    return false
                }

                jsonStr = prefs.getString("flutter.widget_alerts_json", null) ?: return false
                if (jsonStr.isEmpty()) return false

                root = JSONObject(jsonStr)
                if (!isManual) {
                    val lastRefreshMs = maxOf(root.optLong("lastRefreshEpochMs", 0L), lastNetMs)
                    if (lastRefreshMs > 0L && (now - lastRefreshMs) in 0 until AUTO_REFRESH_MIN_INTERVAL_MS) {
                        return false
                    }
                }

                serverUrl = root.optString("serverUrl", "https://aisocialfeed.com").trimEnd('/')
                items = root.optJSONArray("items") ?: return false
                if (items.length() == 0) return false

                // Collect eligible unique (apiExchange, rawSymbol) pairs for deduplicated parallel fetching
                for (i in 0 until items.length()) {
                    if (uniquePairs.size >= MAX_REFRESH_SYMBOLS) break
                    val item = items.optJSONObject(i) ?: continue
                    val rawExchange = item.optString("exchangeId", "").lowercase(Locale.ROOT).trim()
                    val rawSymbol = item.optString("rawSymbol", "").trim()
                    if (rawExchange.isEmpty() || rawSymbol.isEmpty()) continue
                    val apiExchange = mapApiExchange(rawExchange)

                    // Rule 4: Never hit server for closed non-crypto markets
                    if (isNonCryptoMarket(rawExchange, apiExchange) && !item.optBoolean("marketOpen", true)) {
                        continue
                    }

                    // Rule 2: Manual refresh allowed on demand; automatic refresh respects active state & checkIntervalSeconds
                    if (!isManual) {
                        val isDone = item.optBoolean("isDone", false)
                        val isTriggered = item.optBoolean("isTriggered", false)
                        val isPaused = item.optBoolean("isPaused", false)
                        if (isDone || isTriggered || isPaused) continue

                        val intervalSec = item.optInt("checkIntervalSeconds", 60).coerceAtLeast(60)
                        val lastCheckedMs = item.optLong("lastCheckedEpochMs", 0L)
                        if (lastCheckedMs > 0L && (now - lastCheckedMs) < intervalSec * 1000L) {
                            continue
                        }
                    }

                    uniquePairs.add(Pair(apiExchange, rawSymbol))
                }

                if (uniquePairs.isEmpty()) return false

                // Claim the shared 1-minute cooldown atomically BEFORE spawning HTTP requests
                // so concurrent widget onUpdate/refresh calls never hit the server in parallel.
                prefs.edit().putLong(KEY_LAST_NETWORK_REFRESH_MS, now).apply()
            }

            val fetchedQuotes = ConcurrentHashMap<String, LiveQuote>()
            val poolSize = uniquePairs.size.coerceIn(1, 6)
            val executor = Executors.newFixedThreadPool(poolSize)
            try {
                val tasks = uniquePairs.map { (apiExchange, rawSymbol) ->
                    Callable {
                        val quote = fetchLiveQuoteFromServer(serverUrl, apiExchange, rawSymbol)
                        if (quote != null && quote.price > 0.0) {
                            fetchedQuotes["$apiExchange|$rawSymbol"] = quote
                        }
                        quote
                    }
                }
                executor.invokeAll(tasks, 6, TimeUnit.SECONDS)
            } catch (_: Exception) {
            } finally {
                executor.shutdownNow()
            }

            if (fetchedQuotes.isEmpty()) return false

            for (i in 0 until items.length()) {
                val item = items.optJSONObject(i) ?: continue
                val rawExchange = item.optString("exchangeId", "").lowercase(Locale.ROOT).trim()
                val rawSymbol = item.optString("rawSymbol", "").trim()
                if (rawExchange.isEmpty() || rawSymbol.isEmpty()) continue

                val apiExchange = mapApiExchange(rawExchange)
                val quote = fetchedQuotes["$apiExchange|$rawSymbol"] ?: continue
                val livePrice = quote.price

                val storedCurrency = item.optString("counterCurrency", "")
                val serverCurrency = quote.currency?.trim().orEmpty()
                val isBourseAsset = item.optBoolean(
                    "isBourseAsset",
                    rawExchange == "tsetmc" ||
                        rawExchange == "iran_bourse" ||
                        serverCurrency.equals("IRR", ignoreCase = true) ||
                        storedCurrency.equals("IRR", ignoreCase = true)
                )
                val isIranAsset = item.optBoolean(
                    "isIranAsset",
                    isBourseAsset || apiExchange in listOf("iran_market", "tse", "tsetmc", "tabdeal", "kifpool")
                )

                val effectiveCurrency = when {
                    serverCurrency.isNotEmpty() -> serverCurrency
                    storedCurrency.isNotEmpty() -> storedCurrency
                    isBourseAsset -> "IRR"
                    isIranAsset -> "TMN"
                    else -> "USDT"
                }

                val usePersianDigits = if (prefs.contains("flutter.widget_persian_digits")) {
                    prefs.getBoolean("flutter.widget_persian_digits", false)
                } else {
                    root.optBoolean("persianDigits", false)
                }
                item.put("counterCurrency", effectiveCurrency)
                item.put("isBourseAsset", isBourseAsset)
                item.put("isIranAsset", isIranAsset)
                item.put(
                    "price",
                    formatPriceForWidget(
                        livePrice,
                        effectiveCurrency,
                        isIranAsset,
                        isBourseAsset,
                        usePersianDigits
                    )
                )
                item.put("lastCheckedEpochMs", now)

                if (quote.marketOpen != null) {
                    item.put("marketOpen", quote.marketOpen)
                } else if (quote.state.equals("closed", ignoreCase = true)) {
                    item.put("marketOpen", false)
                }

                if (quote.volume != null && quote.volume > 0.0) {
                    item.put("currentVolume", quote.volume)
                }

                // Reflect market closed status cleanly on source label for Iranian markets
                val baseSource = item.optString("baseSourceLabel", item.optString("sourceLabel", ""))
                    .replace(" (بسته)", "")
                    .trim()
                if (baseSource.isNotEmpty()) {
                    item.put("baseSourceLabel", baseSource)
                    if (isIranAsset && quote.marketOpen == false) {
                        item.put("sourceLabel", "$baseSource (بسته)")
                    } else if (isIranAsset && quote.marketOpen == true) {
                        item.put("sourceLabel", baseSource)
                    }
                }

                val isDone = item.optBoolean("isDone", false)
                val isTriggered = item.optBoolean("isTriggered", false)
                val isPaused = item.optBoolean("isPaused", false)
                if (!isDone && !isTriggered && !isPaused) {
                    val basePrice = item.optDouble("basePrice", 0.0)
                    val targetPrice = item.optDouble("targetPrice", 0.0)
                    val upperTarget = item.optDouble("upperTargetPrice", 0.0)
                    val lowerTarget = item.optDouble("lowerTargetPrice", 0.0)
                    val deltaAbsolute = item.optDouble("deltaAbsolute", 0.0)
                    val percentRule = item.optDouble("percent", 0.0)
                    val currentVolume = item.optDouble("currentVolume", 0.0)
                    val conditionType = item.optString("conditionType", "priceThreshold")
                    val direction = item.optString("direction", "above")

                    val proximity = computeTargetProximity(
                        conditionType = conditionType,
                        direction = direction,
                        displayPrice = livePrice,
                        basePrice = basePrice,
                        targetPrice = targetPrice,
                        upperTarget = upperTarget,
                        lowerTarget = lowerTarget,
                        percentRule = percentRule,
                        deltaAbsolute = deltaAbsolute,
                        currentVolume = currentVolume
                    )
                    val isNearTarget = proximity >= 85

                    var isPositive = false
                    var isNegative = false
                    var isNeutral = false
                    val badge: String

                    if (conditionType == "volumeAbove" && currentVolume > 0.0) {
                        val volText = formatCompactVolume(currentVolume, isIranAsset)
                        badge = if (isNearTarget) "🔥 $volText" else volText
                        isPositive = true
                    } else {
                        // Exact same baseline % change as WatchlistPage:
                        // ((livePrice - basePrice) / basePrice) * 100, falling back to server change_pct only if basePrice <= 0
                        val changePct: Double? = when {
                            basePrice > 0.0 && livePrice > 0.0 -> ((livePrice - basePrice) / basePrice) * 100.0
                            quote.changePct != null -> quote.changePct
                            else -> null
                        }

                        if (changePct == null || abs(changePct) < 0.005) {
                            isNeutral = true
                            val zeroPct = if (usePersianDigits) toPersianDigits("• 0.00%") else "• 0.00%"
                            badge = if (isNearTarget) "🔥 $zeroPct" else zeroPct
                        } else if (changePct > 0.0) {
                            isPositive = true
                            val rawCore = String.format(Locale.US, "+%.2f%% ▲", changePct)
                            val core = if (usePersianDigits) toPersianDigits(rawCore) else rawCore
                            badge = if (isNearTarget) "🔥 $core" else core
                        } else {
                            isNegative = true
                            val rawCore = String.format(Locale.US, "%.2f%% ▼", changePct)
                            val core = if (usePersianDigits) toPersianDigits(rawCore) else rawCore
                            badge = if (isNearTarget) "🔥 $core" else core
                        }
                    }

                    item.put("isPositive", isPositive)
                    item.put("isNegative", isNegative)
                    item.put("isNeutral", isNeutral)
                    item.put("proximity", proximity)
                    item.put("isNearTarget", isNearTarget)
                    item.put("badge", badge)
                }
            }

            val timeNow = SimpleDateFormat("HH:mm", Locale.US).format(Date())
            val activeCount = root.optInt("activeCount", items.length())
            val hitCount = root.optInt("hitCount", 0)
            val subtitle = if (hitCount > 0) {
                "$activeCount فعال • $hitCount زده‌شده • $timeNow"
            } else {
                "$activeCount آلارم فعال • بروزرسانی $timeNow"
            }
            root.put("subtitle", subtitle)
            root.put("lastUpdated", timeNow)
            root.put("lastRefreshEpochMs", System.currentTimeMillis())

            val newJsonStr = root.toString()
            val visualChanged = computeVisualSignature(jsonStr) != computeVisualSignature(newJsonStr)
            prefs.edit().putString("flutter.widget_alerts_json", newJsonStr).apply()
            return isManual || visualChanged
        }

        private fun computeTargetProximity(
            conditionType: String,
            direction: String,
            displayPrice: Double,
            basePrice: Double,
            targetPrice: Double,
            upperTarget: Double,
            lowerTarget: Double,
            percentRule: Double,
            deltaAbsolute: Double,
            currentVolume: Double
        ): Int {
            if (conditionType == "volumeAbove") {
                if (targetPrice <= 0.0 || currentVolume <= 0.0) return 0
                return ((currentVolume / targetPrice).coerceIn(0.0, 1.0) * 100.0).roundToInt()
            }
            if (conditionType == "queueBuy" || conditionType == "queueSell") {
                return 0
            }
            if (conditionType == "volumeChange") {
                return 50
            }
            if (displayPrice <= 0.0 || basePrice <= 0.0) {
                return 0
            }

            var progress = 0.0
            when (conditionType) {
                "priceThreshold" -> {
                    when (direction) {
                        "bothSides" -> {
                            if (displayPrice > basePrice) {
                                if (upperTarget > basePrice) {
                                    progress = (displayPrice - basePrice) / (upperTarget - basePrice)
                                } else if (upperTarget > 0.0) {
                                    progress = (displayPrice - basePrice) / upperTarget
                                }
                            } else if (displayPrice < basePrice) {
                                if (lowerTarget > 0.0 && basePrice > lowerTarget) {
                                    progress = (basePrice - displayPrice) / (basePrice - lowerTarget)
                                } else if (lowerTarget > 0.0) {
                                    progress = (basePrice - displayPrice) / basePrice
                                }
                            }
                        }
                        "above" -> {
                            val target = if (targetPrice > 0.0) targetPrice else upperTarget
                            if (displayPrice > basePrice) {
                                if (target > basePrice) {
                                    progress = (displayPrice - basePrice) / (target - basePrice)
                                } else if (target > 0.0) {
                                    progress = displayPrice / target
                                }
                            }
                        }
                        "below" -> {
                            val target = if (targetPrice > 0.0) targetPrice else lowerTarget
                            if (displayPrice < basePrice) {
                                if (basePrice > target && target > 0.0) {
                                    progress = (basePrice - displayPrice) / (basePrice - target)
                                } else if (basePrice > 0.0) {
                                    progress = (basePrice - displayPrice) / basePrice
                                }
                            }
                        }
                    }
                }
                "percentChange" -> {
                    if (percentRule > 0.0) {
                        val actualPct = ((displayPrice - basePrice) / basePrice) * 100.0
                        progress = when (direction) {
                            "above" -> if (actualPct > 0.0) actualPct / percentRule else 0.0
                            "below" -> if (actualPct < 0.0) abs(actualPct) / percentRule else 0.0
                            else -> if (actualPct != 0.0) abs(actualPct) / percentRule else 0.0
                        }
                    }
                }
                "absolutePriceChange" -> {
                    if (deltaAbsolute > 0.0) {
                        val diff = displayPrice - basePrice
                        progress = when (direction) {
                            "above" -> if (diff > 0.0) diff / deltaAbsolute else 0.0
                            "below" -> if (diff < 0.0) abs(diff) / deltaAbsolute else 0.0
                            else -> if (diff != 0.0) abs(diff) / deltaAbsolute else 0.0
                        }
                    }
                }
            }
            return (progress.coerceIn(0.0, 1.0) * 100.0).roundToInt()
        }

        private fun fetchLiveQuoteFromServer(serverUrl: String, exchange: String, symbol: String): LiveQuote? {
            var conn: HttpURLConnection? = null
            return try {
                val encodedSym = Uri.encode(symbol)
                val url = URL("$serverUrl/api/price/$exchange/$encodedSym")
                conn = (url.openConnection() as HttpURLConnection).apply {
                    requestMethod = "GET"
                    connectTimeout = 3500
                    readTimeout = 3500
                    setRequestProperty("Accept", "application/json")
                }
                if (conn.responseCode == 200) {
                    val reader = BufferedReader(InputStreamReader(conn.inputStream))
                    val response = reader.use { it.readText() }
                    val json = JSONObject(response)
                    val price = json.optDouble("price", -1.0)
                    if (price.isNaN() || price <= 0.0) return null

                    val currency = json.optString("currency", "").takeIf { it.isNotEmpty() }
                    val volume = if (json.has("volume") && !json.isNull("volume")) {
                        json.optDouble("volume", -1.0).takeIf { !it.isNaN() && it > 0.0 }
                    } else null
                    val changePct = if (json.has("change_pct") && !json.isNull("change_pct")) {
                        json.optDouble("change_pct", Double.NaN).takeIf { !it.isNaN() }
                    } else null
                    val marketOpen = if (json.has("market_open") && !json.isNull("market_open")) {
                        json.optBoolean("market_open", true)
                    } else null
                    val state = json.optString("state", "").takeIf { it.isNotEmpty() }

                    LiveQuote(
                        price = price,
                        currency = currency,
                        volume = volume,
                        changePct = changePct,
                        marketOpen = marketOpen,
                        state = state
                    )
                } else {
                    null
                }
            } catch (_: Exception) {
                null
            } finally {
                try {
                    conn?.disconnect()
                } catch (_: Exception) {}
            }
        }

        private fun formatCompactVolume(volume: Double, isIran: Boolean): String {
            val unit = if (isIran) "سهم" else "sh"
            val absVal = abs(volume)
            return when {
                absVal >= 1e9 -> String.format(Locale.US, "%.1fB %s", volume / 1e9, unit)
                absVal >= 1e6 -> String.format(Locale.US, "%.1fM %s", volume / 1e6, unit)
                absVal >= 1e3 -> String.format(Locale.US, "%.1fK %s", volume / 1e3, unit)
                else -> {
                    val df = DecimalFormat("#,###", DecimalFormatSymbols(Locale.US))
                    "${df.format(volume.roundToLong())} $unit"
                }
            }
        }

        private fun toPersianDigits(input: String): String {
            if (input.isEmpty()) return input
            val sb = StringBuilder(input.length)
            for (ch in input) {
                if (ch in '0'..'9') {
                    sb.append(('۰'.code + (ch - '0')).toChar())
                } else {
                    sb.append(ch)
                }
            }
            return sb.toString()
        }

        private fun formatPriceForWidget(
            price: Double,
            counterCurrency: String,
            isIranAsset: Boolean,
            isBourseAsset: Boolean,
            persianDigits: Boolean = false
        ): String {
            fun finish(raw: String): String = if (persianDigits) toPersianDigits(raw) else raw
            val usSymbols = DecimalFormatSymbols(Locale.US)
            val upperCurr = counterCurrency.uppercase(Locale.ROOT).trim()
            val explicitToman = upperCurr == "TMN" || upperCurr == "IRT" || counterCurrency.contains("تومان")
            val isRial = !explicitToman && (isBourseAsset || upperCurr == "IRR" || counterCurrency.contains("ریال"))

            if (isRial) {
                val df = DecimalFormat("#,###", usSymbols)
                return finish("${df.format(price.roundToLong())} ریال")
            }

            val isToman = isIranAsset || explicitToman
            if (isToman) {
                val df = DecimalFormat("#,###", usSymbols)
                return finish("${df.format(price.roundToLong())} ت")
            }

            if (upperCurr == "%") {
                return finish("${DecimalFormat("#,##0.00", usSymbols).format(price)}%")
            }
            if (upperCurr == "B USD" || upperCurr == "M USD") {
                return finish("${DecimalFormat("#,##0.###", usSymbols).format(price)} $upperCurr")
            }

            val prefix = if (upperCurr == "USD" || upperCurr == "USDT" || upperCurr == "USDC") "$" else ""
            val formatted = when {
                price >= 1000.0 -> DecimalFormat("#,##0.00", usSymbols).format(price)
                price >= 1.0 -> DecimalFormat("#,##0.00##", usSymbols).format(price)
                price >= 0.01 -> DecimalFormat("0.0000", usSymbols).format(price)
                else -> DecimalFormat("0.000000", usSymbols).format(price)
            }
            val raw = if (prefix.isNotEmpty()) "$prefix$formatted" else "$formatted $upperCurr".trim()
            return finish(raw)
        }

        private val lastBoundStructuralState = ConcurrentHashMap<Int, String>()
        private val lastNotifiedListSignature = ConcurrentHashMap<Int, String>()

        fun invalidateBoundState() {
            lastBoundStructuralState.clear()
            lastNotifiedListSignature.clear()
            AniPriceAlertBentoWidgetProvider.invalidateBoundState()
            MarketWidgetSupport.invalidateBoundState()
            AniPriceAlertDateTickerWidgetProvider.invalidateBoundState()
        }

        internal fun computeListItemsVisualSignature(root: JSONObject?): String {
            if (root == null) return ""
            val items = root.optJSONArray("items") ?: return ""
            val sb = StringBuilder(items.length() * 64)
            for (i in 0 until items.length()) {
                val item = items.optJSONObject(i) ?: continue
                sb.append(item.optString("symbol", ""))
                    .append('|').append(item.optString("rawSymbol", ""))
                    .append('|').append(item.optString("exchangeId", ""))
                    .append('|').append(item.optString("marketGroup", ""))
                    .append('|').append(item.optString("sourceLabel", ""))
                    .append('|').append(item.optString("targetText", ""))
                    .append('|').append(item.optString("subtitle", ""))
                    .append('|').append(item.optString("price", ""))
                    .append('|').append(item.optString("badge", ""))
                    .append('|').append(item.optBoolean("isDone", false))
                    .append('|').append(item.optBoolean("isActive", true))
                    .append('|').append(item.optBoolean("isTriggered", false))
                    .append('|').append(item.optBoolean("isPaused", false))
                    .append('|').append(item.optBoolean("isTrulyActive", true))
                    .append('|').append(item.optBoolean("isNeutral", false))
                    .append('|').append(item.optBoolean("isNearTarget", false))
                    .append('|').append(item.optBoolean("isPositive", false))
                    .append('|').append(item.optBoolean("isNegative", false))
                    .append('|').append(item.optInt("proximity", 0))
                    .append(';')
            }
            return sb.toString()
        }

        internal fun computeVisualSignature(jsonStr: String?): String {
            if (jsonStr.isNullOrEmpty()) return ""
            return try {
                val root = JSONObject(jsonStr)
                val themeObj = root.optJSONObject("theme")
                val isDark = when {
                    themeObj != null && themeObj.has("isDark") -> themeObj.optInt("isDark", 1) != 0
                    root.has("isDark") -> root.optBoolean("isDark", true)
                    else -> true
                }
                val sb = StringBuilder(256)
                sb.append(isDark)
                    .append('|').append(root.optBoolean("widgetLocked", false))
                    .append('|').append(root.optBoolean("persianDigits", false))
                    .append('|').append(root.optString("calendarPref", "auto"))
                    .append('|').append(root.optInt("hijriOffsetDays", 0))
                    .append('|').append(root.optBoolean("showSecondaryCalendars", true))
                    .append('|').append(root.optBoolean("showDateTime", true))
                    .append('|').append(root.optString("lang", "fa"))
                    .append('|').append(root.optInt("activeCount", 0))
                    .append('|').append(root.optInt("hitCount", 0))
                    .append('|').append(root.optString("title", ""))
                    .append('|')

                val events = root.optJSONArray("upcomingEvents")
                if (events != null) {
                    for (i in 0 until events.length()) {
                        val ev = events.optJSONObject(i) ?: continue
                        sb.append(ev.optString("id", ""))
                            .append(':').append(ev.optString("title", ""))
                            .append(':').append(ev.optLong("startUtc", 0L))
                            .append(':').append(ev.optString("category", ""))
                            .append(':').append(ev.optString("impact", ""))
                            .append(',')
                    }
                }
                sb.append('|').append(computeListItemsVisualSignature(root))
                sb.toString()
            } catch (_: Exception) {
                jsonStr
            }
        }

        fun updateAppWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
            forceFullRebind: Boolean = false
        ) {
            try {
                // Read SharedPreferences state
                val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                val jsonStr = prefs.getString("flutter.widget_alerts_json", null)

                val hasAuthoritativeTheme = prefs.contains("flutter.widget_is_dark")
                var isDark = if (hasAuthoritativeTheme) {
                    prefs.getBoolean("flutter.widget_is_dark", true)
                } else {
                    true
                }
                var root: JSONObject? = null
                if (jsonStr != null && jsonStr.isNotEmpty()) {
                    try {
                        val parsed = JSONObject(jsonStr)
                        root = parsed
                        if (!hasAuthoritativeTheme) {
                            val themeObj = parsed.optJSONObject("theme")
                            isDark = when {
                                themeObj != null && themeObj.has("isDark") -> themeObj.optInt("isDark", 1) != 0
                                parsed.has("isDark") -> parsed.optBoolean("isDark", true)
                                else -> true
                            }
                        }
                    } catch (_: Exception) {}
                }

                val isLocked = isWidgetLocked(context)
                val itemsCount = root?.optJSONArray("items")?.length() ?: 0
                val isEmpty = itemsCount == 0
                val structuralState = "$isDark|$isLocked|$isEmpty"
                val listSig = "$isDark|${computeListItemsVisualSignature(root)}"

                if (!forceFullRebind && !isLocked && lastBoundStructuralState[appWidgetId] == structuralState) {
                    val partialViews = RemoteViews(context.packageName, R.layout.anipricealert_appwidget_layout)
                    if (root != null) {
                        try {
                            val activeCount = root.optInt("activeCount", 0)
                            val headerTitle = root.optString("title", "ANI PriceAlert")
                            val subtitle = root.optString("subtitle", "$activeCount آلارم فعال")
                            val refreshText = root.optString("refreshText", "⟳ بروزرسانی")

                            partialViews.setTextViewText(R.id.widget_header_title, headerTitle)
                            partialViews.setTextViewText(R.id.widget_subtitle, subtitle)
                            partialViews.setTextViewText(R.id.widget_refresh_btn, refreshText)
                        } catch (_: Exception) {}
                    }
                    partialViews.setTextViewText(R.id.widget_live_dot, "● LIVE")
                    appWidgetManager.partiallyUpdateAppWidget(appWidgetId, partialViews)
                    if (lastNotifiedListSignature[appWidgetId] != listSig) {
                        lastNotifiedListSignature[appWidgetId] = listSig
                        appWidgetManager.notifyAppWidgetViewDataChanged(appWidgetId, R.id.widget_listview)
                    }
                    return
                }

                val views = RemoteViews(context.packageName, R.layout.anipricealert_appwidget_layout)

                // 1. Silent Background Refresh Button ('⟳ بروزرسانی') -> Broadcast only, does NOT open app!
                val refreshIntent = Intent(context, AniPriceAlertAppWidgetProvider::class.java).apply {
                    action = ACTION_REFRESH_WIDGET
                }
                val refreshPendingIntent = PendingIntent.getBroadcast(
                    context,
                    1,
                    refreshIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setOnClickPendingIntent(R.id.widget_refresh_btn, refreshPendingIntent)

                // 2. Quick Add Button ('＋') -> Deep-links directly to Create Alert screen
                val addAlertIntent = Intent(context, MainActivity::class.java).apply {
                    action = ACTION_OPEN_CREATE_ALERT
                    putExtra(EXTRA_OPEN_CREATE_ALERT, true)
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
                }
                val addAlertPendingIntent = PendingIntent.getActivity(
                    context,
                    4,
                    addAlertIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setOnClickPendingIntent(R.id.widget_add_btn, addAlertPendingIntent)
                views.setOnClickPendingIntent(R.id.widget_empty_text, addAlertPendingIntent)

                // 3. Open App Intent on Header Brand
                val openAppIntent = Intent(context, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
                }
                val openAppPendingIntent = PendingIntent.getActivity(
                    context,
                    3,
                    openAppIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setOnClickPendingIntent(R.id.widget_header_brand, openAppPendingIntent)

                // Apply 2-theme styling (Dark vs Light) to container, header, actions, divider, and empty state
                views.setInt(
                    R.id.widget_root,
                    "setBackgroundResource",
                    if (isDark) R.drawable.widget_background_dark else R.drawable.widget_background_light
                )
                views.setInt(
                    R.id.widget_refresh_btn,
                    "setBackgroundResource",
                    if (isDark) R.drawable.widget_live_pill_dark else R.drawable.widget_live_pill_light
                )
                views.setInt(
                    R.id.widget_add_btn,
                    "setBackgroundResource",
                    if (isDark) R.drawable.widget_add_pill_dark else R.drawable.widget_add_pill_light
                )
                views.setInt(
                    R.id.widget_divider_1,
                    "setBackgroundColor",
                    if (isDark) 0xFF1E293B.toInt() else 0xFFE2E8F0.toInt()
                )
                views.setTextColor(
                    R.id.widget_header_title,
                    if (isDark) 0xFFF8FAFC.toInt() else 0xFF0F172A.toInt()
                )
                views.setTextColor(
                    R.id.widget_live_dot,
                    if (isDark) 0xFF10B981.toInt() else 0xFF059669.toInt()
                )
                views.setTextColor(
                    R.id.widget_subtitle,
                    if (isDark) 0xFF94A3B8.toInt() else 0xFF64748B.toInt()
                )
                views.setTextColor(
                    R.id.widget_add_btn,
                    if (isDark) 0xFF38BDF8.toInt() else 0xFF0284C7.toInt()
                )
                views.setTextColor(
                    R.id.widget_refresh_btn,
                    if (isDark) 0xFF10B981.toInt() else 0xFF059669.toInt()
                )
                views.setTextColor(
                    R.id.widget_empty_text,
                    if (isDark) 0xFF94A3B8.toInt() else 0xFF64748B.toInt()
                )

                if (root != null) {
                    try {
                        val activeCount = root.optInt("activeCount", 0)
                        val headerTitle = root.optString("title", "ANI PriceAlert")
                        val subtitle = root.optString("subtitle", "$activeCount آلارم فعال")
                        val refreshText = root.optString("refreshText", "⟳ بروزرسانی")

                        views.setTextViewText(R.id.widget_header_title, headerTitle)
                        views.setTextViewText(R.id.widget_subtitle, subtitle)
                        views.setTextViewText(R.id.widget_refresh_btn, refreshText)
                    } catch (_: Exception) {}
                }

                if (isLocked) {
                    val openPlansIntent = Intent(context, MainActivity::class.java).apply {
                        action = ACTION_OPEN_SUBSCRIPTION_PLANS
                        putExtra(EXTRA_OPEN_SUBSCRIPTION_PLANS, true)
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
                    }
                    val openPlansPendingIntent = PendingIntent.getActivity(
                        context,
                        5,
                        openPlansIntent,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                    )
                    views.setViewVisibility(R.id.widget_listview, View.GONE)
                    views.setViewVisibility(R.id.widget_empty_text, View.GONE)
                    views.setViewVisibility(R.id.widget_add_btn, View.GONE)
                    views.setViewVisibility(R.id.widget_refresh_btn, View.GONE)
                    views.setViewVisibility(R.id.widget_locked_container, View.VISIBLE)
                    views.setTextViewText(R.id.widget_live_dot, "🔒 LOCKED")
                    views.setTextColor(
                        R.id.widget_live_dot,
                        if (isDark) 0xFFFBBF24.toInt() else 0xFFB45309.toInt()
                    )
                    views.setTextViewText(R.id.widget_subtitle, "ویجت زنده • ویژه Plus و Premium")
                    views.setTextColor(
                        R.id.widget_locked_title,
                        if (isDark) 0xFFF8FAFC.toInt() else 0xFF0F172A.toInt()
                    )
                    views.setTextColor(
                        R.id.widget_locked_subtitle,
                        if (isDark) 0xFF94A3B8.toInt() else 0xFF64748B.toInt()
                    )
                    views.setInt(
                        R.id.widget_locked_cta,
                        "setBackgroundResource",
                        if (isDark) R.drawable.badge_done_dark else R.drawable.badge_done_light
                    )
                    views.setTextColor(
                        R.id.widget_locked_cta,
                        if (isDark) 0xFFFBBF24.toInt() else 0xFFB45309.toInt()
                    )
                    views.setOnClickPendingIntent(R.id.widget_locked_container, openPlansPendingIntent)
                    views.setOnClickPendingIntent(R.id.widget_locked_cta, openPlansPendingIntent)
                    lastBoundStructuralState[appWidgetId] = structuralState
                    appWidgetManager.updateAppWidget(appWidgetId, views)
                    return
                }

                views.setViewVisibility(R.id.widget_locked_container, View.GONE)
                views.setViewVisibility(R.id.widget_listview, View.VISIBLE)
                views.setViewVisibility(R.id.widget_add_btn, View.VISIBLE)
                views.setViewVisibility(R.id.widget_refresh_btn, View.VISIBLE)
                views.setTextViewText(R.id.widget_live_dot, "● LIVE")

                // Bind RemoteViewsService adapter for the scrollable ListView
                val serviceIntent = Intent(context, AniPriceAlertWidgetService::class.java).apply {
                    putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
                    data = Uri.parse(toUri(Intent.URI_INTENT_SCHEME))
                }
                views.setRemoteAdapter(R.id.widget_listview, serviceIntent)
                views.setEmptyView(R.id.widget_listview, R.id.widget_empty_text)

                // Item click template (tapping any row opens MainActivity)
                val itemClickIntent = Intent(context, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
                }
                val itemClickPendingIntent = PendingIntent.getActivity(
                    context,
                    2,
                    itemClickIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setPendingIntentTemplate(R.id.widget_listview, itemClickPendingIntent)

                lastBoundStructuralState[appWidgetId] = structuralState
                lastNotifiedListSignature[appWidgetId] = listSig

                // Push update and notify dataset changed ONCE
                appWidgetManager.updateAppWidget(appWidgetId, views)
                appWidgetManager.notifyAppWidgetViewDataChanged(appWidgetId, R.id.widget_listview)
            } catch (_: Exception) {}
        }

        fun updateAllWidgets(context: Context) {
            try {
                val appWidgetManager = AppWidgetManager.getInstance(context)
                val componentName = ComponentName(context, AniPriceAlertAppWidgetProvider::class.java)
                val appWidgetIds = appWidgetManager.getAppWidgetIds(componentName)
                if (appWidgetIds != null && appWidgetIds.isNotEmpty()) {
                    for (appWidgetId in appWidgetIds) {
                        updateAppWidget(context, appWidgetManager, appWidgetId)
                    }
                }
            } catch (_: Exception) {}
            AniPriceAlertBentoWidgetProvider.updateAllWidgets(context)
            AniPriceAlertCryptoWidgetProvider.updateAllWidgets(context)
            AniPriceAlertStocksWidgetProvider.updateAllWidgets(context)
            AniPriceAlertBourseWidgetProvider.updateAllWidgets(context)
            AniPriceAlertGoldFxWidgetProvider.updateAllWidgets(context)
            AniPriceAlertDateTickerWidgetProvider.updateAllWidgets(context)
        }
    }
}
