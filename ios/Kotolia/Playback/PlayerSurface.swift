import AVKit
import SwiftUI

struct PlayerSurface: View {
  @ObservedObject var fast: HLSFastPlayback
  private var player: AVPlayer { fast.player }
  let time: Int
  let duration: Int
  let captions: [CaptionLine]
  let seekable: Bool
  let divided: Bool
  let bleed: PictureBleed
  @Binding var options: PlaybackOptions
  @Binding var fullscreen: Bool
  @ObservedObject var orientation: PlaybackOrientation
  @EnvironmentObject private var store: LibraryStore
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
  let seek: (Int) -> Void
  let hasSubtitles: Bool
  let back: () -> Void
  let requestCaptions: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @State private var state = PlayerControlState()
  @State private var firstFrame = false
  @AppStorage(.swipeToSeek) private var swipe: Bool
  @State private var preview: SeekPreview?
  @AppStorage(.holdSpeed) private var storedHoldSpeed: Double
  private var holdSpeed: Double {
    PlaybackSpeed.hold(storedHoldSpeed)
  }
  @State private var held = false
  @State private var volume: Float = 1
  @State private var adjustment: String?
  @State private var pinching = false
  private var accelerating: Bool { held && state.playing }
  @State private var drag: Double?
  private var fit: Int { options.fit }
  private var speed: Double { options.speed }
  private var mode: String { options.mode }
  private var length: Int { seekable ? duration : 0 }
  private var visible: Bool { state.controls && !pinching && !accelerating && preview == nil && !options.adjustingBox && !options.drawer }
  private var autoHide: Bool { !voiceOver && visible && state.playing && drag == nil }
  private var gravity: AVLayerVideoGravity {
    fit == 0 ? .resizeAspect : fit == 1 ? .resizeAspectFill : .resize
  }

  private func jump(_ offset: Int) {
    guard length > 0 else { return }
    seek(min(duration, max(0, time + offset)))
    state.revision += 1
  }

  private func togglePlay() {
    if state.playing { fast.pause() }
    else {
      if duration > 0 && time >= duration - 100 { seek(0) }
      fast.play(speed, store: store)
    }
    state.revision += 1
  }

  private var picture: some View {
    GeometryReader { box in
      let bounds = CGRect(origin: .zero, size: box.size)
      let frame = fit < 3 ? bounds : AVMakeRect(
        aspectRatio: fit == 3 ? CGSize(width: 16, height: 9) : CGSize(width: 4, height: 3),
        insideRect: bounds)
      ZStack {
        Picture(player: player, gravity: gravity, onReady: { firstFrame = true })
        // Fast clips lie over the stream, so neither switch can show an empty layer.
        if let clips = fast.queue ?? fast.staged {
          Picture(player: clips, gravity: gravity, onReady: { fast.pictureReady = true })
            .id(ObjectIdentifier(clips)).opacity(fast.queue == nil ? 0 : 1)
        }
      }
        .frame(width: frame.width, height: frame.height)
        .scaleEffect(options.zoom)
        .offset(fullscreen ? options.pan : .zero)
        .onChange(of: box.size) { _ in options.pan = .zero }
        .onChange(of: fit) { _ in options.pan = .zero }
        .position(x: frame.midX, y: frame.midY)
    }.allowsHitTesting(false)
  }

  private var pictureAspect: CGFloat {
    if fit == 3 { return 16 / 9 }
    if fit == 4 { return 4 / 3 }
    guard fit == 0, let size = player.currentItem?.presentationSize, size.height > 0 else { return 0 }
    return size.width / size.height
  }

  private var gestures: some View {
    PlayerGestures(time: time, duration: length, swipe: swipe, voiceOver: voiceOver,
                   fullscreen: fullscreen, aspect: pictureAspect, pinching: pinching, zoom: options.zoom,
                   offset: $options.pan, preview: $preview, held: $held, volume: $volume, adjustment: $adjustment) {
      state.controls.toggle()
    } doubleTap: { fraction in
      if fraction < 0.35 { jump(-10000) }
      else if fraction > 0.65 { jump(10000) }
      else { togglePlay() }
      state.controls = true
    } seek: { target in
      seek(target)
      state.controls = true
      state.revision += 1
    }
  }

  private var controls: some View {
    PlayerControls(
      fast: fast, orientation: orientation, time: time, duration: duration, length: length,
      hasLines: !captions.isEmpty, hasSubtitles: hasSubtitles, divided: divided, shift: bleed.shift,
      options: $options, fullscreen: $fullscreen, state: $state, drag: $drag,
      actions: PlayerActions(jump: jump, togglePlay: togglePlay, seek: seek, back: back, requestCaptions: requestCaptions))
  }

  var body: some View {
    ZStack {
      ZStack {
        Color.black
        picture
        if visible { Color.black.opacity(reduceTransparency ? 0.55 : 0.35).allowsHitTesting(false) }
        if !options.adjustingBox { gestures }
        if preview == nil {
          if !store.pictureCues.isEmpty && mode != "hidden" {
            PictureOverlay(rows: store.pictureCues, time: time)
          } else if options.adjustingBox || (!captions.isEmpty && mode != "hidden") {
            SubtitleBox(captions: captions, fontSize: options.fontSize, showControls: visible,
                        adjusting: $options.adjustingBox)
          }
        }
      }.padding(bleed.padding)
      if state.stalled && !visible && preview == nil {
        ProgressView().controlSize(.large).tint(.white).allowsHitTesting(false)
          .accessibilityIdentifier("player.waiting")
      }
      if let adjustment {
        LevelFeedback(text: adjustment)
          .frame(maxHeight: .infinity, alignment: .top).allowsHitTesting(false)
      } else if let preview {
        SeekCard(preview: preview, item: player.currentItem)
          .id(player.currentItem)
          .allowsHitTesting(false).accessibilityIdentifier("player.seekPreview")
      } else if accelerating {
        Text(holdSpeed.formatted() + "×  " + (holdSpeed > 1 ? AppLanguage.text("Fast-forwarding") : AppLanguage.text("Playing")))
          .font(.subheadline.bold())
          .padding(.horizontal, 14).padding(.vertical, 7)
          .background(.black.opacity(0.68), in: Capsule()).padding(.top, 12)
          .frame(maxHeight: .infinity, alignment: .top).allowsHitTesting(false)
      } else if visible {
        controls.transition(.opacity).padding(bleed.reach)
      }
    }
    .background {
      if fullscreen && !options.drawer && !options.adjustingBox && !voiceOver {
        PicturePinch { delta in
          pinching = delta != nil
          guard let delta else { return }
          held = false
          preview = nil
          let old = options.zoom
          if options.zoomBeforePinch == nil { options.zoomBeforePinch = old }
          let value = min(2.5, max(min(1, old), old * delta.scale))
          options.zoom = value
          options.pan = PictureTransform.offset(options.pan, focus: delta.focus, motion: delta.motion,
            factor: value / old, zoom: value, viewport: delta.size, aspect: pictureAspect)
        }.padding(bleed.padding)
      }
    }
    .overlay(alignment: .top) {
      if fullscreen && !options.drawer {
        ZoomFeedback(percent: Int((options.zoom * 100).rounded()), pinching: pinching)
      }
    }
    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: visible)
    .clipShape(bleed).foregroundStyle(.white).buttonStyle(.plain)
    .background {
      if store.openingCover != nil {
        GeometryReader { geometry in
          Color.clear.preference(key: PictureDestination.self, value: PictureDestination(
            frame: geometry.frame(in: .global), ready: firstFrame, fullscreen: fullscreen))
        }.padding(bleed.padding)
      }
    }
    .modifier(PlayerControlEffects(
      fast: fast, options: $options, state: $state, volume: volume, holdSpeed: holdSpeed,
      accelerating: accelerating, autoHide: autoHide, voiceOver: voiceOver
    ))
  }
}

/// Brightness and volume read the same in the player and over a web page.
struct LevelFeedback: View {
  let text: String
  var body: some View {
    Text(text).font(.subheadline.bold()).monospacedDigit().foregroundStyle(.white)
      .padding(.horizontal, 14).padding(.vertical, 7)
      .background(.black.opacity(0.68), in: Capsule()).padding(.top, 12).allowsHitTesting(false)
  }
}

struct ZoomFeedback: View {
  let percent: Int
  let pinching: Bool
  @State private var showing = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    Text(verbatim: String(percent) + "%").font(.subheadline.monospacedDigit().weight(.semibold))
      .foregroundStyle(.white).padding(.horizontal, 15).padding(.vertical, 7)
      .background(.black.opacity(0.72), in: Capsule())
      .overlay { Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.75) }
      .padding(.top, 60)
      .opacity(showing ? 1 : 0).allowsHitTesting(false).accessibilityHidden(!showing)
      .accessibilityIdentifier("player.zoomFeedback")
      .task(id: pinching) {
        if pinching { showing = true }
        else if showing {
          try? await Task.sleep(for: .milliseconds(580))
          if !Task.isCancelled { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { showing = false } }
        }
      }
  }
}
