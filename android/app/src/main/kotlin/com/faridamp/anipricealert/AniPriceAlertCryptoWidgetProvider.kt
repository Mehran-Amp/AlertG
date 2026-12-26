package com.faridamp.anipricealert

import android.content.Context

/**
 * Home Screen Widget 1: Crypto Market Active Alerts Only (`crypto`).
 * Zero extra server load — filters shared cached widget JSON client-side.
 */
class AniPriceAlertCryptoWidgetProvider : BaseMarketWidgetProvider() {

    override val marketSpec: MarketWidgetSupport.MarketSpec = SPEC

    companion object {
        const val ACTION_REFRESH = "com.faridamp.anipricealert.ACTION_CRYPTO_REFRESH"

        val SPEC = MarketWidgetSupport.MarketSpec(
            group = MarketWidgetSupport.MARKET_CRYPTO,
            titleFa = "کریپتو",
            emptyMsgFa = "آلارم فعالی در کریپتو ندارید",
            accentDark = 0xFF10B981.toInt(),
            accentLight = 0xFF059669.toInt(),
            actionRefresh = ACTION_REFRESH,
            requestCodeBase = 100000
        )

        fun updateAllWidgets(context: Context) {
            MarketWidgetSupport.updateAllWidgets(
                context,
                AniPriceAlertCryptoWidgetProvider::class.java,
                SPEC
            )
        }
    }
}
