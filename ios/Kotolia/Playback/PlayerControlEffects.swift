import AVKit
import SwiftUI

struct PlayerControlState {
  var controls = true
  var playing = false
  var waiting = false
  var stalled = false
  var revision = 0
}

/// Scope player subscriptions, subtitle track selection and cancellable timers to the surface.
struct PlayerControlEffects: ViewModifier {
  @EnvironmentObject private var store: LibraryStore
  @ObservedObject var fast: HLSFastPlayback
  @Binding var options: PlaybackOptions
  @Binding var state: PlayerControlState
  let volume: Float
  let holdSpeed: Double
  let accelerating, autoHide, voiceOver: Bool

  private var player: AVPlayer { fast.player }
  private var mode: String { options.mode }
  private var speed: Double { options.speed }

  func body(content: Content) -> some View {
    content
      .onReceive(player.publisher(for: \.timeControlStatus)) { status in
        state.playing = status != .paused || fast.queue != nil
        state.waiting = status == .waitingToPlayAtSpecifiedRate
        if !state.playing { state.controls = true }
      }
      .task(id: state.waiting && fast.queue == nil) {
        state.stalled = false
        guard state.waiting, fast.queue == nil else { return }
        // Short waits, such as a jump, pass without a sign.
        try? await Task.sleep(for: .milliseconds(800))
        if !Task.isCancelled { state.stalled = true }
      }
      .onChange(of: fast.queue != nil) { active in
        state.playing = active || player.timeControlStatus != .paused
        if !state.playing { state.controls = true }
      }
      .onChange(of: accelerating) { active in
        guard state.playing else { return }
        fast.play(active ? holdSpeed : speed, store: store)
      }
      .onChange(of: volume) { value in
        player.volume = value
        fast.queue?.volume = value
      }
      .onChange(of: speed) { speed in
        player.defaultRate = Float(speed)
        if state.playing && !accelerating { fast.play(speed, store: store) }
        state.revision += 1
      }
      .task(id: store.subtitleVersion.run + String(store.pictureCues.isEmpty)) {
        guard let item = player.currentItem, !store.subtitleVersion.run.isEmpty || !store.pictureCues.isEmpty,
              let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) else { return }
        item.select(nil, in: group)
      }
      .onChange(of: mode) { [old = mode] value in
        if old != "hidden" { options.lastMode = old }
        guard let item = player.currentItem else { return }
        Task {
          guard let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) else { return }
          if value == "hidden" || !store.subtitleVersion.run.isEmpty || !store.pictureCues.isEmpty { item.select(nil, in: group) }
          else if old == "hidden" { item.selectMediaOptionAutomatically(in: group) }
        }
      }
      .onChange(of: voiceOver) { if $0 { state.controls = true } }
      .onDisappear {
        if accelerating && fast.active.timeControlStatus != .paused { fast.play(speed, store: store) }
      }
      .task(id: autoHide ? state.revision : -1) {
        guard autoHide else { return }
        try? await Task.sleep(for: .seconds(3.2))
        if !Task.isCancelled { state.controls = false }
      }
  }
}
