package com.example.bitcoin_checker

import android.content.Context

/**
 * Home Screen Widget 3: Tehran Bourse (TSETMC) Active Alerts Only (`tehran_bourse`).
 * Zero extra server load — filters shared cached widget JSON client-side.
 */
class AlarmerBourseWidgetProvider : BaseMarketWidgetProvider() {

    override val marketSpec: MarketWidgetSupport.MarketSpec = SPEC

    companion object {
        const val ACTION_REFRESH = "com.example.bitcoin_checker.ACTION_BOURSE_REFRESH"
        const val ACTION_NEXT_PAGE = "com.example.bitcoin_checker.ACTION_BOURSE_NEXT_PAGE"
        const val ACTION_PREV_PAGE = "com.example.bitcoin_checker.ACTION_BOURSE_PREV_PAGE"

        val SPEC = MarketWidgetSupport.MarketSpec(
            group = MarketWidgetSupport.MARKET_TEHRAN_BOURSE,
            titleFa = "بورس تهران",
            emptyMsgFa = "آلارم فعالی در بورس تهران ندارید",
            accentDark = 0xFFF59E0B.toInt(),
            accentLight = 0xFFD97706.toInt(),
            actionRefresh = ACTION_REFRESH,
            actionNext = ACTION_NEXT_PAGE,
            actionPrev = ACTION_PREV_PAGE,
            requestCodeBase = 300000
        )

        fun updateAllWidgets(context: Context) {
            MarketWidgetSupport.updateAllWidgets(
                context,
                AlarmerBourseWidgetProvider::class.java,
                SPEC
            )
        }
    }
}
