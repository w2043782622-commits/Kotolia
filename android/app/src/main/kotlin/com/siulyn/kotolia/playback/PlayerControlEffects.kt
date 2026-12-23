package com.siulyn.kotolia.playback

import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalAccessibilityManager
import androidx.media3.common.Player
import kotlinx.coroutines.delay

/** Keep the listener scoped to the player and the hide timer scoped to the last interaction. */
@Composable
internal fun PlayerControlEffects(
    player: Player, visible: Boolean, playing: Boolean, interaction: Int, sliding: Boolean,
    onPlayback: (Boolean) -> Unit, onHide: () -> Unit,
) {
    val playbackChanged by rememberUpdatedState(onPlayback)
    val hide by rememberUpdatedState(onHide)
    DisposableEffect(player) {
        val listener = object : Player.Listener {
            override fun onEvents(player: Player, events: Player.Events) {
                playbackChanged(player.playWhenReady && player.playbackState != Player.STATE_ENDED)
            }
        }
        player.addListener(listener)
        onDispose { player.removeListener(listener) }
    }
    val accessibility = LocalAccessibilityManager.current
    LaunchedEffect(visible, playing, interaction, sliding, accessibility) {
        if (visible && playing && !sliding) {
            delay(accessibility?.calculateRecommendedTimeoutMillis(3200L, true, true, true) ?: 3200L)
            hide()
        }
    }
}
