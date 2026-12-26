package com.faridamp.anipricealert

import android.content.Context
import android.content.Intent
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import org.json.JSONArray
import org.json.JSONObject

class AniPriceAlertWidgetService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory {
        return when (intent.getStringExtra(EXTRA_WIDGET_MODE)) {
            MODE_DATE_TICKER -> DateTickerRemoteViewsFactory(this.applicationContext)
            MODE_BENTO -> BentoPairRemoteViewsFactory(
                context = this.applicationContext,
                mode = MODE_BENTO,
                marketGroup = null
            )
            MODE_MARKET -> BentoPairRemoteViewsFactory(
                context = this.applicationContext,
                mode = MODE_MARKET,
                marketGroup = intent.getStringExtra(EXTRA_MARKET_GROUP)
            )
            else -> AniPriceAlertListRemoteViewsFactory(this.applicationContext, intent)
        }
    }

    companion object {
        const val EXTRA_WIDGET_MODE = "com.faridamp.anipricealert.EXTRA_WIDGET_MODE"
        const val EXTRA_MARKET_GROUP = "com.faridamp.anipricealert.EXTRA_MARKET_GROUP"
        const val MODE_DATE_TICKER = "date_ticker"
        const val MODE_BENTO = "bento"
        const val MODE_MARKET = "market"
    }
}

class DateTickerRemoteViewsFactory(
    private val context: Context
) : RemoteViewsService.RemoteViewsFactory {

    private var activeItems: List<JSONObject> = emptyList()
    private var isDark: Boolean = true

    override fun onCreate() {
        loadData()
    }

    override fun onDataSetChanged() {
        loadData()
    }

    private fun loadData() {
        try {
            val (dark, _, items) = MarketWidgetSupport.readThemeAndPayload(context)
            isDark = dark
            activeItems = items
        } catch (_: Exception) {
            isDark = true
            activeItems = emptyList()
        }
    }

    override fun onDestroy() {}

    override fun getCount(): Int = activeItems.size

    override fun getViewAt(position: Int): RemoteViews {
        val rowView = RemoteViews(context.packageName, R.layout.anipricealert_date_ticker_row_item)
        if (position < 0 || position >= activeItems.size) {
            return rowView
        }

        try {
            val item = activeItems[position]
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
            rowView.setInt(R.id.dt_row_root, "setBackgroundResource", rowBgRes)

            val accentRes = when {
                isGoldState -> R.drawable.widget_accent_gold
                isNeutral -> R.drawable.widget_accent_neutral
                isPositive -> R.drawable.widget_accent_green
                else -> R.drawable.widget_accent_red
            }
            rowView.setInt(R.id.dt_row_accent, "setBackgroundResource", accentRes)

            val primaryColor = if (isDark) 0xFFF8FAFC.toInt() else 0xFF0F172A.toInt()
            val priceSp = when {
                price.length <= 10 -> 16.5f
                price.length <= 13 -> 15f
                price.length <= 16 -> 13.5f
                else -> 12.5f
            }
            val badgeSp = if (badge.length > 10) 8.5f else 9.5f

            rowView.setTextViewText(R.id.dt_row_symbol, symbol)
            rowView.setTextColor(R.id.dt_row_symbol, primaryColor)

            rowView.setTextViewText(R.id.dt_row_price, price)
            rowView.setTextColor(R.id.dt_row_price, primaryColor)
            rowView.setTextViewTextSize(R.id.dt_row_price, TypedValue.COMPLEX_UNIT_SP, priceSp)

            rowView.setTextViewText(R.id.dt_row_badge, badge)
            rowView.setTextViewTextSize(R.id.dt_row_badge, TypedValue.COMPLEX_UNIT_SP, badgeSp)
            when {
                isGoldState -> {
                    rowView.setInt(
                        R.id.dt_row_badge,
                        "setBackgroundResource",
                        if (isDark) R.drawable.badge_done_dark else R.drawable.badge_done_light
                    )
                    rowView.setTextColor(
                        R.id.dt_row_badge,
                        if (isDark) 0xFFFBBF24.toInt() else 0xFFB45309.toInt()
                    )
                }
                isNeutral -> {
                    rowView.setInt(
                        R.id.dt_row_badge,
                        "setBackgroundResource",
                        if (isDark) R.drawable.badge_neutral_dark else R.drawable.badge_neutral_light
                    )
                    rowView.setTextColor(
                        R.id.dt_row_badge,
                        if (isDark) 0xFF94A3B8.toInt() else 0xFF475569.toInt()
                    )
                }
                isPositive -> {
                    rowView.setInt(
                        R.id.dt_row_badge,
                        "setBackgroundResource",
                        if (isDark) R.drawable.badge_green_dark else R.drawable.badge_green_light
                    )
                    rowView.setTextColor(
                        R.id.dt_row_badge,
                        if (isDark) 0xFF10B981.toInt() else 0xFF059669.toInt()
                    )
                }
                else -> {
                    rowView.setInt(
                        R.id.dt_row_badge,
                        "setBackgroundResource",
                        if (isDark) R.drawable.badge_red_dark else R.drawable.badge_red_light
                    )
                    rowView.setTextColor(
                        R.id.dt_row_badge,
                        if (isDark) 0xFFF43F5E.toInt() else 0xFFDC2626.toInt()
                    )
                }
            }

            val fillInIntent = Intent().apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            rowView.setOnClickFillInIntent(R.id.dt_row_root, fillInIntent)
        } catch (_: Exception) {}

        return rowView
    }

    override fun getLoadingView(): RemoteViews {
        val loadingView = RemoteViews(context.packageName, R.layout.anipricealert_date_ticker_row_item)
        loadingView.setInt(
            R.id.dt_row_root,
            "setBackgroundResource",
            if (isDark) R.drawable.ticker_row_neutral_dark else R.drawable.ticker_row_neutral_light
        )
        loadingView.setInt(R.id.dt_row_accent, "setBackgroundResource", R.drawable.widget_accent_neutral)
        loadingView.setTextViewText(R.id.dt_row_symbol, "")
        loadingView.setTextViewText(R.id.dt_row_price, "")
        loadingView.setTextViewText(R.id.dt_row_badge, "")
        return loadingView
    }
    override fun getViewTypeCount(): Int = 1
    override fun getItemId(position: Int): Long = position.toLong()
    override fun hasStableIds(): Boolean = true
}

class AniPriceAlertListRemoteViewsFactory(
    private val context: Context,
    private val intent: Intent
) : RemoteViewsService.RemoteViewsFactory {

    private var items: JSONArray = JSONArray()
    private var isDark: Boolean = true

    override fun onCreate() {
        loadData()
    }

    override fun onDataSetChanged() {
        loadData()
    }

    private fun loadData() {
        try {
            val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val hasAuthoritativeTheme = prefs.contains("flutter.widget_is_dark")
            val authoritativeIsDark = prefs.getBoolean("flutter.widget_is_dark", true)
            val jsonStr = prefs.getString("flutter.widget_alerts_json", null)
            if (jsonStr != null && jsonStr.isNotEmpty()) {
                val root = JSONObject(jsonStr)
                items = root.optJSONArray("items") ?: JSONArray()
                if (hasAuthoritativeTheme) {
                    isDark = authoritativeIsDark
                } else {
                    val themeObj = root.optJSONObject("theme")
                    isDark = when {
                        themeObj != null && themeObj.has("isDark") -> themeObj.optInt("isDark", 1) != 0
                        root.has("isDark") -> root.optBoolean("isDark", true)
                        else -> true
                    }
                }
            } else {
                items = JSONArray()
                isDark = if (hasAuthoritativeTheme) authoritativeIsDark else true
            }
        } catch (_: Exception) {
            items = JSONArray()
            isDark = true
        }
    }

    override fun onDestroy() {}

    override fun getCount(): Int = items.length()

    override fun getViewAt(position: Int): RemoteViews {
        val rowView = RemoteViews(context.packageName, R.layout.anipricealert_widget_row_item)
        if (position < 0 || position >= items.length()) {
            return rowView
        }

        try {
            val item = items.getJSONObject(position)
            val symbol = item.optString("symbol", "—")
            val sourceLabel = item.optString("sourceLabel", "")
            val targetText = item.optString("targetText", "")
            val legacySubtitle = item.optString("subtitle", "")
            val price = item.optString("price", "—")
            val badge = item.optString("badge", "—")
            val isDone = item.optBoolean("isDone", false)
            val isNeutral = item.optBoolean("isNeutral", false)
            val isNearTarget = item.optBoolean("isNearTarget", false)
            val isPositive = item.optBoolean("isPositive", false)
            val proximity = item.optInt("proximity", if (isDone && !isNeutral) 100 else 0).coerceIn(0, 100)

            // 2-Theme Card Background (Dark Obsidian vs Light Crisp White)
            val isTriggeredRow = isDone && !isNeutral
            val rowRes = if (isDark) {
                if (isTriggeredRow) R.drawable.widget_row_bg_done else R.drawable.widget_row_bg_dark
            } else {
                if (isTriggeredRow) R.drawable.widget_row_bg_done_light else R.drawable.widget_row_bg_light
            }
            rowView.setInt(R.id.item_root, "setBackgroundResource", rowRes)

            // Determine visual state: Gold (Triggered / Near Target), Neutral (0% / Paused), Emerald (Bullish), Coral (Bearish)
            val isGoldState = isTriggeredRow || isNearTarget || proximity >= 85

            val accentRes = when {
                isGoldState -> R.drawable.widget_accent_gold
                isNeutral -> R.drawable.widget_accent_neutral
                isPositive -> R.drawable.widget_accent_green
                else -> R.drawable.widget_accent_red
            }
            rowView.setInt(R.id.item_accent_bar, "setBackgroundResource", accentRes)

            // Line 1: Readable Symbol + Inline Source Tag + Compact Live Price
            rowView.setTextViewText(R.id.item_symbol, symbol)
            val symbolColor = if (isDark) {
                if (isTriggeredRow) 0xFFFBBF24.toInt() else 0xFFF8FAFC.toInt()
            } else {
                if (isTriggeredRow) 0xFFB45309.toInt() else 0xFF0F172A.toInt()
            }
            rowView.setTextColor(R.id.item_symbol, symbolColor)

            if (sourceLabel.isNotEmpty()) {
                rowView.setViewVisibility(R.id.item_source, View.VISIBLE)
                rowView.setTextViewText(R.id.item_source, "· $sourceLabel")
                rowView.setTextColor(R.id.item_source, 0xFF64748B.toInt())
            } else {
                rowView.setViewVisibility(R.id.item_source, View.GONE)
            }

            rowView.setTextViewText(R.id.item_price, price)
            rowView.setTextColor(
                R.id.item_price,
                if (isDark) 0xFFF8FAFC.toInt() else 0xFF0F172A.toInt()
            )

            // Line 2: Clean Target Condition + True Change/Status Badge
            val line2Text = when {
                targetText.isNotEmpty() -> targetText
                legacySubtitle.isNotEmpty() -> legacySubtitle
                else -> "آلارم فعال"
            }
            rowView.setTextViewText(R.id.item_subtitle, line2Text)
            rowView.setTextColor(
                R.id.item_subtitle,
                if (isDark) 0xFF94A3B8.toInt() else 0xFF475569.toInt()
            )

            rowView.setTextViewText(R.id.item_badge, badge)

            when {
                isGoldState -> {
                    rowView.setInt(
                        R.id.item_badge,
                        "setBackgroundResource",
                        if (isDark) R.drawable.badge_done_dark else R.drawable.badge_done_light
                    )
                    rowView.setTextColor(
                        R.id.item_badge,
                        if (isDark) 0xFFFBBF24.toInt() else 0xFFB45309.toInt()
                    )
                }
                isNeutral -> {
                    rowView.setInt(
                        R.id.item_badge,
                        "setBackgroundResource",
                        if (isDark) R.drawable.badge_neutral_dark else R.drawable.badge_neutral_light
                    )
                    rowView.setTextColor(
                        R.id.item_badge,
                        if (isDark) 0xFF94A3B8.toInt() else 0xFF475569.toInt()
                    )
                }
                isPositive -> {
                    rowView.setInt(
                        R.id.item_badge,
                        "setBackgroundResource",
                        if (isDark) R.drawable.badge_green_dark else R.drawable.badge_green_light
                    )
                    rowView.setTextColor(
                        R.id.item_badge,
                        if (isDark) 0xFF10B981.toInt() else 0xFF059669.toInt()
                    )
                }
                else -> {
                    rowView.setInt(
                        R.id.item_badge,
                        "setBackgroundResource",
                        if (isDark) R.drawable.badge_red_dark else R.drawable.badge_red_light
                    )
                    rowView.setTextColor(
                        R.id.item_badge,
                        if (isDark) 0xFFF43F5E.toInt() else 0xFFDC2626.toInt()
                    )
                }
            }

            // Bottom Row: Dynamic State-Aware Target Proximity Bar + Micro Percentage Label
            val allBarIds = intArrayOf(
                R.id.item_proximity_bar_green,
                R.id.item_proximity_bar_red,
                R.id.item_proximity_bar_gold,
                R.id.item_proximity_bar_green_light,
                R.id.item_proximity_bar_red_light,
                R.id.item_proximity_bar_gold_light
            )
            val activeBarId: Int
            val pctColor: Int
            when {
                isGoldState -> {
                    activeBarId = if (isDark) R.id.item_proximity_bar_gold else R.id.item_proximity_bar_gold_light
                    pctColor = if (isDark) 0xFFFBBF24.toInt() else 0xFFB45309.toInt()
                }
                isNeutral -> {
                    activeBarId = if (isDark) R.id.item_proximity_bar_green else R.id.item_proximity_bar_green_light
                    pctColor = if (isDark) 0xFF94A3B8.toInt() else 0xFF64748B.toInt()
                }
                isPositive -> {
                    activeBarId = if (isDark) R.id.item_proximity_bar_green else R.id.item_proximity_bar_green_light
                    pctColor = if (isDark) 0xFF34D399.toInt() else 0xFF059669.toInt()
                }
                else -> {
                    activeBarId = if (isDark) R.id.item_proximity_bar_red else R.id.item_proximity_bar_red_light
                    pctColor = if (isDark) 0xFFFB7185.toInt() else 0xFFDC2626.toInt()
                }
            }
            for (barId in allBarIds) {
                rowView.setViewVisibility(barId, if (barId == activeBarId) View.VISIBLE else View.GONE)
            }
            rowView.setProgressBar(activeBarId, 100, proximity, false)
            rowView.setTextColor(R.id.item_proximity_pct, pctColor)
            rowView.setTextViewText(R.id.item_proximity_pct, "$proximity%")

            // Fill-in Intent so clicking on any card row launches the app
            val fillInIntent = Intent().apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            rowView.setOnClickFillInIntent(R.id.item_root, fillInIntent)
        } catch (_: Exception) {}

        return rowView
    }

    override fun getLoadingView(): RemoteViews {
        val loadingView = RemoteViews(context.packageName, R.layout.anipricealert_widget_row_item)
        loadingView.setInt(
            R.id.item_root,
            "setBackgroundResource",
            if (isDark) R.drawable.widget_row_bg_dark else R.drawable.widget_row_bg_light
        )
        loadingView.setTextViewText(R.id.item_symbol, "")
        loadingView.setTextViewText(R.id.item_price, "")
        loadingView.setTextViewText(R.id.item_subtitle, "")
        loadingView.setTextViewText(R.id.item_badge, "")
        loadingView.setTextViewText(R.id.item_proximity_pct, "")
        return loadingView
    }
    override fun getViewTypeCount(): Int = 1
    override fun getItemId(position: Int): Long = position.toLong()
    override fun hasStableIds(): Boolean = true
}

class BentoPairRemoteViewsFactory(
    private val context: Context,
    private val mode: String,
    private val marketGroup: String?
) : RemoteViewsService.RemoteViewsFactory {

    private data class RowTileSlots(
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

    private var items: List<JSONObject> = emptyList()
    private var isDark: Boolean = true

    override fun onCreate() {
        loadData()
    }

    override fun onDataSetChanged() {
        loadData()
    }

    private fun loadData() {
        try {
            if (mode == AniPriceAlertWidgetService.MODE_MARKET) {
                val (dark, _, activeItems) = MarketWidgetSupport.readThemeAndPayload(context)
                isDark = dark
                val targetGroup = marketGroup.orEmpty()
                items = if (targetGroup.isNotEmpty()) {
                    activeItems.filter { MarketWidgetSupport.resolveMarketGroup(it) == targetGroup }
                } else {
                    activeItems
                }
            } else {
                val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                val hasAuthoritativeTheme = prefs.contains("flutter.widget_is_dark")
                val authoritativeIsDark = prefs.getBoolean("flutter.widget_is_dark", true)
                val jsonStr = prefs.getString("flutter.widget_alerts_json", null)
                if (!jsonStr.isNullOrEmpty()) {
                    val root = JSONObject(jsonStr)
                    if (hasAuthoritativeTheme) {
                        isDark = authoritativeIsDark
                    } else {
                        val themeObj = root.optJSONObject("theme")
                        isDark = when {
                            themeObj != null && themeObj.has("isDark") -> themeObj.optInt("isDark", 1) != 0
                            root.has("isDark") -> root.optBoolean("isDark", true)
                            else -> true
                        }
                    }
                    val arr = root.optJSONArray("items")
                    val list = ArrayList<JSONObject>(arr?.length() ?: 0)
                    if (arr != null) {
                        for (i in 0 until arr.length()) {
                            val obj = arr.optJSONObject(i) ?: continue
                            list.add(obj)
                        }
                    }
                    items = list
                } else {
                    isDark = if (hasAuthoritativeTheme) authoritativeIsDark else true
                    items = emptyList()
                }
            }
        } catch (_: Exception) {
            isDark = true
            items = emptyList()
        }
    }

    override fun onDestroy() {}

    override fun getCount(): Int {
        if (items.isEmpty()) return 0
        return (items.size + 1) / 2
    }

    override fun getViewAt(position: Int): RemoteViews {
        val rowView = RemoteViews(context.packageName, R.layout.anipricealert_bento_row_item)
        val leftIdx = position * 2
        if (position < 0 || leftIdx >= items.size) {
            return rowView
        }

        try {
            bindPopulatedSlot(rowView, LEFT_SLOT, items[leftIdx])
            val rightIdx = leftIdx + 1
            if (rightIdx < items.size) {
                bindPopulatedSlot(rowView, RIGHT_SLOT, items[rightIdx])
            } else {
                bindEmptySlot(rowView, RIGHT_SLOT)
            }
        } catch (_: Exception) {}

        return rowView
    }

    private fun bindPopulatedSlot(
        views: RemoteViews,
        slot: RowTileSlots,
        item: JSONObject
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

        val tileBgRes = when {
            isGoldState -> if (isDark) R.drawable.bento_tile_gold_dark else R.drawable.bento_tile_gold_light
            isNeutral -> if (isDark) R.drawable.bento_tile_neutral_dark else R.drawable.bento_tile_neutral_light
            isPositive -> if (isDark) R.drawable.bento_tile_green_dark else R.drawable.bento_tile_green_light
            else -> if (isDark) R.drawable.bento_tile_red_dark else R.drawable.bento_tile_red_light
        }
        views.setInt(slot.tileId, "setBackgroundResource", tileBgRes)
        views.setViewVisibility(slot.contentId, View.VISIBLE)
        views.setViewVisibility(slot.emptyId, View.GONE)

        val symbolColor = when {
            isTriggered -> if (isDark) 0xFFFBBF24.toInt() else 0xFFB45309.toInt()
            isDark -> 0xFFF8FAFC.toInt()
            else -> 0xFF0F172A.toInt()
        }
        val priceColor = if (isDark) 0xFFF8FAFC.toInt() else 0xFF0F172A.toInt()
        val targetColor = if (isDark) 0xFF94A3B8.toInt() else 0xFF475569.toInt()

        val priceSp = when {
            price.length <= 8 -> 18f
            price.length <= 11 -> 16.5f
            price.length <= 14 -> 14.5f
            else -> 13f
        }

        views.setTextViewText(slot.symbolId, symbol)
        views.setTextColor(slot.symbolId, symbolColor)
        views.setTextViewText(slot.priceId, price)
        views.setTextColor(slot.priceId, priceColor)
        views.setTextViewTextSize(slot.priceId, TypedValue.COMPLEX_UNIT_SP, priceSp)
        views.setTextViewText(slot.targetId, targetText)
        views.setTextColor(slot.targetId, targetColor)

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

        val openAppFillIn = Intent().apply {
            putExtra(AniPriceAlertAppWidgetProvider.EXTRA_OPEN_CREATE_ALERT, false)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        views.setOnClickFillInIntent(slot.tileId, openAppFillIn)
    }

    private fun bindEmptySlot(
        views: RemoteViews,
        slot: RowTileSlots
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

        val addFillIn = Intent().apply {
            action = AniPriceAlertAppWidgetProvider.ACTION_OPEN_CREATE_ALERT
            putExtra(AniPriceAlertAppWidgetProvider.EXTRA_OPEN_CREATE_ALERT, true)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        views.setOnClickFillInIntent(slot.tileId, addFillIn)
    }

    override fun getLoadingView(): RemoteViews {
        val loadingView = RemoteViews(context.packageName, R.layout.anipricealert_bento_row_item)
        val bgRes = if (isDark) R.drawable.bento_tile_neutral_dark else R.drawable.bento_tile_neutral_light
        loadingView.setInt(R.id.bento_row_tile_0, "setBackgroundResource", bgRes)
        loadingView.setInt(R.id.bento_row_tile_1, "setBackgroundResource", bgRes)
        loadingView.setTextViewText(R.id.bento_row_symbol_0, "")
        loadingView.setTextViewText(R.id.bento_row_price_0, "")
        loadingView.setTextViewText(R.id.bento_row_target_0, "")
        loadingView.setTextViewText(R.id.bento_row_badge_0, "")
        loadingView.setTextViewText(R.id.bento_row_symbol_1, "")
        loadingView.setTextViewText(R.id.bento_row_price_1, "")
        loadingView.setTextViewText(R.id.bento_row_target_1, "")
        loadingView.setTextViewText(R.id.bento_row_badge_1, "")
        return loadingView
    }

    override fun getViewTypeCount(): Int = 1
    override fun getItemId(position: Int): Long = position.toLong()
    override fun hasStableIds(): Boolean = true

    companion object {
        private val LEFT_SLOT = RowTileSlots(
            tileId = R.id.bento_row_tile_0,
            contentId = R.id.bento_row_content_0,
            emptyId = R.id.bento_row_empty_0,
            emptyPlusId = R.id.bento_row_empty_plus_0,
            emptyLabelId = R.id.bento_row_empty_label_0,
            symbolId = R.id.bento_row_symbol_0,
            badgeId = R.id.bento_row_badge_0,
            priceId = R.id.bento_row_price_0,
            targetId = R.id.bento_row_target_0,
            barGreenDark = R.id.bento_row_bar_green_0,
            barRedDark = R.id.bento_row_bar_red_0,
            barGoldDark = R.id.bento_row_bar_gold_0,
            barGreenLight = R.id.bento_row_bar_green_light_0,
            barRedLight = R.id.bento_row_bar_red_light_0,
            barGoldLight = R.id.bento_row_bar_gold_light_0
        )

        private val RIGHT_SLOT = RowTileSlots(
            tileId = R.id.bento_row_tile_1,
            contentId = R.id.bento_row_content_1,
            emptyId = R.id.bento_row_empty_1,
            emptyPlusId = R.id.bento_row_empty_plus_1,
            emptyLabelId = R.id.bento_row_empty_label_1,
            symbolId = R.id.bento_row_symbol_1,
            badgeId = R.id.bento_row_badge_1,
            priceId = R.id.bento_row_price_1,
            targetId = R.id.bento_row_target_1,
            barGreenDark = R.id.bento_row_bar_green_1,
            barRedDark = R.id.bento_row_bar_red_1,
            barGoldDark = R.id.bento_row_bar_gold_1,
            barGreenLight = R.id.bento_row_bar_green_light_1,
            barRedLight = R.id.bento_row_bar_red_light_1,
            barGoldLight = R.id.bento_row_bar_gold_light_1
        )
    }
}
