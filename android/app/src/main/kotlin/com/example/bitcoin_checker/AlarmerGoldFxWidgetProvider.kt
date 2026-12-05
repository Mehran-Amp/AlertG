package com.example.bitcoin_checker

import android.content.Context

/**
 * Home Screen Widget 4: Gold, Coin & FX Active Alerts Only (`gold_fx`).
 * Zero extra server load — filters shared cached widget JSON client-side.
 */
class AlarmerGoldFxWidgetProvider : BaseMarketWidgetProvider() {

    override val marketSpec: MarketWidgetSupport.MarketSpec = SPEC

    companion object {
        const val ACTION_REFRESH = "com.example.bitcoin_checker.ACTION_GOLDFX_REFRESH"
        const val ACTION_NEXT_PAGE = "com.example.bitcoin_checker.ACTION_GOLDFX_NEXT_PAGE"
        const val ACTION_PREV_PAGE = "com.example.bitcoin_checker.ACTION_GOLDFX_PREV_PAGE"

        val SPEC = MarketWidgetSupport.MarketSpec(
            group = MarketWidgetSupport.MARKET_GOLD_FX,
            titleFa = "طلا و ارز",
            emptyMsgFa = "آلارم فعالی در طلا و ارز ندارید",
            accentDark = 0xFFFBBF24.toInt(),
            accentLight = 0xFFB45309.toInt(),
            actionRefresh = ACTION_REFRESH,
            actionNext = ACTION_NEXT_PAGE,
            actionPrev = ACTION_PREV_PAGE,
            requestCodeBase = 400000
        )

        fun updateAllWidgets(context: Context) {
            MarketWidgetSupport.updateAllWidgets(
                context,
                AlarmerGoldFxWidgetProvider::class.java,
                SPEC
            )
        }
    }
}
