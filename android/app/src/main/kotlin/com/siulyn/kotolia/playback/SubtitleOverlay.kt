package com.siulyn.kotolia.playback

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import com.siulyn.kotolia.R
import com.siulyn.kotolia.shared.Motion
import com.siulyn.kotolia.shared.PopMenu
import com.siulyn.kotolia.shared.PopMenuItem

@Composable
internal fun SubtitleOverlay(options: PlayerOptions, captions: List<CaptionPart>, controls: Boolean, status: Boolean) {
    val adjusting = options.adjusting
    if (!adjusting && captions.isEmpty()) return
    val lines = captions.ifEmpty { listOf(CaptionPart(stringResource(R.string.caption_preview), false)) }
    val top = if (controls && status) 72.dp else if (adjusting || controls) 48.dp else 8.dp
    val bottom by animateDpAsState(if (controls) 48.dp else 8.dp, tween(Motion.Emphasis), label = "Caption lift")
    BoxWithConstraints(Modifier.fillMaxSize().padding(start = 8.dp, top = top, end = 8.dp, bottom = bottom)) {
        if (maxWidth <= 0.dp || maxHeight <= 0.dp) return@BoxWithConstraints
        val viewport = constraints
        val density = LocalDensity.current
        val measurer = rememberTextMeasurer()
        val insetX = if (adjusting) 42.dp else 0.dp
        val insetY = if (adjusting) 8.dp else 0.dp
        val horizontal = with(density) { (insetX * 2 + 12.dp).roundToPx() }
        val vertical = with(density) { (insetY * 2 + 8.dp).roundToPx() }
        val minimumWidth = (if (adjusting) 232.dp else 166.dp) / maxWidth
        val width = options.box.constrained(minimumWidth, 0f).width
        val textWidth = (viewport.maxWidth * width).toInt() - horizontal
        val minBoxPx = with(density) {
            val preferred = if (adjusting) 144.dp else 84.dp
            preferred.roundToPx().coerceAtMost(viewport.maxHeight)
        }
        val minimumSize = with(density) {
            minOf(11.sp.toPx(), ((minBoxPx - vertical) / lines.size / 1.35f).coerceAtLeast(1f)).toSp()
        }
        val style = TextStyle(color = Color.White, textAlign = TextAlign.Center, lineHeight = 1.25.em,
            fontWeight = FontWeight.SemiBold, shadow = Shadow(Color.Black.copy(.7f), Offset(0f, 1f), 6f))
        val heights = remember(lines, textWidth, minimumSize, measurer) {
            val textStyle = style.copy(fontSize = minimumSize)
            val limits = Constraints(maxWidth = (textWidth - 2).coerceAtLeast(1))
            lines.map { measurer.measure(it.text, textStyle, constraints = limits).size.height }
        }
        // During adjustment, keep geometry independent of changing dialogue and the opposite grip fixed.
        val minHeightPx = if (adjusting) minBoxPx else maxOf(minBoxPx, heights.sum() + vertical)
        val minimumHeight = minHeightPx.toFloat() / viewport.maxHeight
        fun bounds() = options.box.constrained(minimumWidth, minimumHeight)
        val box = bounds()
        val border = if (adjusting)
            Modifier.background(Color.Black.copy(.27f)).border(2.dp, Color.White, RoundedCornerShape(8.dp))
        else Modifier
        Box(
            Modifier.offset(maxWidth * box.x, maxHeight * box.y)
                .size(maxWidth * box.width, maxHeight * box.height).then(border).testTag("subtitle.box"),
            contentAlignment = Alignment.BottomCenter,
        ) {
            val available = (viewport.maxHeight * box.height).toInt() - vertical
            val lineHeight = with(density) { (minimumSize.toPx() * 1.3f).toInt() + 1 }
            val budgets = captionBudgets(heights, available, lineHeight)
            // Replace text immediately. Never crossfade two different spoken lines.
            val reveal = remember(lines, adjusting) { Animatable(if (adjusting) 1f else 0f) }
            LaunchedEffect(reveal) {
                if (!adjusting) reveal.animateTo(1f, tween(Motion.Press, easing = Motion.Settle))
            }
            Column(
                Modifier.padding(horizontal = insetX, vertical = insetY)
                    .graphicsLayer {
                        alpha = .82f + .18f * reveal.value
                        translationY = 2.dp.toPx() * (1f - reveal.value)
                    }
                    .background(Color.Black.copy(.56f), RoundedCornerShape(12.dp))
                    .padding(horizontal = 6.dp, vertical = 3.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                lines.forEachIndexed { index, line ->
                    BasicText(
                        line.text, Modifier.heightIn(max = with(density) { budgets[index].toDp() }),
                        style = if (line.original) style.copy(Color.White.copy(.84f), fontWeight = FontWeight.Normal) else style,
                        autoSize = TextAutoSize.StepBased(minFontSize = minimumSize, maxFontSize = (if (line.original) maxOf(options.font * .8f, minimumSize.value) else options.font.toFloat()).sp),
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            if (adjusting) {
                Box(
                    Modifier.matchParentSize().testTag("subtitle.move").pointerInput(viewport) {
                        detectDragGestures(onDragEnd = options::saveBox, onDragCancel = options::saveBox) { change, d ->
                            change.consume()
                            options.box = bounds().moved(d.x / viewport.maxWidth, d.y / viewport.maxHeight)
                                .constrained(minimumWidth, minimumHeight)
                        }
                    },
                ) {
                    Icon(Icons.Rounded.OpenWith, stringResource(R.string.move_box),
                        Modifier.padding(6.dp).background(Color.Black.copy(.7f), CircleShape).padding(5.dp),
                        tint = Color.White)
                }
                Box(
                    Modifier.align(Alignment.BottomEnd).size(48.dp).testTag("subtitle.resize")
                        .pointerInput(viewport) {
                            detectDragGestures(onDragEnd = options::saveBox, onDragCancel = options::saveBox) { change, d ->
                                change.consume()
                                options.box = bounds().resized(d.x / viewport.maxWidth, d.y / viewport.maxHeight)
                                    .constrained(minimumWidth, minimumHeight)
                            }
                        },
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(Icons.Rounded.OpenInFull, stringResource(R.string.resize_box),
                        Modifier.background(Color.White, CircleShape).padding(6.dp).rotate(90f), tint = Color.Black)
                }
            }
        }
    }
    if (adjusting) AdjustSubtitleControls(options)
}

@Composable
private fun AdjustSubtitleControls(options: PlayerOptions) {
    var expanded by remember { mutableStateOf(false) }
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        Row(Modifier.background(Color.Black.copy(.82f), RoundedCornerShape(24.dp)),
            verticalAlignment = Alignment.CenterVertically) {
            IconButton({ options.box = SubtitleBox(); options.saveBox() }, Modifier.testTag("subtitle.reset")) {
                Icon(Icons.Rounded.Refresh, stringResource(R.string.reset), tint = Color.White)
            }
            Box {
                IconButton({ expanded = true }, Modifier.testTag("subtitle.nudge")) {
                    Icon(Icons.Rounded.Tune, stringResource(R.string.adjust_box_steps), tint = Color.White)
                }
                PopMenu(expanded, { expanded = false }) {
                    val box = options.box
                    for ((label, next) in listOf(
                        R.string.move_up to box.moved(0f, -.05f), R.string.move_down to box.moved(0f, .05f),
                        R.string.move_left to box.moved(-.05f, 0f), R.string.move_right to box.moved(.05f, 0f),
                        R.string.wider to box.resized(.05f, 0f), R.string.narrower to box.resized(-.05f, 0f),
                        R.string.taller to box.resized(0f, .05f), R.string.shorter to box.resized(0f, -.05f),
                    )) PopMenuItem(
                        text = { Text(stringResource(label)) },
                        onClick = { options.box = next.constrained(0f, 0f); options.saveBox() },
                    )
                }
            }
            TextButton(options::lockBox, Modifier.testTag("subtitle.lock")) {
                Icon(Icons.Rounded.Lock, null, tint = Color.White)
                Spacer(Modifier.width(6.dp))
                Text(stringResource(R.string.lock_subtitle_box), color = Color.White, maxLines = 1)
            }
        }
    }
}
