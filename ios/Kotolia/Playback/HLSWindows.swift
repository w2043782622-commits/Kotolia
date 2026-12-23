import Foundation

// Use only indices from the native VOD plan. The loopback server owns priority,
// cache misses and decryption, just as it does for the main AVPlayer.
struct HLSWindows {
  struct Part {
    let index: Int
    let start: Int
    let end: Int
    let initialization: Int?
    let boundary: Bool
  }

  struct Window {
    let start: Int
    let end: Int
    let video: [Part]
    let audio: [Part]
  }

  let base: URL
  private let cache: URL?
  private let encrypted: Set<Int>
  let video: [Part]
  let audio: [Part]
  let fragmented: Bool
  let audioFragmented: Bool

  init?(endpoint: String, plan: Record, cache: URL? = nil) {
    guard let url = URL(string: endpoint), url.scheme == "http", url.host == "127.0.0.1",
          plan.n("live") == 0 else { return nil }
    let parts = plan.list("parts")
    let split = plan["split"] == nil ? parts.count : plan.n("split")
    guard split > 0, split <= parts.count else { return nil }
    func track(_ range: Range<Int>) -> [Part] {
      var time = 0
      var initialization: Int?
      var result = [Part]()
      for index in range {
        let part = parts[index]
        if part["sequence"] == nil { initialization = index; continue }
        let end = time + part.n("duration")
        result.append(Part(index: index, start: time, end: end, initialization: initialization,
                           boundary: part.n("boundary") != 0))
        time = end
      }
      return result
    }
    base = url.deletingLastPathComponent()
    self.cache = cache
    encrypted = Set(parts.indices.filter { !parts[$0].s("key").isEmpty })
    video = track(0..<split)
    audio = track(split..<parts.count)
    fragmented = plan.n("fragmented") != 0
    audioFragmented = plan.n("audioFragmented") != 0
    if video.isEmpty || (split < parts.count && audio.isEmpty) { return nil }
  }

  func window(at time: Int, duration: Int = 8000) -> Window? {
    guard let index = video.firstIndex(where: { $0.end > time }) else { return nil }
    var last = index
    while last + 1 < video.count && video[last].end - time < duration && last - index < 15 &&
            !video[last + 1].boundary && video[last + 1].initialization == video[index].initialization {
      last += 1
    }
    let start = video[index].start, end = video[last].end
    let sound = audio.filter { $0.end > start && $0.start < end }
    return Window(start: start, end: end, video: Array(video[index...last]), audio: sound)
  }

  func render(_ window: Window) async throws -> URL {
    let key = UUID().uuidString
    let file = Core.root.appending(path: "incoming/" + key)
    var inputs = [URL]()
    defer {
      for url in inputs + [file] { try? FileManager.default.removeItem(at: url) }
    }
    var parts = [Record]()
    var plan: Record = ["fragmented": fragmented, "playbackWindow": true]
    func append(_ index: Int, _ ext: String) async throws {
      try Task.checkCancellation()
      let target = file.appendingPathExtension(String(parts.count))
      // Completed downloads are atomically moved into place. A link pins the
      // segment across eviction without copying it through a loopback request.
      if let cache, !encrypted.contains(index) {
        let original = cache.appendingPathExtension(String(index))
        if (try? FileManager.default.linkItem(at: original, to: target)) != nil {
          inputs.append(target)
          parts.append([:])
          return
        }
      }
      let transfer = Transfer(target, 0, 64 * 1024 * 1024) { _, _, _ in }
      inputs += [target, transfer.resume]
      _ = try await transfer.run(base.appending(path: "p\(index).\(ext)"))
      parts.append([:])
    }
    func add(_ track: [Part], fragmented: Bool) async throws {
      if let initIndex = track.first?.initialization { try await append(initIndex, "mp4") }
      for part in track { try await append(part.index, fragmented ? "m4s" : "ts") }
    }
    try await add(window.video, fragmented: fragmented)
    if !window.audio.isEmpty {
      plan["split"] = parts.count
      plan["audioFragmented"] = audioFragmented
      try await add(window.audio, fragmented: audioFragmented)
    }
    try Task.checkCancellation()
    plan["parts"] = parts
    _ = try await Core.call("merge", ["id": key, "preview": true, "plan": plan])
    try Task.checkCancellation()
    let output = URL.temporaryDirectory.appending(path: key + ".mp4")
    try FileManager.default.moveItem(at: file, to: output)
    return output
  }
}
