package com.siulyn.kotolia.playback

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.sp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.shared.clock
import kotlin.math.roundToLong

/** Emit millisecond intervals without converting the source's entire range list on every frame. */
internal typealias PlaybackRanges = (span: (Long, Long) -> Unit) -> Unit

@Composable
@OptIn(ExperimentalMaterial3Api::class)
internal fun RowScope.PlaybackTimeline(
    position: Long, duration: Long, seekable: Boolean, durationVisible: Boolean,
    seek: (Long) -> Unit, sliding: (Boolean) -> Unit, buffered: PlaybackRanges, captions: PlaybackRanges,
    positionVisible: Boolean = true, tag: String = "player.timeline",
) {
    var dragging by remember { mutableStateOf<Float?>(null) }
    val elapsed = dragging?.let { (it.toDouble() * duration).roundToLong() } ?: position
    val digits = if (duration >= 3_600_000) 8 else 5
    if (positionVisible) Text(clock(elapsed).padStart(digits), color = Color.White, fontSize = 12.sp,
        fontFamily = FontFamily.Monospace, textAlign = TextAlign.End, maxLines = 1)
    if (seekable && duration > 0) {
        val positionLabel = stringResource(R.string.playback_position)
        Slider(
            dragging ?: (position.toFloat() / duration).coerceIn(0f, 1f),
            { sliding(true); dragging = it },
            Modifier.weight(1f).padding(horizontal = 8.dp).semantics { contentDescription = positionLabel }
                .testTag(tag),
            thumb = {
                Box(Modifier.size(16.dp).shadow(2.dp, CircleShape).background(Color.White, CircleShape))
            },
            track = {
                Canvas(Modifier.fillMaxWidth().height(6.dp).clip(CircleShape)) {
                    val width = size.width
                    val height = size.height
                    fun segments(ranges: PlaybackRanges) = Path().apply {
                        ranges { start, end ->
                            val left = width * start.coerceIn(0L, duration) / duration
                            val right = width * end.coerceIn(0L, duration) / duration
                            if (right > left) addRect(Rect(left, 0f, right, height))
                        }
                    }
                    val video = segments(buffered)
                    val subtitles = segments(captions)
                    drawRect(Color(0xFF444444))
                    drawPath(video, Color(0xFF777777))
                    drawPath(subtitles, Color(0xFFAAAAAA))
                    clipPath(video) { drawPath(subtitles, Color(0xFFDDDDDD)) }
                    drawRect(Color.White, size = Size(width * elapsed.coerceIn(0L, duration) / duration, size.height))
                }
            },
            onValueChangeFinished = {
                dragging?.let { seek((it.toDouble() * duration).roundToLong()) }
                dragging = null
                sliding(false)
            },
            colors = SliderDefaults.colors(
                thumbColor = Color.White, activeTrackColor = Color.White, inactiveTrackColor = Color.White.copy(.4f),
            ),
        )
        if (durationVisible) Text(clock(duration), Modifier.padding(end = 4.dp), color = Color.White, fontSize = 12.sp,
            fontFamily = FontFamily.Monospace, maxLines = 1)
    } else Spacer(Modifier.weight(1f))
    DisposableEffect(Unit) { onDispose { sliding(false) } }
}
