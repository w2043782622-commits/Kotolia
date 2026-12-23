
import Foundation
import Combine

@MainActor
final class PlaybackDownload: ObservableObject {
  static func mediaURL(_ text: String) throws -> URL {
    if text.hasPrefix("nas://"), let url = URL(string: text), url.host != nil { return url }
    return try webURL(text)
  }

  static func supports(_ source: URL) -> Bool {
    ["m3u8","mp4","m4v","mov","webm","mkv"].contains(source.pathExtension.lowercased())
  }

  let key: String
  @Published var queued = false
  let admission = AsyncStream<Void>.makeStream()
  let budget = DownloadBudget()
  private weak var traffic: PlaybackTraffic?
  let token = UUID().uuidString
  let source: URL
  let title: String
  let position: Int
  var mediaID = ""
  private var requestedStart = 0
  private var opening = false
  @Published var plainTransfer = false
  var onDemand = false
  var live = false
  var promoted = false
  // A playback cache becomes a background producer when saved. The core
  // marks individual player reads separately from speculative prefetch.
  var streaming: Bool { onDemand && !promoted }
  func startingPlayback(_ store: LibraryStore) -> Bool {
    streaming || (!plainTransfer && endpoint.isEmpty &&
      (store.pendingPlayback == token || store.selected?.s("waitingForCache") == token))
  }

  var registerSave: (() async throws -> Void)?
  @Published var endpoint = ""
  @Published var finalizing = false
  @Published var bytes = 0
  @Published var total = 0
  @Published var count = 0
  @Published var segments = 0
  @Published var downloaded = [Record]()
  @Published var speed = 0
  var received = 0

  func measure() async {
    var start = ProcessInfo.processInfo.systemUptime
    var previous = 0
    while !Task.isCancelled {
      do { try await Task.sleep(for: .seconds(1)) } catch { return }
      let now = ProcessInfo.processInfo.systemUptime
      speed = Int(Double(received - previous) / max(0.001, now - start))
      previous = received
      start = now
    }
  }

  // In-memory index only. Never persist signed segment URLs.
  var cachedParts = [String: URL]()
  var captionManifest: String?
  private(set) var windows: HLSWindows?
  var rangeValidator = ""
  var mergedVideo: URL?
  @Published var completed = false
  var percent: Int {
    if completed { return 100 }
    if count > 0 { return segments * 100 / count }
    return total > 0 ? min(100, bytes * 100 / total) : 0
  }
  var worker: Task<Void, Never>?
  var file: URL { Core.root.appending(path: "incoming/" + key) }

  init(_ source: URL, _ title: String, _ position: Int, _ key: String) {
    self.source = source
    self.title = title
    self.position = position
    self.key = key
  }

  func begin(_ store: LibraryStore, _ options: Record) async throws {
    traffic = store.playbackTraffic
    var args = options
    args["onDemand"] = onDemand
    args["token"] = token
    args["id"] = key
    endpoint = try await Core.call("previewOpen", args).s("url")
    if let plan = options["plan"] as? Record { windows = HLSWindows(endpoint: endpoint, plan: plan, cache: file) }
    try Task.checkCancellation()
    if store.selected?.s("waitingForCache") == token {
      if live { store.relinquishLivePage(source) }
      store.selected?["preview"] = endpoint
      store.selected?.removeValue(forKey: "waitingForCache")
    }
    if store.pendingPlayback == token { requestPlay(store, start: requestedStart) }
  }

  func requestPlay(_ store: LibraryStore, start: Int) {
    store.pendingPlayback = token
    requestedStart = start
    if plainTransfer {
      store.pendingPlayback = nil
      store.note = AppLanguage.text("This video can play once the download finishes.")
      return
    }
    guard !endpoint.isEmpty, !opening else { return }
    opening = true
    // Opening a player must never fail the transfer or block its producer.
    store.launch {
      defer { self.opening = false }
      try await self.show(store)
    }
  }

  private func show(_ store: LibraryStore) async throws {
    guard store.pendingPlayback == token, store.transfers.contains(where: { $0 === self }) else { return }
    if var selected = store.selected, selected.s("preview") == endpoint {
      store.pendingPlayback = nil
      if !store.webCaptionSource.isEmpty {
        selected.removeValue(forKey: "webCaptionSource")
        store.select(selected)
      }
      return
    }
    if mediaID.isEmpty {
      mediaID = try await Core.call("add", ["url": source.absoluteString, "title": title, "playOnly": true]).identifier
    }
    try await store.reload()
    guard store.pendingPlayback == token, store.transfers.contains(where: { $0 === self }) else { return }
    guard var item = store.playableMedia.first(where: { $0.identifier == mediaID }) else {
      throw Problem(AppLanguage.text("Video not found"))
    }
    if item.s("kind") == "online_stream" { item["preview"] = endpoint }
    if store.id == mediaID { item["position"] = store.playbackMs }
    else if requestedStart > 0 { item["position"] = requestedStart }
    else if position > 0 && item.n("position") == 0 { item["position"] = position }
    store.select(item)
  }

  func next(_ done: Int = -1, parallel: Bool = false) async throws -> Record {
    var finished = done
    while true {
      try Task.checkCancellation()
      if promoted, let registerSave {
        try await registerSave()
        self.registerSave = nil
      }
      let connections = UserDefaults.standard.integer(forKey: "segmentLimit")
      let plan = try await Core.call("previewNext", ["token": token, "done": finished, "save": promoted, "wait": onDemand, "parallel": parallel,
        "connections": budget.limited || traffic?.lowBuffer == true ? 1 : (connections == 0 ? 6 : connections)])
      if plan["downloaded"] != nil { downloaded = plan.list("downloaded") }
      if plan.n("idle") == 0 { return plan }
      finished = -1
      await Task.yield()
    }
  }

  func direct(_ store: LibraryStore) async throws {
    func plain() async throws {
      if onDemand && !promoted { throw CancellationError() }
      plainTransfer = true
      if store.selected?.s("waitingForCache") == token {
        store.selected?.removeValue(forKey: "waitingForCache")
      }
      if promoted, let registerSave {
        try await registerSave()
        self.registerSave = nil
      }
      if store.pendingPlayback == token { requestPlay(store, start: requestedStart) }
      try? store.manager.removeItem(at: file.appendingPathExtension("ranges"))
      try await store.transfer(source, to: file, video: self)
    }
    if store.manager.fileExists(atPath: file.appendingPathExtension("resume").path) {
      return try await plain()
    }
    let header = try await budget.run(playback: startingPlayback(store)) {
      let client = URLSession(configuration: .ephemeral)
      defer { client.invalidateAndCancel() }
      let (_, response) = try await client.bytes(for: rangeRequest(source, start: 0, count: 1))
      if let http = response as? HTTPURLResponse { try DownloadThrottle.check(http) }
      return response
    }
    guard let response = header as? HTTPURLResponse, response.statusCode == 206,
          let range = response.value(forHTTPHeaderField: "Content-Range"), range.hasPrefix("bytes 0-0/"),
          let length = Int(range.dropFirst(10)), length > 0 else {
      return try await plain()
    }
    let etag = response.value(forHTTPHeaderField: "ETag")
    let validator = (etag?.hasPrefix("W/") == false ? etag : nil) ?? response.value(forHTTPHeaderField: "Last-Modified")
    rangeValidator = validator ?? ""
    total = length
    try await begin(store, ["length": length, "ext": source.pathExtension.lowercased(),
                            "source":source.absoluteString, "validator":validator ?? ""])
    try await fetchRanges(store, length: length, parallel: true) { [self] from, count, chunk in
      var request = rangeRequest(source, start: from, count: count)
      if let validator { request.setValue(validator, forHTTPHeaderField: "If-Range") }
      let transfer = Transfer(chunk, count, count) { [weak self] delta, _, _ in
        Task { @MainActor in self?.received += delta }
      }
      _ = try await transfer.run(source, request: request, range: "bytes \(from)-\(from+count-1)/\(length)")
    }
  }
}

extension LibraryStore {
  // Select a native-only endpoint. Never pass its token to page scripts.
  func prepareStream(_ item: inout Record) {
    guard item.s("kind") == "online_stream", item.n("webLive") == 0 || item.s("webCaptionSource").isEmpty,
          let source = try? PlaybackDownload.mediaURL(item.s("url")), PlaybackDownload.supports(source) else { return }
    if let session = (transfers + [streamCache].compactMap({ $0 })).first(where: {
      ($0.source == source || (!$0.mediaID.isEmpty && $0.mediaID == item.identifier)) && !$0.completed && !$0.queued
    }) {
      if session.mediaID.isEmpty { session.mediaID = item.identifier }
      if !session.endpoint.isEmpty {
        item.removeValue(forKey: "waitingForCache")
        item["preview"] = session.endpoint
      }
      else if !session.plainTransfer && !session.finalizing { item["waitingForCache"] = session.token }
      return
    }
    guard source.scheme == "nas" || !state.list("tasks").contains(where: { $0.s("url") == source.absoluteString }) else { return }
    let key = UUID().uuidString
    let session = PlaybackDownload(source, item.s("title"), item.n("position"), key)
    session.mediaID = item.identifier
    session.onDemand = true
    item["waitingForCache"] = session.token
    streamCache = session
    UserDefaults.standard.set(key, forKey: "transientPreview")
    runTransfer(session)
  }

  func releasePlaybackDownload(_ finished: PlaybackDownload? = nil) {
    guard let session = finished ?? saving, session.completed,
          let index = transfers.firstIndex(where: { $0 === session }) else { return }
    transfers.remove(at: index)
    launch {
      _ = try await Core.call("previewClose", ["token": session.token])
      self.cleanDownload(session.key)
      if UserDefaults.standard.string(forKey: "finishedPreview") == session.key {
        UserDefaults.standard.removeObject(forKey: "finishedPreview")
      }
    }
  }

  func startQueuedDownloads() {
    for session in transfers where session.queued && session.worker?.isCancelled != true {
      guard canDownload else { break }
      session.queued = false
      session.admission.continuation.finish()
    }
  }

  func downloadVideo(_ source: URL, title: String, position: Int = 0, key: String = UUID().uuidString, play: Bool = false,
                     streamID: String = "") {
    if let session = transfers.first(where: { $0.key == key || $0.source == source || (!streamID.isEmpty && $0.mediaID == streamID) }) {
      if session.queued { note = AppLanguage.text("Queued") }
      else if play {
        session.requestPlay(self, start: position)
      } else { note = AppLanguage.text("Another video is downloading") }
      return
    }
    guard PlaybackDownload.supports(source) else { note = AppLanguage.text("This video can only be streamed"); return }
    if let item = media.first(where: { $0.s("kind") == "downloaded" && $0.s("url") == source.absoluteString }) {
      if play { select(item) } else { note = AppLanguage.text("Video already downloaded") }
      return
    }
    let existing = state.list("tasks").first { $0.s("url") == source.absoluteString }
    let key = existing?.identifier ?? key
    guard UUID(uuidString: key) != nil else { return }
    // A paused NAS download owns its checkpoint. Resume that ID instead of
    // promoting an independent playback cache into a duplicate download.
    if canDownload, let stream = streamCache, stream.source == source || (!streamID.isEmpty && stream.mediaID == streamID),
       existing == nil || stream.key == key {
      guard !stream.live else { note = AppLanguage.text("This video can only be streamed"); return }
      transfers.append(stream)
      streamCache = nil
      stream.promoted = true
      if !play { note = AppLanguage.text("Added to downloads") }
      else { stream.requestPlay(self, start: position) }
      return
    }
    let session = PlaybackDownload(source, title, position, key)
    session.mediaID = streamID
    session.queued = !canDownload
    if session.queued {
      session.bytes = existing?.n("downloaded_bytes") ?? 0
      session.total = existing?.n("total_bytes") ?? 0
      session.segments = existing?.n("completed_segments") ?? 0
      session.count = existing?.n("total_segments") ?? 0
      note = AppLanguage.text("Queued")
    } else if !play { note = AppLanguage.text("Added to downloads") }
    transfers.append(session)
    if play && !session.queued { session.requestPlay(self, start: position) }
    runTransfer(session)
  }

  private func runTransfer(_ session: PlaybackDownload) {
    let source = session.source, title = session.title, key = session.key
    let ext = source.pathExtension.lowercased()
    session.worker = Task { [self] in
      var meter: Task<Void, Never>?
      defer {
        meter?.cancel()
        startQueuedDownloads()
        session.registerSave = nil
        session.worker = nil
      }
      let path = "media/" + key + "." + (ext == "m3u8" ? "mp4" : ext)
      let hls = ext == "m3u8"
      func status(_ value: String) async throws {
        _ = try await Core.call("task", ["id":key, "url":source.absoluteString, "title":title,
          "kind": hls ? "hls" : "direct", "status":value, "bytes":session.bytes,
          "total":session.total, "segments":session.segments, "count":session.count])
      }
      func register() async throws {
        Diagnostics.event("download.started")
        try await status("downloading")
        if UserDefaults.standard.string(forKey: "transientPreview") == key {
          UserDefaults.standard.removeObject(forKey: "transientPreview")
        }
        try await reload()
      }
      do {
        if session.queued {
          try await status("queued")
          try await reload()
          for await _ in session.admission.stream {}
          try Task.checkCancellation()
        }
        meter = Task { await session.measure() }
        if session.onDemand { session.registerSave = register }
        else { try await register() }
        if source.scheme == "nas" { try await remoteTransfer(session) }
        else if hls { try await fetchHLS(source, to: session.file, preview: session) }
        else { try await session.direct(self) }
        try Task.checkCancellation()
        session.finalizing = true
        let dest = Core.root.appending(path: path)
        try manager.moveItem(at: session.file, to: dest)
        let saved = try await Core.call("add", ["path":path, "url":source.absoluteString, "title":title, "preview":true,
                                        "streamId":session.mediaID])
        try await status("completed")
        Diagnostics.event("download.completed")
        if hls && manager.fileExists(atPath: dest.path) { session.mergedVideo = dest }
        session.completed = true
        session.mediaID = saved.identifier
        if session.endpoint.isEmpty || selected?.s("preview") != session.endpoint { releasePlaybackDownload(session) }
        else if hls { UserDefaults.standard.set(key, forKey: "finishedPreview") }
        note = AppLanguage.text("Saved to library")
      } catch {
        if pendingPlayback == session.token { pendingPlayback = nil }
        if selected?.s("waitingForCache") == session.token { selected?.removeValue(forKey: "waitingForCache") }
        if selected?.s("preview") == session.endpoint && !session.endpoint.isEmpty {
          selected?["position"] = playbackMs
          selected?.removeValue(forKey: "preview")
        }
        _ = try? await Core.call("previewClose", ["token":session.token])
        if session.onDemand && !session.promoted {
          if source.scheme == "nas", streamCache === session, !Task.isCancelled {
            if selected?.s("url") == source.absoluteString { close() }
            note = AppLanguage.text("Could not read this server. Check the address, permissions and network.")
          }
          if streamCache === session { streamCache = nil }
          cleanDownload(key)
          if UserDefaults.standard.string(forKey: "transientPreview") == key {
            UserDefaults.standard.removeObject(forKey: "transientPreview")
          }
          return
        }
        if !hls && !manager.fileExists(atPath: session.file.appendingPathExtension("ranges").path) {
          try? manager.removeItem(at: session.file)
          if !manager.fileExists(atPath: session.file.appendingPathExtension("resume").path) { session.bytes = 0 }
        }
        Diagnostics.event(Task.isCancelled ? "download.paused" : "download.failed", code: (error as NSError).code)
        try? await status(Task.isCancelled ? "paused" : "failed")
        transfers.removeAll { $0 === session }
        note = Task.isCancelled ? AppLanguage.text("Download paused") : failureMessage(error)
      }
      try? await reload()
      if session.completed, pendingPlayback == session.token,
         let saved = media.first(where: { $0.identifier == session.mediaID }) { select(saved) }
    }
  }
}
