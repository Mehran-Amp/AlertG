package com.faridamp.anipricealert

import android.content.Context

/**
 * Home Screen Widget 3: Tehran Bourse (TSETMC) Active Alerts Only (`tehran_bourse`).
 * Zero extra server load — filters shared cached widget JSON client-side.
 */
class AniPriceAlertBourseWidgetProvider : BaseMarketWidgetProvider() {

    override val marketSpec: MarketWidgetSupport.MarketSpec = SPEC

    companion object {
        const val ACTION_REFRESH = "com.faridamp.anipricealert.ACTION_BOURSE_REFRESH"

        val SPEC = MarketWidgetSupport.MarketSpec(
            group = MarketWidgetSupport.MARKET_TEHRAN_BOURSE,
            titleFa = "بورس تهران",
            emptyMsgFa = "آلارم فعالی در بورس تهران ندارید",
            accentDark = 0xFFF59E0B.toInt(),
            accentLight = 0xFFD97706.toInt(),
            actionRefresh = ACTION_REFRESH,
            requestCodeBase = 300000
        )

        fun updateAllWidgets(context: Context) {
            MarketWidgetSupport.updateAllWidgets(
                context,
                AniPriceAlertBourseWidgetProvider::class.java,
                SPEC
            )
        }
    }
}
