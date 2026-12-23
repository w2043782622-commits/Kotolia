package com.siulyn.kotolia.playback

import android.net.Uri
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.DefaultLoadControl
import com.siulyn.kotolia.app.LibraryStore
import com.siulyn.kotolia.core.RowData
import com.siulyn.kotolia.core.list
import com.siulyn.kotolia.core.s
import com.siulyn.kotolia.diagnostics.Diagnostics
import com.siulyn.kotolia.library.adjacentEpisode
import com.siulyn.kotolia.library.openMedia
import java.io.File
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive

internal class PlaybackSession(val player: Player, positionState: MutableLongState, val online: Boolean) {
    var loopback = false
    var captionRanges by mutableStateOf(emptyList<RowData>())
    var downloaded by mutableStateOf(emptyList<RowData>())
    var bufferedEnd by mutableLongStateOf(0L)
    var position by positionState
    var failed by mutableStateOf(false)
    var live by mutableStateOf(false)
    var seekable by mutableStateOf(false)
}

// Keep headroom for a resident WebView, the decoder and a retiring player during source changes.
internal fun playbackBufferBytes(heapBytes: Long): Int =
    (heapBytes / 16).coerceIn(8L shl 20, 24L shl 20).toInt()

@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
private fun playbackBuffer() = DefaultLoadControl.Builder()
    .setBufferDurationsMs(8000, 24000, 1000, 2000)
    .setTargetBufferBytes(playbackBufferBytes(Runtime.getRuntime().maxMemory()))
    .setPrioritizeTimeOverSizeThresholds(false)
    .build()

@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
@Composable
internal fun rememberPlaybackSession(store: LibraryStore, media: RowData): PlaybackSession {
    val context = LocalContext.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val id = media.s("id")
    val online = media.s("kind") == "online_stream"
    val uri = remember(media) {
        when {
            online -> Uri.parse(media.s("preview").ifEmpty { media.s("url") })
            media.s("reference").isNotEmpty() -> Uri.parse(media.s("reference"))
            else -> Uri.fromFile(File(store.root, media.s("path")))
        }
    }
    val position = rememberSaveable { mutableLongStateOf(media.optLong("position")) }
    var resume by rememberSaveable { mutableStateOf(true) }
    val session = remember(uri) {
        PlaybackSession(ExoPlayer.Builder(context).setLoadControl(playbackBuffer()).build(), position, online)
    }
    session.loopback = online && uri.host == "127.0.0.1" && media.s("preview").isNotEmpty()
    session.captionRanges = remember(store.studio) { store.studio.list("captionRanges") }
    session.downloaded = store.saving?.takeIf { it.source == media.s("url") }?.downloaded.orEmpty()
    val player = session.player
    DisposableEffect(player, lifecycle) {
        fun savePosition() {
            val duration = player.duration.coerceAtLeast(0)
            val now = player.currentPosition.coerceAtLeast(0)
            val pos = if (duration - now < 1000 || player.isCurrentMediaItemLive) 0L else now
            store.change("position", "id" to id, "duration" to duration, "position" to pos)
        }
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_PAUSE -> {
                    resume = player.playWhenReady && player.playbackState != Player.STATE_ENDED
                    player.pause()
                    savePosition()
                }
                Lifecycle.Event.ON_RESUME -> if (resume) player.play()
                else -> Unit
            }
        }
        Diagnostics.event(if (online) "player.open_remote" else "player.open_local")
        player.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(playbackState: Int) {
                if (playbackState == Player.STATE_READY) Diagnostics.event("player.ready")
                if (playbackState == Player.STATE_ENDED && player.playWhenReady && !session.failed &&
                    !player.isCurrentMediaItemLive && store.id == id &&
                    lifecycle.currentState == Lifecycle.State.RESUMED && store.prefs.getBoolean("autoPlayNext", true)) {
                    adjacentEpisode(store.media, media)?.let { store.openMedia(it) }
                }
            }

            override fun onPlayerError(error: PlaybackException) {
                Diagnostics.event("player.failed", error.errorCode)
                session.failed = true
            }

            override fun onEvents(player: Player, events: Player.Events) {
                session.live = player.isCurrentMediaItemLive
                session.seekable = player.isCurrentMediaItemSeekable && player.duration > 0
            }
        })
        val item = MediaItem.fromUri(uri)
        if (store.streamCache?.live == true || store.webLive) player.setMediaItem(item)
        else player.setMediaItem(item, session.position)
        player.prepare()
        lifecycle.addObserver(observer)
        onDispose {
            savePosition()
            lifecycle.removeObserver(observer)
            Diagnostics.event("player.close")
            player.release()
        }
    }
    LaunchedEffect(player) {
        while (isActive) {
            session.position = player.currentPosition.coerceAtLeast(0)
            session.bufferedEnd = if (online) player.bufferedPosition else player.duration
            if (online) {
                val end = player.bufferedPosition
                val low = end - session.position < 4000 * player.playbackParameters.speed &&
                    (player.duration <= 0 || end < player.duration - 150)
                store.playbackTraffic.update(player.playWhenReady && player.playbackState == Player.STATE_BUFFERING ||
                    player.isPlaying && low, feedingPlayer = media.s("preview").isNotEmpty())
            }
            if (player.isPlaying) store.recordPlayback(id)
            if (store.webLive) {
                store.playbackPosition(id, session.position, 0L)
                store.followPlayback(id, player.isPlaying)
            } else if (!player.isCurrentMediaItemLive) {
                store.playbackPosition(id, session.position, player.duration)
                if (!player.isCurrentMediaItemDynamic) store.followPlayback(id, player.isPlaying)
            }
            delay(130)
        }
    }
    return session
}
