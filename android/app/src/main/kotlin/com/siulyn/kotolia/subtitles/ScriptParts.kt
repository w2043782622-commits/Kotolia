package com.siulyn.kotolia.subtitles

import androidx.compose.animation.core.*
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Translate
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R
import kotlinx.coroutines.flow.first

/** Hold a line at reading height while others are filled in around it. Nothing moves if it is there already. */
internal suspend fun LazyListState.keepAt(index: Int) {
    val height = snapshotFlow { layoutInfo.viewportSize.height }.first { it > 0 }
    scrollToItem(index, -(height * .16f).toInt())
}

/** Bring a line to reading height. Neighbours glide, distant ones appear at once. */
internal suspend fun LazyListState.glideTo(index: Int) {
    val height = snapshotFlow { layoutInfo.viewportSize.height }.first { it > 0 }
    val anchor = (height * .16f).toInt()
    val item = layoutInfo.visibleItemsInfo.firstOrNull { it.index == index }
    if (item == null) scrollToItem(index, -anchor)
    else animateScrollBy((item.offset - anchor).toFloat(), tween(620, easing = CubicBezierEasing(.3f, 0f, .1f, 1f)))
}

/** Lines dissolve at both ends instead of being cut by an edge. */
internal fun Modifier.dissolve() = graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawWithContent {
    drawContent()
    drawRect(Brush.verticalGradient(0f to Color.Transparent, .05f to Color.Black, .82f to Color.Black, 1f to Color.Transparent),
        blendMode = BlendMode.DstIn)
}

/** Which language to read is one touch away, both in the script and on the picture. */
@Composable
internal fun LanguageSwitch(mode: String, setMode: (String) -> Unit, modifier: Modifier) {
    val modes = subtitleDisplayOptions().filterKeys { it != "hidden" }.toList()
        .sortedBy { listOf("bilingual", "translation", "original").indexOf(it.first) }
    val index = modes.indexOfFirst { it.first == mode }
    val at by animateFloatAsState(index.coerceAtLeast(0).toFloat(), spring(.78f, 420f), label = "Language")
    val shown by animateFloatAsState(if (index < 0) 0f else 1f, label = "Language shown")
    Box(modifier.height(40.dp).clip(CircleShape).background(Color.White.copy(.10f)).padding(3.dp)) {
        Canvas(Modifier.matchParentSize()) {
            val width = size.width / modes.size
            drawRoundRect(Color.White, Offset(width * at, 0f), Size(width, size.height), CornerRadius(size.height / 2), alpha = .94f * shown)
        }
        Row(Modifier.fillMaxSize().selectableGroup()) {
            modes.forEachIndexed { i, (name, label) ->
                val active = i == index
                Box(Modifier.weight(1f).fillMaxHeight().clickable(remember { MutableInteractionSource() }, null, role = Role.Tab) { setMode(name) }
                    .semantics { selected = active }, contentAlignment = Alignment.Center) {
                    Text(label, Modifier.padding(horizontal = 4.dp), color = if (active) Color(0xFF06182E) else Color.White.copy(.82f), maxLines = 1,
                        overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.labelLarge)
                }
            }
        }
    }
}

/** Subtitles in one language can become two. */
@Composable
internal fun TranslateOffer(enabled: Boolean, translate: () -> Unit) {
    Button(translate, Modifier.heightIn(min = 40.dp).testTag("subtitle.translate"), enabled, shape = CircleShape,
        colors = ButtonDefaults.buttonColors(Color.White.copy(.14f), Color.White), contentPadding = PaddingValues(start = 12.dp, end = 16.dp)) {
        Icon(Icons.Rounded.Translate, null, Modifier.size(18.dp))
        Spacer(Modifier.width(7.dp))
        Text(stringResource(R.string.translate), maxLines = 1)
    }
}

/** Bars that move while speech is being turned into text. */
@Composable
internal fun ListeningBars(modifier: Modifier = Modifier) {
    val beat = rememberInfiniteTransition(label = "Listening")
    val bars = List(4) { index ->
        beat.animateFloat(.25f, 1f, infiniteRepeatable(tween(420 + index * 130, easing = FastOutSlowInEasing), RepeatMode.Reverse), label = "Bar")
    }
    Canvas(modifier.size(20.dp, 16.dp)) {
        val width = size.width / 7
        bars.forEachIndexed { index, bar ->
            val height = size.height * bar.value
            drawRoundRect(Color(0xFFFF9A85), Offset(index * width * 2, (size.height - height) / 2), Size(width, height), CornerRadius(width / 2))
        }
    }
}

/** A film without a script yet. */
@Composable
internal fun EmptyScript(hint: String, again: Boolean, enabled: Boolean, create: () -> Unit, import: () -> Unit) {
    // Both buttons take their colours from the film: the brightest thing in the room, and a quiet pane of the same light.
    val room = MaterialTheme.colorScheme
    val paper = lerp(room.primary, Color.White, .68f)
    Column(Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 36.dp), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Text(hint, Modifier.padding(bottom = 8.dp), textAlign = TextAlign.Center, color = Color.White.copy(.86f), style = MaterialTheme.typography.titleLarge)
        Button(create, Modifier.heightIn(min = 52.dp).testTag("subtitle.create"), enabled, shape = CircleShape,
            colors = ButtonDefaults.buttonColors(paper, lerp(room.background, Color.Black, .3f)), contentPadding = PaddingValues(horizontal = 24.dp)) {
            Icon(Icons.Rounded.AutoAwesome, null, Modifier.size(20.dp))
            Spacer(Modifier.width(8.dp))
            Text(stringResource(if (again) R.string.retry_action else R.string.create_subtitles), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
        }
        Button(import, Modifier.heightIn(min = 48.dp), enabled, shape = CircleShape, contentPadding = PaddingValues(horizontal = 24.dp),
            colors = ButtonDefaults.buttonColors(room.primary.copy(.2f), paper)) {
            Text(stringResource(R.string.import_srt), style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
        }
    }
}
