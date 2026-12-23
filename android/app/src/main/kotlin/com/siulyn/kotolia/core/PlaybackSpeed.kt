package com.siulyn.kotolia.core

internal fun parsePlaybackSpeed(text: String): Float? {
    val raw = text.trim().replace(',', '.')
    if (raw.any { it !in '0'..'9' && it != '.' }) return null
    return raw.toDoubleOrNull()?.takeIf { it in 0.1..30.0 }?.toFloat()
}
