package com.faridamp.anipricealert

import android.content.Context
import org.json.JSONObject
import java.util.Calendar
import java.util.GregorianCalendar
import java.util.TimeZone

/**
 * Pure Kotlin calendar & weekday/date formatter matching `PersistentNotificationText.dart` 1:1.
 * Computes Jalali, Gregorian, and Hijri (Umm al-Qura) dates offline with zero server calls
 * and zero risk of crash in Home Screen AppWidget RemoteViews.
 */
object AniPriceAlertCalendarHelper {

    private val WEEKDAYS_EN = arrayOf(
        "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"
    )
    private val WEEKDAYS_FA = arrayOf(
        "دوشنبه", "سه‌شنبه", "چهارشنبه", "پنجشنبه", "جمعه", "شنبه", "یکشنبه"
    )

    private val GREGORIAN_MONTHS_EN = arrayOf(
        "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
    )
    private val GREGORIAN_MONTHS_FA = arrayOf(
        "ژانویه", "فوریه", "مارس", "آوریل", "مه", "ژوئن", "ژوئیه", "اوت", "سپتامبر", "اکتبر", "نوامبر", "دسامبر"
    )

    private val JALALI_MONTHS_EN = arrayOf(
        "Farvardin", "Ordibehesht", "Khordad", "Tir", "Mordad", "Shahrivar",
        "Mehr", "Aban", "Azar", "Dey", "Bahman", "Esfand"
    )
    private val JALALI_MONTHS_SHORT_EN = arrayOf(
        "Far", "Ord", "Kho", "Tir", "Mor", "Sha",
        "Meh", "Aba", "Aza", "Dey", "Bah", "Esf"
    )
    private val JALALI_MONTHS_FA = arrayOf(
        "فروردین", "اردیبهشت", "خرداد", "تیر", "مرداد", "شهریور",
        "مهر", "آبان", "آذر", "دی", "بهمن", "اسفند"
    )

    private val HIJRI_MONTHS_EN = arrayOf(
        "Muharram", "Safar", "Rabi I", "Rabi II", "Jumada I", "Jumada II",
        "Rajab", "Shaban", "Ramadan", "Shawwal", "Dhu al-Qadah", "Dhu al-Hijjah"
    )
    private val HIJRI_MONTHS_FA = arrayOf(
        "محرم", "صفر", "ربیع‌الاول", "ربیع‌الثانی", "جمادی‌الاول", "جمادی‌الثانی",
        "رجب", "شعبان", "رمضان", "شوال", "ذی‌القعده", "ذی‌الحجه"
    )

    private const val HIJRI_FIRST_YEAR = 1400
    private val HIJRI_STARTS = intArrayOf(
        3610, 3965, 4318, 4673, 5027, 5382, 5736, 6091, 6445, 6799, 7153, 7508, 7862, 8217,
        8572, 8926, 9280, 9634, 9988, 10343, 10698, 11053, 11407, 11761, 12115, 12469, 12824,
        13179, 13533, 13888, 14242, 14596, 14950, 15304, 15659, 16013, 16368, 16722, 17076,
        17430, 17785, 18139, 18494, 18848, 19203, 19557, 19911, 20265, 20620, 20975, 21329,
        21683, 22037, 22392, 22746, 23101, 23455, 23810, 24164, 24518, 24872, 25227, 25581,
        25936, 26290, 26645, 26999, 27353, 27707, 28062, 28416, 28771, 29125, 29479, 29833,
        30188, 30542, 30897, 31251, 31606, 31960, 32314, 32668, 33023, 33377, 33732, 34087,
        34441, 34795, 35149, 35503, 35858, 36213, 36567, 36921, 37275, 37629, 37984, 38338,
        38693, 39047
    )
    private val HIJRI_MASKS = intArrayOf(
        3403, 1322, 2647, 1198, 2422, 1388, 2901, 2730, 2645, 1197, 2397, 730, 1497, 3506,
        2980, 2890, 2645, 693, 1397, 2922, 3026, 3012, 2953, 2709, 1325, 1453, 2922, 1748,
        3529, 3474, 2726, 2390, 686, 1389, 874, 2901, 2730, 2381, 1181, 2397, 698, 1461,
        1450, 3413, 2714, 2350, 622, 1373, 2778, 1748, 1701, 1355, 2711, 1358, 2734, 1452,
        2985, 3474, 2853, 1611, 3243, 1370, 2901, 1746, 3749, 3658, 2709, 1325, 2733, 876,
        1881, 1746, 1685, 1325, 2651, 1210, 2490, 948, 2921, 2898, 2726, 1206, 2413, 748,
        1753, 3762, 3412, 3370, 2646, 1198, 2413, 3434, 2900, 2857, 2707, 1323, 2647, 1334,
        2741, 1706
    )
    private val J_BREAKS = intArrayOf(
        -61, 9, 38, 199, 426, 686, 756, 818, 1111, 1181, 1210, 1635, 2060, 2097,
        2192, 2262, 2324, 2394, 2456, 3178
    )

    fun toPersianDigits(input: String): String {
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

    fun resolveCalendarType(pref: String, lang: String): String {
        return when (pref) {
            "jalali", "gregorian", "hijri" -> pref
            else -> if (lang == "fa") "jalali" else "gregorian"
        }
    }

    fun formatTodayTitle(
        context: Context,
        root: JSONObject? = null,
        nowCal: Calendar = Calendar.getInstance()
    ): String {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val lang = try {
            if (prefs.contains("flutter.widget_lang")) {
                prefs.getString("flutter.widget_lang", "fa") ?: "fa"
            } else {
                root?.optString("lang", "fa")?.ifBlank { "fa" } ?: "fa"
            }
        } catch (_: Exception) {
            "fa"
        }
        val calPref = try {
            if (prefs.contains("flutter.widget_calendar_pref")) {
                prefs.getString("flutter.widget_calendar_pref", "auto") ?: "auto"
            } else {
                root?.optString("calendarPref", "auto")?.ifBlank { "auto" } ?: "auto"
            }
        } catch (_: Exception) {
            "auto"
        }
        val hijriOffset = try {
            when {
                prefs.contains("flutter.widget_hijri_offset") -> {
                    try {
                        prefs.getInt("flutter.widget_hijri_offset", 0)
                    } catch (_: ClassCastException) {
                        prefs.getLong("flutter.widget_hijri_offset", 0L).toInt()
                    }
                }
                root != null -> root.optInt("hijriOffsetDays", 0)
                else -> 0
            }
        } catch (_: Exception) {
            0
        }.coerceIn(-1, 1)

        val resolvedCalendar = resolveCalendarType(calPref, lang)
        return formatTitle(
            nowCal = nowCal,
            calendarType = resolvedCalendar,
            lang = lang,
            hijriOffsetDays = hijriOffset
        )
    }

    fun formatTodayParts(
        context: Context,
        root: JSONObject? = null,
        nowCal: Calendar = Calendar.getInstance()
    ): Pair<String, String> {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val lang = try {
            if (prefs.contains("flutter.widget_lang")) {
                prefs.getString("flutter.widget_lang", "fa") ?: "fa"
            } else {
                root?.optString("lang", "fa")?.ifBlank { "fa" } ?: "fa"
            }
        } catch (_: Exception) {
            "fa"
        }
        val calPref = try {
            if (prefs.contains("flutter.widget_calendar_pref")) {
                prefs.getString("flutter.widget_calendar_pref", "auto") ?: "auto"
            } else {
                root?.optString("calendarPref", "auto")?.ifBlank { "auto" } ?: "auto"
            }
        } catch (_: Exception) {
            "auto"
        }
        val hijriOffset = try {
            when {
                prefs.contains("flutter.widget_hijri_offset") -> {
                    try {
                        prefs.getInt("flutter.widget_hijri_offset", 0)
                    } catch (_: ClassCastException) {
                        prefs.getLong("flutter.widget_hijri_offset", 0L).toInt()
                    }
                }
                root != null -> root.optInt("hijriOffsetDays", 0)
                else -> 0
            }
        } catch (_: Exception) {
            0
        }.coerceIn(-1, 1)

        val resolvedCalendar = resolveCalendarType(calPref, lang)
        return formatParts(
            nowCal = nowCal,
            calendarType = resolvedCalendar,
            lang = lang,
            hijriOffsetDays = hijriOffset
        )
    }

    fun formatParts(
        nowCal: Calendar,
        calendarType: String,
        lang: String,
        hijriOffsetDays: Int = 0
    ): Pair<String, String> {
        val fa = lang == "fa"
        val weekdayIdx = when (nowCal.get(Calendar.DAY_OF_WEEK)) {
            Calendar.MONDAY -> 0
            Calendar.TUESDAY -> 1
            Calendar.WEDNESDAY -> 2
            Calendar.THURSDAY -> 3
            Calendar.FRIDAY -> 4
            Calendar.SATURDAY -> 5
            else -> 6
        }
        val weekday = (if (fa) WEEKDAYS_FA else WEEKDAYS_EN)[weekdayIdx]

        val gYear = nowCal.get(Calendar.YEAR)
        val gMonth = nowCal.get(Calendar.MONTH) + 1
        val gDay = nowCal.get(Calendar.DAY_OF_MONTH)
        val epochDay = epochDay(gYear, gMonth, gDay)

        var datePart: String? = null
        when (calendarType) {
            "jalali" -> {
                val j = jalaliFromEpochDay(epochDay)
                val months = if (fa) JALALI_MONTHS_FA else JALALI_MONTHS_EN
                datePart = "${j[2]} ${months[j[1] - 1]} ${j[0]}"
            }
            "hijri" -> {
                val off = hijriOffsetDays.coerceIn(-1, 1)
                val h = hijriFromEpochDay(epochDay + off)
                if (h != null) {
                    val months = if (fa) HIJRI_MONTHS_FA else HIJRI_MONTHS_EN
                    datePart = "${h[2]} ${months[h[1] - 1]} ${h[0]}"
                }
            }
        }
        if (datePart == null) {
            val months = if (fa) GREGORIAN_MONTHS_FA else GREGORIAN_MONTHS_EN
            datePart = "$gDay ${months[gMonth - 1]} $gYear"
        }

        val finalDate = if (fa) toPersianDigits(datePart) else datePart
        return Pair(weekday, finalDate)
    }

    fun readSecondaryCalendarsEnabled(
        context: Context,
        root: JSONObject? = null
    ): Boolean {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        return try {
            when {
                prefs.contains("flutter.widget_show_secondary_calendars") ->
                    prefs.getBoolean("flutter.widget_show_secondary_calendars", true)
                root != null && root.has("showSecondaryCalendars") ->
                    root.optBoolean("showSecondaryCalendars", true)
                else -> true
            }
        } catch (_: Exception) {
            true
        }
    }

    fun readShowDateTimeEnabled(
        context: Context,
        root: JSONObject? = null
    ): Boolean {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        return try {
            when {
                prefs.contains("flutter.widget_show_date_time") ->
                    prefs.getBoolean("flutter.widget_show_date_time", true)
                root != null && root.has("showDateTime") ->
                    root.optBoolean("showDateTime", true)
                else -> true
            }
        } catch (_: Exception) {
            true
        }
    }

    fun formatDateOnly(
        nowCal: Calendar,
        calendarType: String,
        lang: String,
        hijriOffsetDays: Int = 0,
        compact: Boolean = false
    ): String {
        val code = lang.trim().lowercase()
        val fa = code == "fa"
        val rtlHijri = fa || code == "ar" || code == "ckb"
        val gYear = nowCal.get(Calendar.YEAR)
        val gMonth = nowCal.get(Calendar.MONTH) + 1
        val gDay = nowCal.get(Calendar.DAY_OF_MONTH)
        val epochDay = epochDay(gYear, gMonth, gDay)

        if (calendarType == "jalali") {
            val j = jalaliFromEpochDay(epochDay)
            val month = (if (fa) JALALI_MONTHS_FA else JALALI_MONTHS_SHORT_EN)[j[1] - 1]
            val raw = if (compact) "${j[2]} $month" else "${j[2]} $month ${j[0]}"
            return if (fa) toPersianDigits(raw) else raw
        }

        if (calendarType == "hijri") {
            val off = hijriOffsetDays.coerceIn(-1, 1)
            val h = hijriFromEpochDay(epochDay + off)
            if (h != null) {
                val month = (if (rtlHijri) HIJRI_MONTHS_FA else HIJRI_MONTHS_EN)[h[1] - 1]
                val raw = if (compact) "${h[2]} $month" else "${h[2]} $month ${h[0]}"
                return if (fa) toPersianDigits(raw) else raw
            }
        }

        val gMonthName = GREGORIAN_MONTHS_EN[gMonth - 1]
        return if (compact) "$gDay $gMonthName" else "$gDay $gMonthName $gYear"
    }

    fun formatSecondaryDateParts(
        context: Context,
        root: JSONObject? = null,
        nowCal: Calendar = Calendar.getInstance(),
        compact: Boolean = false
    ): Pair<String, String> {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val lang = try {
            if (prefs.contains("flutter.widget_lang")) {
                prefs.getString("flutter.widget_lang", "fa") ?: "fa"
            } else {
                root?.optString("lang", "fa")?.ifBlank { "fa" } ?: "fa"
            }
        } catch (_: Exception) {
            "fa"
        }
        val calPref = try {
            if (prefs.contains("flutter.widget_calendar_pref")) {
                prefs.getString("flutter.widget_calendar_pref", "auto") ?: "auto"
            } else {
                root?.optString("calendarPref", "auto")?.ifBlank { "auto" } ?: "auto"
            }
        } catch (_: Exception) {
            "auto"
        }
        val hijriOffset = try {
            when {
                prefs.contains("flutter.widget_hijri_offset") -> {
                    try {
                        prefs.getInt("flutter.widget_hijri_offset", 0)
                    } catch (_: ClassCastException) {
                        prefs.getLong("flutter.widget_hijri_offset", 0L).toInt()
                    }
                }
                root != null -> root.optInt("hijriOffsetDays", 0)
                else -> 0
            }
        } catch (_: Exception) {
            0
        }.coerceIn(-1, 1)

        val primary = resolveCalendarType(calPref, lang)
        val (calFirst, calSecond) = when (primary) {
            "jalali" -> Pair("gregorian", "hijri")
            "gregorian" -> Pair("jalali", "hijri")
            else -> Pair("jalali", "gregorian")
        }
        return Pair(
            formatDateOnly(nowCal, calFirst, lang, hijriOffset, compact),
            formatDateOnly(nowCal, calSecond, lang, hijriOffset, compact)
        )
    }

    fun formatTitle(
        nowCal: Calendar,
        calendarType: String,
        lang: String,
        hijriOffsetDays: Int = 0
    ): String {
        val (weekday, datePart) = formatParts(
            nowCal = nowCal,
            calendarType = calendarType,
            lang = lang,
            hijriOffsetDays = hijriOffsetDays
        )
        return "$weekday · $datePart"
    }

    private fun epochDay(year: Int, month1to12: Int, dayOfMonth: Int): Int {
        val utcCal = GregorianCalendar(TimeZone.getTimeZone("UTC"))
        utcCal.clear()
        utcCal.set(year, month1to12 - 1, dayOfMonth, 0, 0, 0)
        return (utcCal.timeInMillis / 86_400_000L).toInt()
    }

    private fun hijriFromEpochDay(d: Int): IntArray? {
        if (d < HIJRI_STARTS[0] || d >= HIJRI_STARTS[HIJRI_STARTS.size - 1]) {
            return null
        }
        var yi = 0
        for (i in HIJRI_MASKS.indices) {
            if (HIJRI_STARTS[i] <= d) {
                yi = i
            } else {
                break
            }
        }
        var rem = d - HIJRI_STARTS[yi]
        var m = 0
        while (m < 12) {
            val len = if (((HIJRI_MASKS[yi] shr m) and 1) == 1) 30 else 29
            if (rem < len) break
            rem -= len
            m++
        }
        if (m > 11) return null
        return intArrayOf(HIJRI_FIRST_YEAR + yi, m + 1, rem + 1)
    }

    private fun div(a: Int, b: Int): Int = a / b
    private fun mod(a: Int, b: Int): Int = a - (a / b) * b

    private fun jalCal(jy: Int): IntArray {
        val bl = J_BREAKS.size
        val gy = jy + 621
        var leapJ = -14
        var jp = J_BREAKS[0]
        var jump = 0
        for (i in 1 until bl) {
            val jm = J_BREAKS[i]
            jump = jm - jp
            if (jy < jm) break
            leapJ = leapJ + div(jump, 33) * 8 + div(mod(jump, 33), 4)
            jp = jm
        }
        var n = jy - jp
        leapJ = leapJ + div(n, 33) * 8 + div(mod(n, 33) + 3, 4)
        if (mod(jump, 33) == 4 && jump - n == 4) leapJ += 1
        val leapG = div(gy, 4) - div((div(gy, 100) + 1) * 3, 4) - 150
        val march = 20 + leapJ - leapG
        if (jump - n < 6) n = n - jump + div(jump + 4, 33) * 33
        var leap = mod(mod(n + 1, 33) - 1, 4)
        if (leap == -1) leap = 4
        return intArrayOf(leap, gy, march)
    }

    private fun g2d(gy: Int, gm: Int, gd: Int): Int {
        var d = div((gy + div(gm - 8, 6) + 100100) * 1461, 4) +
            div(153 * mod(gm + 9, 12) + 2, 5) +
            gd -
            34840408
        d = d - div(div(gy + 100100 + div(gm - 8, 6), 100) * 3, 4) + 752
        return d
    }

    private fun d2gYear(jdn: Int): Int {
        var j = 4 * jdn + 139361631
        j = j + div(div(4 * jdn + 183187720, 146097) * 3, 4) * 4 - 3908
        val i = div(mod(j, 1461), 4) * 5 + 308
        val gm = div(i, 153) % 12 + 1
        return div(j, 1461) - 100100 + div(8 - gm, 6)
    }

    private fun jalaliFromEpochDay(epochDay: Int): IntArray {
        val jdn = epochDay + 2440588
        val gy = d2gYear(jdn)
        var jy = gy - 621
        val r = jalCal(jy)
        val jdn1f = g2d(gy, 3, r[2])
        var k = jdn - jdn1f
        if (k >= 0) {
            if (k <= 185) {
                return intArrayOf(jy, 1 + div(k, 31), mod(k, 31) + 1)
            }
            k -= 186
        } else {
            jy -= 1
            k += 179
            if (r[0] == 1) k += 1
        }
        return intArrayOf(jy, 7 + div(k, 30), mod(k, 30) + 1)
    }
}
