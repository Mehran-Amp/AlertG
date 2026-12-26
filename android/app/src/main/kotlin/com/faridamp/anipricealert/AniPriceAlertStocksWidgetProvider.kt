package com.faridamp.anipricealert

import android.content.Context

/**
 * Home Screen Widget 2: US & Global Stocks Active Alerts Only (`us_stocks`).
 * Zero extra server load — filters shared cached widget JSON client-side.
 */
class AniPriceAlertStocksWidgetProvider : BaseMarketWidgetProvider() {

    override val marketSpec: MarketWidgetSupport.MarketSpec = SPEC

    companion object {
        const val ACTION_REFRESH = "com.faridamp.anipricealert.ACTION_STOCKS_REFRESH"

        val SPEC = MarketWidgetSupport.MarketSpec(
            group = MarketWidgetSupport.MARKET_US_STOCKS,
            titleFa = "سهام آمریکا",
            emptyMsgFa = "آلارم فعالی در سهام آمریکا ندارید",
            accentDark = 0xFF38BDF8.toInt(),
            accentLight = 0xFF0284C7.toInt(),
            actionRefresh = ACTION_REFRESH,
            requestCodeBase = 200000
        )

        fun updateAllWidgets(context: Context) {
            MarketWidgetSupport.updateAllWidgets(
                context,
                AniPriceAlertStocksWidgetProvider::class.java,
                SPEC
            )
        }
    }
}
