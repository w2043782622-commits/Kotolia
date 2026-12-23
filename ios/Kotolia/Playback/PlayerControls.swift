import AVKit
import SwiftUI

/// Commands shared by the buttons, the picture gestures and accessibility actions.
struct PlayerActions {
  /// Moves by milliseconds and does nothing without a seekable timeline.
  let jump: (Int) -> Void
  let togglePlay: () -> Void
  let seek: (Int) -> Void
  let back: () -> Void
  let requestCaptions: () -> Void
}

/// Everything that fades in over the picture. PlayerSurface decides when it is visible.
struct PlayerControls: View {
  @EnvironmentObject private var store: LibraryStore
  @ObservedObject var fast: HLSFastPlayback
  @ObservedObject var orientation: PlaybackOrientation
  let time: Int
  let duration: Int
  /// Zero while the stream has no seekable timeline.
  let length: Int
  let hasLines: Bool
  let hasSubtitles: Bool
  let divided: Bool
  /// From the middle of the safe area to the middle of the picture.
  let shift: CGFloat
  @Binding var options: PlaybackOptions
  @Binding var fullscreen: Bool
  @Binding var state: PlayerControlState
  @Binding var drag: Double?
  let actions: PlayerActions

  private var player: AVPlayer { fast.player }
  private var muted: Bool { options.muted }
  private var mode: String { options.mode }

  var body: some View {
    GeometryReader { frame in
      // A compact phone has room for a single row of buttons above the text.
      let size = frame.size
      let inline = size.height < 280
      VStack(spacing: 0) {
        tools(inline: inline, width: size.width)
        if fullscreen, let download = store.playbackDownload {
          PlaybackResourceStatus(download: download)
            .frame(maxWidth: 360).padding(.horizontal, 12).padding(.vertical, 4)
            .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 8).tint(.white)
        } else if fullscreen && store.captionActive {
          CaptionProgressView(compact: true)
            .padding(.horizontal, 12).padding(.vertical, 4)
            .background(.black.opacity(0.72), in: Capsule())
            .padding(.horizontal, 8).allowsHitTesting(false)
        }
        Spacer(minLength: 0)
        if !inline {
          transport.offset(x: shift)
          Spacer(minLength: 0)
          if hasLines && mode != "hidden" {
            Color.clear.frame(maxHeight: 56).allowsHitTesting(false)
          }
        }
        if length > 0 {
          PlayerTimeline(player: player, time: time, duration: duration, options: $options, state: $state,
                         drag: $drag, seek: actions.seek)
        }
      }
      .padding(.top, 8).padding(.bottom, 4)
      .groupedGlass()
    }
  }

  private func icon(_ label: String, _ name: String, size: CGFloat = 18, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: name).font(.system(size: size, weight: .medium)).frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }.accessibilityLabel(label)
  }

  private func tools(inline: Bool, width: CGFloat) -> some View {
    HStack(spacing: 4) {
      HStack(spacing: 0) {
        icon(muted ? AppLanguage.text("Unmute") : AppLanguage.text("Mute"), muted ? "speaker.slash.fill" : "speaker.wave.2.fill") {
          options.muted.toggle()
          player.isMuted = muted
          fast.queue?.isMuted = muted
          state.revision += 1
        }
        let enabled = hasSubtitles && mode != "hidden"
        let label = enabled ? AppLanguage.text("Hide subtitles") : AppLanguage.text("Show subtitles")
        icon(hasSubtitles ? label : AppLanguage.text("Create subtitles"),
             enabled ? "captions.bubble.fill" : "captions.bubble") {
          if hasSubtitles { options.mode = enabled ? "hidden" : options.lastMode }
          else { actions.requestCaptions() }
          state.revision += 1
        }.accessibilityIdentifier("player.captions")
      }.padding(.horizontal, 4).playbackGlass()
      Spacer(minLength: 0)
      if inline {
        let showSkip = length > 0 && width >= (fullscreen ? 454 : 366)
        HStack(spacing: 0) {
          if showSkip {
            icon(AppLanguage.text("Back 10 seconds"), "gobackward.10") { actions.jump(-10000) }
          }
          playButton(diameter: 44)
          if showSkip {
            icon(AppLanguage.text("Forward 10 seconds"), "goforward.10") { actions.jump(10000) }
          }
        }.playbackGlass()
        Spacer(minLength: 0)
      }
      HStack(spacing: 0) {
        if fullscreen {
          icon(AppLanguage.text("Rotate screen"), "rotate.right") {
            orientation.rotate {
              store.note = AppLanguage.text("Rotation is managed by the system in this window.")
            }
            state.revision += 1
          }
          .accessibilityIdentifier("player.orientation")
          .accessibilityValue(orientation.direction.title)
          .disabled(orientation.locked)
          icon(orientation.locked ? AppLanguage.text("Unlock rotation") : AppLanguage.text("Lock rotation"),
               orientation.locked ? "lock.rotation" : "lock.open") {
            if !orientation.toggleLock() { store.note = AppLanguage.text("Rotation is managed by the system in this window.") }
            state.revision += 1
          }.accessibilityIdentifier("player.lockRotation")
        }
        let exit = fullscreen && !hasSubtitles
        let label = fullscreen ? AppLanguage.text("Exit full screen") : AppLanguage.text("Full screen")
        let symbol = fullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
        // Half folded, no single picture could fill the screen.
        if !divided {
          icon(exit ? AppLanguage.text("Back") : label, exit ? "chevron.backward" : symbol) {
            if fullscreen { actions.back() } else { fullscreen = true }
            state.revision += 1
          }.accessibilityIdentifier("player.fullscreen")
        }
        icon(AppLanguage.text("Playback settings"), "ellipsis") {
          options.drawer = true
          state.revision += 1
        }.accessibilityIdentifier("player.more")
      }.padding(.horizontal, 5).playbackGlass()
    }.padding(.horizontal, 12)
  }

  private func playButton(diameter: CGFloat) -> some View {
    Button(action: actions.togglePlay) {
      Image(systemName: state.playing ? "pause.fill" : "play.fill")
        .font(.system(size: diameter < 50 ? 18 : 24, weight: .semibold))
        .frame(width: diameter, height: diameter).contentShape(Circle())
    }
    .accessibilityLabel(state.playing ? AppLanguage.text("Pause") : AppLanguage.text("Play"))
    .accessibilityIdentifier("player.playPause")
    .accessibilityActions {
      if length > 0 {
        Button("Back 10 seconds") { actions.jump(-10000) }
        Button("Forward 10 seconds") { actions.jump(10000) }
      }
    }
  }

  private var transport: some View {
    HStack(spacing: 20) {
      if length > 0 {
        icon(AppLanguage.text("Back 10 seconds"), "gobackward.10", size: 21) { actions.jump(-10000) }
          .playbackGlass(interactive: true)
      }
      playButton(diameter: 56).playbackGlass(interactive: true)
      if length > 0 {
        icon(AppLanguage.text("Forward 10 seconds"), "goforward.10", size: 21) { actions.jump(10000) }
          .playbackGlass(interactive: true)
      }
    }
  }
}

extension View {
  @ViewBuilder func playbackGlass(interactive: Bool = false) -> some View {
    if #available(iOS 26, *) {
      glassEffect(interactive ? .clear.interactive() : .clear, in: Capsule())
    } else {
      background(.ultraThinMaterial, in: Capsule()).environment(\.colorScheme, .dark)
    }
  }

  @ViewBuilder func groupedGlass() -> some View {
    if #available(iOS 26, *) {
      GlassEffectContainer(spacing: 4) { self }
    } else {
      self
    }
  }
}
