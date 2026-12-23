import Foundation
import KotoliaAudio

/// All network and temporary media resources for one listening task.
@MainActor
final class CaptionSource {
  struct Prepared {
    let plan: CaptionPlan
    let first: Record?
    let format: String
    let live: Bool
    let fingerprint: String
    let preview: Bool
    let supportsAutomatic: Bool
  }

  private static let rangeFormats = ["mp4", "m4v", "mov", "webm", "mkv"]
  private let access: any CaptionInput
  private let media: MediaRecord
  private let local: Bool
  private let capture: WebCapture?
  let position: Int
  let session = UUID().uuidString
  var original: OriginalVideo? { media.original }
  private let segmentKey = SegmentKey()
  private var endpoint: String
  private var base: URL
  private var ext = ""
  private var duration = 0
  private var validator = ""
  private var activeWindows = [Int: Record]()
  var changed: Bool { endpoint != access.captionEndpoint }

  init(access: any CaptionInput, media: MediaRecord, local: Bool, position: Int, capture: WebCapture?) throws {
    self.access = access
    self.media = media
    self.local = local
    self.position = position
    self.capture = capture
    endpoint = access.captionEndpoint ?? ""
    base = try Self.audioURL(media, local: local, endpoint: endpoint)
  }

  private static func audioURL(_ media: MediaRecord, local: Bool, endpoint: String) throws -> URL {
    if local { return media.original?.url ?? Core.root.appending(path: media.path) }
    if endpoint.isEmpty { return try webURL(media.url) }
    let url = try webURL(endpoint)
    return url.deletingLastPathComponent().appendingPathComponent("captions").appendingPathComponent(url.lastPathComponent)
  }

  private func playlist(after: Int = -1) async throws -> Record {
    for _ in 0..<4 {
      let file = Core.root.appending(path: "incoming/" + session + ".m3u8")
      base = try await access.readCaptionPlaylist(base, to: file)
      let text = try await Task.detached { try String(contentsOf: file, encoding: .utf8) }.value
      let plan = try await Core.call("playlist", [
        "content": text, "online": true, "windows": true, "after": after, "position": position,
      ])
      guard let next = plan.list("variants").first else { return plan }
      base = try webURL(next.s("audio").isEmpty ? next.s("url") : next.s("audio"), relativeTo: base)
    }
    throw Problem(AppLanguage.text("Too many nested playlists"))
  }

  private func onlinePlan(_ preview: String) async throws -> Record? {
    base = try Self.audioURL(media, local: false, endpoint: preview)
    if ext == "m3u8" { return try await playlist() }
    if Self.rangeFormats.contains(ext) { return try await rangePlan(base, duration: duration) }
    return nil
  }

  private func localPlan(_ resumeRun: String) async throws -> Record {
    guard duration > 0 else { throw Problem(AppLanguage.text("Wait for the video to load and try again.")) }
    if !resumeRun.isEmpty && media.downloaded {
      let saved = try await Core.call("resumePlan", ["id": media.id, "run": resumeRun, "duration": duration])
      if saved.n("fromStream") == 1 { return saved }
    }
    if original != nil {
      return try await Core.call("rangePlan", [
        "duration": duration, "length": media.linkedSize, "validator": media.fingerprint])
    }
    return try await Self.filePlan(at: base, duration: duration)
  }

  // Keep metadata lookup and the range request together, without waiting for a UI turn between them.
  @concurrent private static func filePlan(at url: URL, duration: Int) async throws -> Record {
    try Task.checkCancellation()
    // URL can cache values across preparations of a file updated in place.
    var current = url
    current.removeAllCachedResourceValues()
    let info = try current.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
    try Task.checkCancellation()
    return try await Core.call("rangePlan", [
      "duration": duration, "length": info.fileSize ?? 0,
      "validator": info.contentModificationDate?.timeIntervalSince1970 ?? 0,
    ])
  }

  func prepare(_ resumeRun: String) async throws -> Prepared {
    if !access.webLive { try await yieldToPlayer() }
    if let capture { ext = try await capture.start() }
    else { ext = base.pathExtension.lowercased() }
    duration = access.playbackDuration
    let first: Record?
    if capture != nil { first = nil }
    else if local { first = try await localPlan(resumeRun) }
    else {
      first = try await retryCaption(changed: { changed }) { _ in
        endpoint = access.captionEndpoint ?? ""
        return try await onlinePlan(endpoint)
      }
    }
    try Task.checkCancellation()
    guard let plan = CaptionPlan(first) else { throw Problem(AppLanguage.text("The video changed. Download it again.")) }
    validator = first?.s("validator") ?? ""
    let format = plan.length > 0 ? ext : first.map { $0.n("fragmented") == 1 ? "mp4" : "ts" } ?? ext
    let live = first.map { $0.n("live") == 1 } ?? (capture != nil || ext == "flv")
    let preview = !endpoint.isEmpty
    var fingerprint = first?.s("fingerprint") ?? ""
    if !local && !plan.windows.isEmpty && !resumeRun.isEmpty {
      let saved = try await Core.call("resumePlan", ["id": media.id, "run": resumeRun, "preview": preview,
        "windowEnds": plan.ends, "rangeLength": plan.length])
      if !saved.s("fingerprint").isEmpty { fingerprint = saved.s("fingerprint") }
    }
    return Prepared(plan: plan, first: first, format: format, live: live, fingerprint: fingerprint,
                    preview: preview, supportsAutomatic: !live && (!plan.windows.isEmpty || Self.rangeFormats.contains(ext)))
  }

  func yieldToPlayer() async throws {
    if !local && endpoint.isEmpty { try await access.yieldCaptionTraffic() }
  }

  func reconnect(_ plan: CaptionPlan) async throws {
    guard !local, let current = access.captionEndpoint, current != endpoint else { return }
    guard let input = try await onlinePlan(current), let updated = CaptionPlan(input), plan.matches(updated) else {
      throw Problem(AppLanguage.text("The video changed. Download it again."))
    }
    activeWindows = Dictionary(uniqueKeysWithValues: updated.windows.map { ($0.start, $0.row) })
    validator = input.s("validator")
    endpoint = current
  }

  func supply(_ input: Record?, _ token: String, _ prepared: Prepared, attempt: WindowAttempt?) async throws {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 20
    config.urlCache = nil
    let client = URLSession(configuration: config)
    attempt?.client = client
    defer {
      attempt?.client = nil
      client.invalidateAndCancel()
    }
    if prepared.plan.length > 0 {
      try await feedRanges(base, token, length: prepared.plan.length, validator: validator,
                           access: access, client: client, preview: !endpoint.isEmpty)
      return
    }
    if let capture { try await capture.audio(token) }
    else if let input {
      try await supplyPlaylist(activeWindows[input.n("anchor")] ?? input, token, client, prepared.live)
    } else {
      try await feed(base, token, client: client)
    }
    _ = kt_stream_push(token, nil, 0)
  }

  private func supplyPlaylist(_ initial: Record, _ token: String, _ client: URLSession, _ live: Bool) async throws {
    var plan = initial
    var after = -1
    while true {
      try Task.checkCancellation()
      for part in plan.list("parts") {
        let address = try webURL(part.s("url"), relativeTo: base)
        let cached = live || !endpoint.isEmpty ? nil : access.cachedPart(address, source: media.url)
        if !live && cached == nil { try await yieldToPlayer() }
        let encrypted = !part.s("key").isEmpty
        if encrypted {
          let key = try await segmentKey.read(webURL(part.s("key"), relativeTo: base))
          _ = try await Core.call("streamCipher", ["session": token, "key": key, "iv": part.s("iv")])
        }
        try await feed(address, token, client: client, cached: cached)
        if encrypted { _ = try await Core.call("streamCipher", ["session": token, "finish": true]) }
        if part["sequence"] != nil { after = part.n("sequence") }
      }
      if plan.n("live") == 0 { break }
      try await Task.sleep(for: .milliseconds(1500))
      plan = try await playlist(after: after)
    }
  }

  func close() {
    capture?.end()
    access.cleanDownload(session)
  }
}

// Keep one identity key for the lifetime of the listening task.
private actor SegmentKey {
  private var cached: (URL, [UInt8])?

  func read(_ url: URL) async throws -> [UInt8] {
    if let cached, cached.0 == url { return cached.1 }
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 20
    config.urlCache = nil
    let client = URLSession(configuration: config)
    defer { client.invalidateAndCancel() }
    let (bytes, response) = try await client.bytes(from: url)
    try checkCaptionResponse(response)
    let invalid = CoreFailure(raw: "Invalid segment key", code: "invalid_segment_key")
    guard (response as? HTTPURLResponse)?.statusCode == 200,
          url.scheme != "https" || response.url?.scheme == "https" else { throw invalid }
    var key = [UInt8]()
    for try await byte in bytes {
      guard key.count < 16 else { throw invalid }
      key.append(byte)
    }
    guard key.count == 16 else { throw invalid }
    cached = (url, key)
    return key
  }
}

private func feed(_ url: URL, _ session: String, client: URLSession, cached: URL? = nil) async throws {
  var buffer = [UInt8]()
  buffer.reserveCapacity(32768)
  func push(_ data: [UInt8]) async throws {
    while true {
      try Task.checkCancellation()
      let status = data.withUnsafeBufferPointer {
        kt_stream_push(session, $0.baseAddress, Int32($0.count))
      }
      if status == 1 { return }
      if status < 0 { throw Problem(AppLanguage.text("Audio session ended")) }
      try await Task.sleep(for: .milliseconds(25))
    }
  }
  // An open descriptor remains readable if the download finishes during this part.
  if let cached, let input = try? FileHandle(forReadingFrom: cached) {
    defer { try? input.close() }
    while let data = try input.read(upToCount: 32768), !data.isEmpty {
      try Task.checkCancellation()
      try await push(Array(data))
    }
    return
  }
  let (bytes, response) = try await client.bytes(from: url)
  try checkCaptionResponse(response)
  guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem(AppLanguage.text("Unable to read online audio")) }
  for try await byte in bytes {
    buffer.append(byte)
    if buffer.count == 32768 {
      try await push(buffer)
      buffer.removeAll(keepingCapacity: true)
    }
  }
  if !buffer.isEmpty { try await push(buffer) }
}
