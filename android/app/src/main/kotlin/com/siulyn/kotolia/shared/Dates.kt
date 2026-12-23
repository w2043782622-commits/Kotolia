package com.siulyn.kotolia.shared

import android.icu.text.RelativeDateTimeFormatter
import android.icu.text.RelativeDateTimeFormatter.AbsoluteUnit
import android.icu.text.RelativeDateTimeFormatter.Direction
import android.icu.util.Calendar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import java.util.Date
import java.util.Locale

/** Days since the epoch in the user's own time zone. */
internal fun localDay(seconds: Long): Int =
    Calendar.getInstance().apply { timeInMillis = seconds * 1000 }.get(Calendar.JULIAN_DAY)

private fun dayName(seconds: Long, locale: Locale): String {
    val now = System.currentTimeMillis() / 1000
    val relative = RelativeDateTimeFormatter.getInstance(locale)
    return when (localDay(now) - localDay(seconds)) {
        0 -> relative.format(Direction.THIS, AbsoluteUnit.DAY)
        1 -> relative.format(Direction.LAST, AbsoluteUnit.DAY)
        else -> {
            val year = { time: Long -> Calendar.getInstance().apply { timeInMillis = time * 1000 }.get(Calendar.YEAR) }
            val skeleton = if (year(now) == year(seconds)) "MMMMdEEEE" else "yMMMMd"
            android.icu.text.DateFormat.getInstanceForSkeleton(skeleton, locale).format(Date(seconds * 1000))
        }
    }.replaceFirstChar { it.titlecase(locale) }
}

@Composable
internal fun dayLabel(seconds: Long): String {
    val locale = LocalConfiguration.current.locales[0]
    return remember(localDay(seconds), localDay(System.currentTimeMillis() / 1000), locale) { dayName(seconds, locale) }
}

/** The time of day, in the 12 or 24 hour form chosen on the phone. */
@Composable
internal fun timeOfDay(seconds: Long): String {
    val context = LocalContext.current
    return remember(seconds, context) { android.text.format.DateFormat.getTimeFormat(context).format(Date(seconds * 1000)) }
}
