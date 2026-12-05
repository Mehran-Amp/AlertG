package com.example.bitcoin_checker

import android.content.Context

/**
 * Home Screen Widget 1: Crypto Market Active Alerts Only (`crypto`).
 * Zero extra server load — filters shared cached widget JSON client-side.
 */
class AlarmerCryptoWidgetProvider : BaseMarketWidgetProvider() {

    override val marketSpec: MarketWidgetSupport.MarketSpec = SPEC

    companion object {
        const val ACTION_REFRESH = "com.example.bitcoin_checker.ACTION_CRYPTO_REFRESH"
        const val ACTION_NEXT_PAGE = "com.example.bitcoin_checker.ACTION_CRYPTO_NEXT_PAGE"
        const val ACTION_PREV_PAGE = "com.example.bitcoin_checker.ACTION_CRYPTO_PREV_PAGE"

        val SPEC = MarketWidgetSupport.MarketSpec(
            group = MarketWidgetSupport.MARKET_CRYPTO,
            titleFa = "کریپتو",
            emptyMsgFa = "آلارم فعالی در کریپتو ندارید",
            accentDark = 0xFF10B981.toInt(),
            accentLight = 0xFF059669.toInt(),
            actionRefresh = ACTION_REFRESH,
            actionNext = ACTION_NEXT_PAGE,
            actionPrev = ACTION_PREV_PAGE,
            requestCodeBase = 100000
        )

        fun updateAllWidgets(context: Context) {
            MarketWidgetSupport.updateAllWidgets(
                context,
                AlarmerCryptoWidgetProvider::class.java,
                SPEC
            )
        }
    }
}
