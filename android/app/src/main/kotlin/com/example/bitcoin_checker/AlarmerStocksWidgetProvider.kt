package com.example.bitcoin_checker

import android.content.Context

/**
 * Home Screen Widget 2: US & Global Stocks Active Alerts Only (`us_stocks`).
 * Zero extra server load — filters shared cached widget JSON client-side.
 */
class AlarmerStocksWidgetProvider : BaseMarketWidgetProvider() {

    override val marketSpec: MarketWidgetSupport.MarketSpec = SPEC

    companion object {
        const val ACTION_REFRESH = "com.example.bitcoin_checker.ACTION_STOCKS_REFRESH"
        const val ACTION_NEXT_PAGE = "com.example.bitcoin_checker.ACTION_STOCKS_NEXT_PAGE"
        const val ACTION_PREV_PAGE = "com.example.bitcoin_checker.ACTION_STOCKS_PREV_PAGE"

        val SPEC = MarketWidgetSupport.MarketSpec(
            group = MarketWidgetSupport.MARKET_US_STOCKS,
            titleFa = "سهام آمریکا",
            emptyMsgFa = "آلارم فعالی در سهام آمریکا ندارید",
            accentDark = 0xFF38BDF8.toInt(),
            accentLight = 0xFF0284C7.toInt(),
            actionRefresh = ACTION_REFRESH,
            actionNext = ACTION_NEXT_PAGE,
            actionPrev = ACTION_PREV_PAGE,
            requestCodeBase = 200000
        )

        fun updateAllWidgets(context: Context) {
            MarketWidgetSupport.updateAllWidgets(
                context,
                AlarmerStocksWidgetProvider::class.java,
                SPEC
            )
        }
    }
}
