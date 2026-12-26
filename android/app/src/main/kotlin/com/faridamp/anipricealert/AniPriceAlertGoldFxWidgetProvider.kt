package com.faridamp.anipricealert

import android.content.Context

/**
 * Home Screen Widget 4: Gold, Coin & FX Active Alerts Only (`gold_fx`).
 * Zero extra server load — filters shared cached widget JSON client-side.
 */
class AniPriceAlertGoldFxWidgetProvider : BaseMarketWidgetProvider() {

    override val marketSpec: MarketWidgetSupport.MarketSpec = SPEC

    companion object {
        const val ACTION_REFRESH = "com.faridamp.anipricealert.ACTION_GOLDFX_REFRESH"

        val SPEC = MarketWidgetSupport.MarketSpec(
            group = MarketWidgetSupport.MARKET_GOLD_FX,
            titleFa = "طلا و ارز",
            emptyMsgFa = "آلارم فعالی در طلا و ارز ندارید",
            accentDark = 0xFFFBBF24.toInt(),
            accentLight = 0xFFB45309.toInt(),
            actionRefresh = ACTION_REFRESH,
            requestCodeBase = 400000
        )

        fun updateAllWidgets(context: Context) {
            MarketWidgetSupport.updateAllWidgets(
                context,
                AniPriceAlertGoldFxWidgetProvider::class.java,
                SPEC
            )
        }
    }
}
