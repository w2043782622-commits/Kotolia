import AVFoundation
import Combine

// Native HLS may switch to sparse I-frame playback above 2x. Keep the HLS
// timeline for seeking and render a rolling pair of local, stream-copied
// clips at the requested rate. No timer advances the playhead.
@MainActor
final class HLSFastPlayback: ObservableObject {
  let player = AVPlayer()
  @Published private(set) var queue: AVQueuePlayer?
  @Published private(set) var preparing = false
  var active: AVPlayer { queue ?? player }
  private var producer: Task<Void, Never>?
  private var starts = [ObjectIdentifier: Int]()
  private var bufferedEnd = 0
  private var rate: Float = 1

  var seconds: Double {
    guard let queue else { return player.currentTime().seconds }
    guard let item = queue.currentItem, let start = starts[ObjectIdentifier(item)] else {
      return Double(bufferedEnd) / 1000
    }
    return Double(start) / 1000 + max(0, item.currentTime().seconds)
  }

  func pause() {
    stop()
    player.pause()
  }

  func stop(sync: Bool = true) {
    producer?.cancel()
    producer = nil
    if preparing { preparing = false }
    detach(sync: sync)
  }

  private func detach(sync: Bool) {
    guard let queue else { return }
    queue.pause()
    let time = seconds
    self.queue = nil
    starts.removeAll()
    queue.removeAllItems()
    if sync {
      player.seek(to: CMTime(seconds: time, preferredTimescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero)
    }
  }

  func play(_ speed: Double, store: LibraryStore) {
    rate = Float(speed)
    guard speed > 2, let item = player.currentItem, !item.canPlayFastForward,
          let url = (item.asset as? AVURLAsset)?.url,
          let source = [store.streamCache, store.saving].compactMap({ $0 })
            .first(where: { $0.endpoint == url.absoluteString })?.windows else {
      stop()
      player.playImmediately(atRate: rate)
      return
    }
    if producer != nil {
      queue?.defaultRate = rate
      queue?.playImmediately(atRate: rate)
      return
    }
    if player.timeControlStatus == .paused { player.playImmediately(atRate: 1) }
    preparing = true
    producer = Task {
      do {
        try await feed(source)
        try Task.checkCancellation()
        producer = nil
        preparing = false
        player.play()
      } catch {
        guard !Task.isCancelled else { return }
        stop()
        store.note = AppLanguage.text("This player doesn’t support that speed.")
        player.playImmediately(atRate: rate)
      }
    }
  }

  private func feed(_ source: HLSWindows) async throws {
    let clips = AVQueuePlayer()
    clips.automaticallyWaitsToMinimizeStalling = false
    var files = [ObjectIdentifier: URL]()
    defer {
      // An old, cancelled producer must never detach a newer queue.
      if queue === clips { detach(sync: true) }
      else { clips.removeAllItems() }
      for file in files.values { try? FileManager.default.removeItem(at: file) }
    }
    let initial = player.currentTime().seconds
    guard initial.isFinite else { throw URLError(.cannotDecodeContentData) }
    var cursor = Int(max(0, initial) * 1000)
    while true {
      try Task.checkCancellation()
      guard clips.status != .failed, clips.currentItem?.status != .failed else { throw URLError(.cannotDecodeContentData) }
      let items = clips.items()
      for (key, file) in files where !items.contains(where: { ObjectIdentifier($0) == key }) {
        try? FileManager.default.removeItem(at: file)
        files[key] = nil
        starts[key] = nil
      }
      if items.count < 2, let window = source.window(at: cursor, duration: queue == nil ? 8000 : 20000) {
        let file = try await source.render(window)
        if Task.isCancelled {
          try? FileManager.default.removeItem(at: file)
          throw CancellationError()
        }
        if queue == nil && player.currentTime().seconds * 1000 >= Double(window.end) {
          try? FileManager.default.removeItem(at: file)
          cursor = Int(player.currentTime().seconds * 1000)
          continue
        }
        let item = AVPlayerItem(url: file)
        let key = ObjectIdentifier(item)
        files[key] = file
        starts[key] = window.start
        item.forwardPlaybackEndTime = CMTime(value: Int64(window.end - window.start), timescale: 1000)
        clips.insert(item, after: nil)
        bufferedEnd = window.end
        cursor = window.end
        if queue == nil {
          let deadline = ContinuousClock.now + .seconds(10)
          while item.status == .unknown && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
          }
          guard item.status == .readyToPlay else { throw URLError(.cannotDecodeContentData) }
          let offset = player.currentTime().seconds - Double(window.start) / 1000
          if offset > 0 {
            guard await clips.seek(to: CMTime(seconds: offset, preferredTimescale: 1000),
                                   toleranceBefore: .zero, toleranceAfter: .zero) else {
              throw URLError(.cannotDecodeContentData)
            }
          }
          try Task.checkCancellation()
          clips.isMuted = player.isMuted
          queue = clips
          preparing = false
          player.pause()
        }
        clips.defaultRate = rate
        if clips.rate == 0 { clips.playImmediately(atRate: rate) }
      } else if items.isEmpty {
        return
      } else {
        try await Task.sleep(for: .milliseconds(80))
      }
    }
  }
}
