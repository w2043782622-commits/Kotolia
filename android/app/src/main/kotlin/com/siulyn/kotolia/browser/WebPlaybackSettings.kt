package com.siulyn.kotolia.browser

import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.playback.PlaybackPanel
import com.siulyn.kotolia.playback.PlaybackPreferences
import com.siulyn.kotolia.playback.SettingLine
import com.siulyn.kotolia.playback.SettingMenu
import com.siulyn.kotolia.shared.Group
import org.json.JSONObject

@Composable
internal fun WebPlaybackSettings(settings: JSONObject, change: (String, Number) -> Unit) {
    val close = { change("close", 0) }
    var speed by remember { mutableFloatStateOf(settings.optDouble("speed", 1.0).toFloat()) }
    var hold by remember { mutableFloatStateOf(settings.optDouble("hold", 3.0).toFloat()) }
    var zoom by remember { mutableIntStateOf(settings.optInt("zoom", 100).coerceIn(50, 250)) }
    var fit by remember { mutableIntStateOf(settings.optInt("fit").coerceIn(0, 4)) }
    var track by remember { mutableIntStateOf(settings.optInt("track", -1)) }
    val active = settings.optBoolean("active")
    val tracks = remember(settings) {
        val list = settings.optJSONArray("tracks")
        List(minOf(64, list?.length() ?: 0)) { list!!.optString(it).take(120) }
    }
    PlaybackPanel(close = close) {
        PlaybackPreferences(speed, hold, fit, zoom, maxZoom = 250) { key, value ->
            when (key) {
                "speed" -> speed = value.toFloat()
                "hold" -> hold = value.toFloat()
                "fit" -> fit = value.toInt()
                "zoom" -> zoom = value.toInt()
            }
            change(key, value)
        }
        if (tracks.isNotEmpty() || settings.optBoolean("generate")) Group {
            if (tracks.isNotEmpty() && !active) {
                SettingMenu(Icons.Rounded.ClosedCaption, stringResource(R.string.web_subtitles),
                    listOf(stringResource(R.string.off)) + tracks, track + 1) {
                    track = it - 1
                    change("track", track)
                }
            }
            if (settings.optBoolean("generate")) {
                SettingLine(if (active) Icons.Rounded.StopCircle else Icons.Rounded.Subtitles,
                    stringResource(if (active) R.string.stop else R.string.web_generate),
                    hint = if (tracks.isEmpty() && !active) stringResource(R.string.no_web_tracks) else null) {
                    change(if (active) "stop" else "generate", 0)
                }
            }
        }
        if (settings.optBoolean("save")) {
            val saved = settings.optBoolean("saved")
            FilledTonalButton({ change("save", 0) }, enabled = !saved,
                modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp).heightIn(min = 48.dp)) {
                Icon(if (saved) Icons.Rounded.Check else Icons.Rounded.LibraryAdd, null, Modifier.size(20.dp))
                Spacer(Modifier.width(8.dp))
                Text(stringResource(if (saved) R.string.saved_to_library else R.string.save_media))
            }
        }
    }
}
