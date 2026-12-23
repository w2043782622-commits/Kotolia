package com.siulyn.kotolia.playback

import androidx.compose.animation.*
import androidx.compose.animation.core.spring
import androidx.compose.foundation.layout.*
import android.content.res.Configuration
import androidx.compose.ui.platform.LocalConfiguration
import com.siulyn.kotolia.shared.speedLabel
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.VolumeOff
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.siulyn.kotolia.R

@Composable
internal fun PlayerControls(
    session: PlaybackSession, options: PlayerOptions, status: String, playing: Boolean,
    hasSubtitles: Boolean, onBack: () -> Unit, onCaptions: () -> Unit,
    togglePlay: () -> Unit, seek: (Long) -> Unit, interact: () -> Unit, sliding: (Boolean) -> Unit,
) {
    CompositionLocalProvider(LocalContentColor provides Color.White) {
        BoxWithConstraints(Modifier.fillMaxSize().testTag("player.controls")) {
            val full = options.fullscreen
            val showSpeed = maxWidth >= 280.dp
            val showSkip = session.seekable && maxWidth >= 176.dp
            val small = maxWidth < 440.dp
            val canRotate = full && options.rotationAvailable && maxWidth >= 200.dp
            val roomForCaptions = maxWidth >= if (canRotate) 248.dp else 200.dp
            val roomForSound = maxWidth >= if (canRotate) 296.dp else 248.dp
            val captions = hasSubtitles && options.mode != "hidden"
            Row(Modifier.align(Alignment.TopEnd).padding(horizontal = 4.dp),
                verticalAlignment = Alignment.CenterVertically) {
                IconButton(
                    { if (full) onBack() else options.fullscreen = true; interact() },
                    Modifier.testTag("player.fullscreen"),
                ) {
                    if (full && !hasSubtitles) Icon(Icons.AutoMirrored.Rounded.ArrowBack, stringResource(R.string.back))
                    else Icon(if (full) Icons.Rounded.FullscreenExit else Icons.Rounded.Fullscreen,
                        stringResource(if (full) R.string.exit_full_screen else R.string.full_screen))
                }
                Text(if (full && !small) status else "", Modifier.weight(1f), maxLines = 1,
                    overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.labelMedium)
                if (roomForSound) IconButton({ options.muted = !options.muted; interact() }) {
                    Icon(if (options.muted) Icons.AutoMirrored.Rounded.VolumeOff else Icons.AutoMirrored.Rounded.VolumeUp,
                        stringResource(if (options.muted) R.string.unmute else R.string.mute))
                }
                if (roomForCaptions) IconButton({ onCaptions(); interact() }, Modifier.testTag("player.captions")) {
                    Icon(if (captions) Icons.Rounded.ClosedCaption else Icons.Rounded.ClosedCaptionDisabled,
                        stringResource(when {
                            !hasSubtitles -> R.string.create_subtitles
                            captions -> R.string.hide_subtitles
                            else -> R.string.show_subtitles
                        }))
                }
                if (canRotate) {
                    val landscape = LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE
                    IconButton({
                        options.direction = ScreenDirection.rotated(landscape)
                        interact()
                    }, Modifier.testTag("player.orientation"), enabled = !options.rotationLocked) {
                        Icon(Icons.Rounded.ScreenRotation, stringResource(R.string.rotate_screen))
                    }
                }
                if (canRotate) IconButton({
                    options.rotationLocked = !options.rotationLocked
                    interact()
                }, Modifier.testTag("player.rotationLock")) {
                    Icon(if (options.rotationLocked) Icons.Rounded.ScreenLockRotation else Icons.Rounded.LockOpen,
                        stringResource(if (options.rotationLocked) R.string.unlock_rotation else R.string.lock_rotation))
                }
                IconButton({ options.drawer = true; interact() }, Modifier.testTag("player.more")) {
                    Icon(Icons.Rounded.MoreHoriz, stringResource(R.string.player_options))
                }
            }
            if (small && full && status.isNotEmpty()) Text(
                status, Modifier.align(Alignment.TopStart).padding(start = 12.dp, top = 48.dp, end = 12.dp),
                style = MaterialTheme.typography.labelMedium, maxLines = 1, overflow = TextOverflow.Ellipsis,
            )
            val playSize = if (maxHeight >= 160.dp) 56.dp else 48.dp
            val transportColors = IconButtonDefaults.filledIconButtonColors(Color.Black.copy(.42f), Color.White)
            Row(
                Modifier.align(Alignment.Center),
                horizontalArrangement = Arrangement.spacedBy(22.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                if (showSkip) FilledIconButton({ seek(session.position - 10000) }, colors = transportColors) {
                    Icon(Icons.Rounded.Replay10, stringResource(R.string.back_10_seconds))
                }
                FilledIconButton(
                    togglePlay, Modifier.size(playSize).testTag("player.play"),
                    colors = transportColors,
                ) {
                    AnimatedContent(playing, transitionSpec = {
                        (scaleIn(spring(.6f, 700f), .4f) + fadeIn()).togetherWith(scaleOut(targetScale = .4f) + fadeOut())
                    }, label = "Play") { on ->
                        Icon(if (on) Icons.Rounded.Pause else Icons.Rounded.PlayArrow,
                            stringResource(if (on) R.string.pause else R.string.play), Modifier.size(30.dp))
                    }
                }
                if (showSkip) FilledIconButton({ seek(session.position + 10000) }, colors = transportColors) {
                    Icon(Icons.Rounded.Forward10, stringResource(R.string.forward_10_seconds))
                }
            }
            Row(
                Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(horizontal = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                PlaybackTimeline(
                    position = session.position, duration = session.player.duration.coerceAtLeast(0L),
                    seekable = session.seekable, durationVisible = true,
                    seek = seek, sliding = sliding,
                    buffered = { span ->
                        span(if (session.online) session.position else 0L, session.bufferedEnd)
                        session.downloaded.forEach { span(it.optLong("start"), it.optLong("end")) }
                    },
                    captions = { span ->
                        session.captionRanges.forEach { span(it.optLong("start"), it.optLong("end")) }
                    },
                )
                if (showSpeed) {
                    QuickPlaybackSpeed(options.speed) {
                        val speeds = listOf(.75f, 1f, 1.25f, 1.5f, 2f)
                        options.speed = speeds[(speeds.indexOf(options.speed) + 1) % speeds.size]
                        interact()
                    }
                }
            }
        }
    }
}

@Composable
internal fun QuickPlaybackSpeed(rate: Float, cycle: () -> Unit) {
    val label = stringResource(R.string.playback_speed)
    TextButton(onClick = cycle, contentPadding = PaddingValues(horizontal = 3.dp),
        modifier = Modifier.widthIn(min = 48.dp).semantics { contentDescription = label }) {
        Text(speedLabel(rate), color = Color.White, maxLines = 1)
    }
}
