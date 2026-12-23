import Foundation

/// Transfer tokens outlive neither their artifact nor the selected setup.
/// Only the Codable checkpoint is persisted. Playback actions remain in memory.
struct ModelManager {
  private let defaults: UserDefaults
  private var suspended: PackDownload?
  private var transfer: UUID?
  private(set) var download: PackDownload?
  var preparation: PlaybackPreparation?

  init(_ defaults: UserDefaults = .standard) {
    self.defaults = defaults
    download = PackDownload.restored(defaults)
  }

  mutating func begin(_ id: String, remaining: Int, automatic: Bool) -> Int {
    let previous = download?.id == id ? download : nil
    suspended = previous == nil ? download : nil
    let total = max(remaining, previous?.total ?? 0)
    let base = total - remaining
    var checkpoint = PackDownload(id: id, total: total, bytes: max(base, previous?.bytes ?? 0),
                                  paused: true, automatic: automatic)
    if total > 0 { persist(checkpoint) }
    checkpoint.paused = false
    transfer = nil
    download = checkpoint
    return base
  }

  mutating func beginTransfer() -> UUID {
    let token = UUID()
    transfer = token
    return token
  }

  mutating func received(_ bytes: Int, for token: UUID) -> Double? {
    guard token == transfer, download?.paused == false, download?.verifying == false else { return nil }
    download?.bytes = bytes
    return download?.fraction
  }

  mutating func finishArtifact(_ bytes: Int) {
    transfer = nil
    download?.bytes = bytes
  }

  mutating func verifying(_ value: Bool) {
    transfer = nil
    download?.verifying = value
  }

  mutating func finish(applied: Bool) {
    transfer = nil
    if applied {
      download = suspended
    } else {
      download?.paused = true
      download?.verifying = false
    }
    suspended = nil
    persist(download)
  }

  mutating func discardPaused() {
    guard download?.paused == true else { return }
    download = nil
    defaults.remove(.splitOverlapPending)
    persist(nil)
  }

  private func persist(_ checkpoint: PackDownload?) {
    if let checkpoint {
      defaults[.pausedModelPack] = try? JSONEncoder().encode(checkpoint)
    } else {
      defaults.remove(.pausedModelPack)
    }
  }
}
