package com.siulyn.kotolia.shared

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R

internal fun parsePlaybackSpeed(text: String): Float? {
    val raw = text.trim().replace(',', '.')
    if (raw.any { it !in '0'..'9' && it != '.' }) return null
    return raw.toDoubleOrNull()?.takeIf { it in 0.1..30.0 }?.toFloat()
}

internal fun speedLabel(rate: Float) = rate.toString().removeSuffix(".0") + "×"

@Composable
internal fun SpeedDialog(
    speed: Float, hold: Boolean = false, close: () -> Unit, choose: (Float) -> Unit,
) {
    val title = if (hold) stringResource(R.string.long_press_speed) else stringResource(R.string.playback_speed)
    val presets = listOf(.5f, .75f, 1f, 1.25f, 1.5f, 2f, 2.5f, 3f, 4f, 5f, 6f, 7f, 8f)
    var input by rememberSaveable { mutableStateOf("") }
    val parsed = parsePlaybackSpeed(input)
    fun select(rate: Float) { choose(rate); close() }
    SoftAlert(
        onDismissRequest = close,
        title = { Text(title) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                val columns = if (hold) 3 else 4
                for (row in presets.filter { !hold || it >= 1.5f }.chunked(columns)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        for (rate in row) {
                            val colors = if (rate == speed) ButtonDefaults.buttonColors()
                                else ButtonDefaults.filledTonalButtonColors()
                            FilledTonalButton({ select(rate) }, Modifier.weight(1f), colors = colors,
                                contentPadding = PaddingValues(0.dp)) { Text(speedLabel(rate)) }
                        }
                        repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
                    }
                }
                SoftField(input, { input = it }, singleLine = true,
                    label = { Text(stringResource(R.string.custom)) }, placeholder = { Text(stringResource(R.string.e_g_12_5)) }, suffix = { Text("×") },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    isError = input.isNotEmpty() && parsed == null,
                    supportingText = { Text(stringResource(R.string.speed_range_hint)) })
            }
        },
        confirmButton = { TextButton({ parsed?.let { select(it) } }, enabled = parsed != null) { Text(stringResource(R.string.ok)) } },
        dismissButton = { TextButton(close) { Text(stringResource(R.string.cancel)) } },
    )
}
