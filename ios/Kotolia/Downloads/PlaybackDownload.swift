
import Foundation
import Combine

@MainActor
final class PlaybackDownload: ObservableObject {
  static func supports(_ source: URL) -> Bool {
    ["m3u8","mp4","m4v","mov","webm","mkv"].contains(source.pathExtension.lowercased())
  }

  let key: String
  let token = UUID().uuidString
  let source: URL
  let title: String
  let position: Int
  var mediaID = ""
  let autoplay: Bool
  var plainTransfer = false
  var onDemand = false
  var live = false
  var promoted = false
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
  var completed = false
  var worker: Task<Void, Never>?
  var file: URL { Core.root.appending(path: "incoming/" + key) }

  init(_ source: URL, _ title: String, _ position: Int, _ key: String, _ autoplay: Bool) {
    self.autoplay = autoplay
    self.source = source
    self.title = title
    self.position = position
    self.key = key
  }

  func begin(_ store: LibraryStore, _ options: Record) async throws {
    var args = options
    args["onDemand"] = onDemand
    args["token"] = token
    args["id"] = key
    endpoint = try await Core.call("previewOpen", args).s("url")
    if let plan = options["plan"] as? Record { windows = HLSWindows(endpoint: endpoint, plan: plan) }
    try Task.checkCancellation()
    if store.selected?.s("waitingForCache") == token {
      if live { store.relinquishLivePage(source) }
      store.selected?["preview"] = endpoint
      store.selected?.removeValue(forKey: "waitingForCache")
    }
    if autoplay { try await show(store) }
  }

  func show(_ store: LibraryStore, start: Int = 0) async throws {
    guard store.saving === self, !completed, !endpoint.isEmpty else { return }
    let result = try await Core.call("add", ["url": source.absoluteString, "title": title, "playOnly": true])
    mediaID = result.identifier
    try await store.reload()
    try Task.checkCancellation()
    guard var item = store.playableMedia.first(where: { $0.identifier == mediaID }) else { throw Problem(AppLanguage.text("Video not found")) }
    if item.s("kind") == "downloaded" { store.select(item); return }
    guard store.saving === self else { return }
    if store.id == mediaID {
      item["position"] = store.playbackMs
      if store.captionActive { store.cancel() }
    } else if start > 0 { item["position"] = start }
    else if position > 0 && item.n("position") == 0 { item["position"] = position }
    item["preview"] = endpoint
    if store.selected == nil || store.id == mediaID { store.select(item) }
  }

  func next(_ done: Int = -1, parallel: Bool = false) async throws -> Record {
    var finished = done
    while true {
      try Task.checkCancellation()
      if promoted, let registerSave {
        try await registerSave()
        self.registerSave = nil
      }
      let plan = try await Core.call("previewNext", ["token": token, "done": finished, "save": promoted, "wait": onDemand, "parallel": parallel])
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
      if autoplay { store.note = AppLanguage.text("This video can play once the download finishes.") }
      try? store.manager.removeItem(at: file.appendingPathExtension("ranges"))
      try await store.transfer(source, to: file, video: self)
    }
    if store.manager.fileExists(atPath: file.appendingPathExtension("resume").path) {
      return try await plain()
    }
    let client = URLSession(configuration: .ephemeral)
    defer { client.invalidateAndCancel() }
    let (_, header) = try await client.bytes(for: rangeRequest(source, start: 0, count: 1))
    guard let response = header as? HTTPURLResponse, response.statusCode == 206,
          let range = response.value(forHTTPHeaderField: "Content-Range"), range.hasPrefix("bytes 0-0/"),
          let length = Int(range.dropFirst(10)), length > 0 else {
      client.invalidateAndCancel()
      return try await plain()
    }
    let etag = response.value(forHTTPHeaderField: "ETag")
    let validator = (etag?.hasPrefix("W/") == false ? etag : nil) ?? response.value(forHTTPHeaderField: "Last-Modified")
    rangeValidator = validator ?? ""
    total = length
    try await begin(store, ["length": length, "ext": source.pathExtension.lowercased(),
                            "source":source.absoluteString, "validator":validator ?? ""])
    var plan = try await next()
    let chunk = file.appendingPathExtension("block")
    defer { try? FileManager.default.removeItem(at: chunk) }
    while plan.n("index") >= 0 {
      bytes = plan.n("cached")
      if store.saving === self { store.downloadPercent = bytes * 100 / length }
      let index = plan.n("index")
      let from = index * 1048576, count = min(1048576, length - from)
      try await store.playbackTraffic.yieldToPlayer(download: true)
      var request = rangeRequest(source, start: from, count: count)
      if let validator, !validator.hasPrefix("W/") { request.setValue(validator, forHTTPHeaderField: "If-Range") }
      let transfer = Transfer(chunk, count, count) { [weak self] delta, _, _ in
        Task { @MainActor in self?.received += delta }
      }
      _ = try await transfer.run(source, request: request, range: "bytes \(from)-\(from+count-1)/\(length)")
      plan = try await next(index)
    }
    bytes = length
    store.downloadPercent = 100
  }
}

extension LibraryStore {
  // Select a native-only endpoint. Never pass its token to page scripts.
  func prepareStream(_ item: inout Record) {
    guard item.s("kind") == "online_stream", item.n("webLive") == 0 || item.s("webCaptionSource").isEmpty,
          let source = try? webURL(item.s("url")), PlaybackDownload.supports(source) else { return }
    if let session = [saving, streamCache].compactMap({ $0 }).first(where: {
      $0.source.absoluteString == source.absoluteString && !$0.completed
    }) {
      if !session.endpoint.isEmpty { item["preview"] = session.endpoint }
      else if !session.plainTransfer && !session.finalizing { item["waitingForCache"] = session.token }
      return
    }
    guard !state.list("tasks").contains(where: { $0.s("url") == source.absoluteString }) else { return }
    let key = UUID().uuidString
    let session = PlaybackDownload(source, item.s("title"), item.n("position"), key, false)
    session.mediaID = item.identifier
    session.onDemand = true
    item["waitingForCache"] = session.token
    streamCache = session
    UserDefaults.standard.set(key, forKey: "transientPreview")
    runTransfer(session)
  }

  func releasePlaybackDownload() {
    guard let session = saving, session.completed else { return }
    launch {
      _ = try await Core.call("previewClose", ["token": session.token])
      self.cleanDownload(session.key)
      UserDefaults.standard.removeObject(forKey: "finishedPreview")
      if self.saving === session { self.saving = nil }
    }
  }

  func downloadVideo(_ source: URL, title: String, position: Int = 0, key: String = UUID().uuidString, play: Bool = false) {
    if let session = saving {
      if play && session.source == source && !session.completed && !session.endpoint.isEmpty {
        launch { try await session.show(self, start: position) }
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
    if let stream = streamCache, stream.source.absoluteString == source.absoluteString {
      guard !stream.live else { note = AppLanguage.text("This video can only be streamed"); return }
      saving = stream
      streamCache = nil
      stream.promoted = true
      downloadPercent = 0
      if !play { note = AppLanguage.text("Added to downloads") }
      else if !stream.endpoint.isEmpty { launch { try await stream.show(self, start: position) } }
      return
    }
    let session = PlaybackDownload(source, title, position, key, play)
    if !play { note = AppLanguage.text("Added to downloads") }
    saving = session
    downloadPercent = 0
    runTransfer(session)
  }

  private func runTransfer(_ session: PlaybackDownload) {
    let source = session.source, title = session.title, key = session.key
    let ext = source.pathExtension.lowercased()
    session.worker = Task { [self] in
      let meter = Task { await session.measure() }
      defer {
        meter.cancel()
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
        if session.onDemand { session.registerSave = register }
        else { try await register() }
        if hls { try await fetchHLS(source, to: session.file, preview: session) }
        else { try await session.direct(self) }
        try Task.checkCancellation()
        session.finalizing = true
        let dest = Core.root.appending(path: path)
        try manager.moveItem(at: session.file, to: dest)
        _ = try await Core.call("add", ["path":path, "url":source.absoluteString, "title":title, "preview":true])
        try await status("completed")
        if hls { UserDefaults.standard.set(key, forKey: "finishedPreview") }
        Diagnostics.event("download.completed")
        session.completed = true
        if session.endpoint.isEmpty || selected?.s("preview") != session.endpoint { releasePlaybackDownload() }
        note = AppLanguage.text("Saved to library")
      } catch {
        if selected?.s("waitingForCache") == session.token { selected?.removeValue(forKey: "waitingForCache") }
        if selected?.s("preview") == session.endpoint && !session.endpoint.isEmpty {
          if captionActive { cancel() }
          selected?["position"] = playbackMs
          selected?.removeValue(forKey: "preview")
        }
        _ = try? await Core.call("previewClose", ["token":session.token])
        if session.onDemand && !session.promoted {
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
        saving = nil
        note = Task.isCancelled ? AppLanguage.text("Download paused") : failureMessage(error)
      }
      try? await reload()
    }
  }
}
