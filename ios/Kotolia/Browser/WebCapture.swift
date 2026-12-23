import AVFoundation
import KotoliaAudio
import SwiftUI
import WebKit

/// Read only the selected session. No file handles, app objects or subtitle text cross into the page.
@MainActor
final class WebCapture {
  private let web: WKWebView
  private let source: String
  private let kind: String
  private let token = UUID().uuidString
  private var handle: String { "document[Symbol.for('kotolia.webPlayer')]?.sessions?.get('\(token)')" }
  var recording: Bool { kind == "record" }

  init(_ web: WKWebView, _ source: String, _ kind: String) {
    self.web = web
    self.source = source
    self.kind = kind
  }

  private var failure: Problem {
    switch kind {
    case "text": return Problem(AppLanguage.text("This subtitle track is unavailable."))
    case "download": return Problem(AppLanguage.text("Full download unavailable. Try Save while playing."))
    default: return Problem(AppLanguage.text("Cannot read this video. Start playback and try again."))
    }
  }

  func start() async throws -> String {
    guard let file = Bundle.main.url(forResource: "capture", withExtension: "js") else { throw failure }
    let script = try await Task.detached { try String(contentsOf: file, encoding: .utf8) }.value
    let args = try JSONEncoder().encode([source,kind,token])
    let result = try await web.evaluateJavaScript(script + "(..." + String(decoding: args, as: UTF8.self) + ")")
    guard (result as? Bool) == true else { throw failure }
    if kind != "audio" { return "" }
    guard let format = try await web.evaluateJavaScript(handle + "?.read().format") as? String,
          ["mp4","webm"].contains(format) else { throw failure }
    return format
  }

  func end(save: Bool = false) {
    web.evaluateJavaScript(handle + (save ? "?.stop()" : "?.cancel()"), completionHandler: nil)
  }

  private func drain(_ consume: (Data) async throws -> Void) async throws -> String {
    var idle = 0
    while true {
      try Task.checkCancellation()
      guard let row = try await web.evaluateJavaScript(handle + "?.read()") as? Record, row.n("error") == 0 else {
        throw failure
      }
      if row.n("done") == 1 { return row.s("format") }
      if let base64 = row["data"] as? String {
        guard base64.utf8.count <= 262144, let bytes = Data(base64Encoded: base64) else { throw failure }
        try await consume(bytes)
        idle = 0
      } else {
        idle += 1
        if (kind == "text" || kind == "download") && idle > 300 { throw failure }
        try await Task.sleep(for: .milliseconds(kind == "audio" ? 120 : 35))
      }
    }
  }

  func audio(_ session: String) async throws {
    _ = try await drain { data in
      while true {
        let status = data.withUnsafeBytes { raw in
          kt_stream_push(session, raw.bindMemory(to: UInt8.self).baseAddress, Int32(raw.count))
        }
        if status == 1 { return }
        if status < 0 { throw self.failure }
        try await Task.sleep(for: .milliseconds(25))
      }
    }
  }

  func subtitles() async throws -> String {
    defer { end() }
    _ = try await start()
    var data = Data()
    _ = try await drain { part in
      guard data.count + part.count <= 8388608 else { throw self.failure }
      data.append(part)
    }
    guard let text = String(data: data, encoding: .utf8) else { throw failure }
    return text
  }

  func save(_ store: LibraryStore, title: String) async throws {
    let file = Core.root.appending(path: "incoming/\(token).part")
    var output: URL?
    defer {
      end()
      try? FileManager.default.removeItem(at: file)
      if let output { try? FileManager.default.removeItem(at: output) }
    }
    _ = try await start()
    let writer = try await Task.detached {
      try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data().write(to: file)
      return try FileHandle(forWritingTo: file)
    }.value
    let format: String
    do {
      format = try await drain { part in
        try await Task.detached { try writer.write(contentsOf: part) }.value
      }
      try writer.close()
    } catch {
      try? writer.close()
      throw error
    }
    guard ["mp4","webm"].contains(format) else { throw failure }
    let path = "media/\(token).\(format)"
    let target = Core.root.appending(path: path)
    try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.moveItem(at: file, to: target)
    output = target
    let asset = AVURLAsset(url: target)
    guard try await !asset.loadTracks(withMediaType: .video).isEmpty else { throw failure }
    if recording, try await asset.loadTracks(withMediaType: .audio).isEmpty { throw failure }
    try Task.checkCancellation()
    _ = try await Core.call(.addFile(title: title, path: path))
    output = nil
    try await store.reload()
    store.note = AppLanguage.text("Saved to library")
  }
}

extension BrowserPage {
  func savePlayback(_ store: LibraryStore, recording: Bool) {
    guard capture == nil, info.n("blocked") == 0, !info.s("webSource").isEmpty else { return }
    let job = WebCapture(web, info.s("webSource"), recording ? "record" : "download")
    capture = job
    let title = web.title ?? AppLanguage.text("Web video")
    captureTask = Task {
      defer { if capture === job { capture = nil; captureTask = nil } }
      do { try await job.save(store, title: title) }
      catch { if !Task.isCancelled { store.note = failureMessage(error) } }
    }
  }

  func attach(_ store: LibraryStore, source: String, load: (() async throws -> String)? = nil) {
    guard !store.hasActiveTask, store.selectedMedia == nil else {
      store.note = AppLanguage.text("Wait for the current task to finish.")
      return
    }
    guard let address = web.url, !source.isEmpty, info.s("webSource") == source, info.n("blocked") == 0 else { return }
    let title = web.title ?? AppLanguage.text("Web video")
    store.launch { [self] in
      let text = try await load?()
      guard store.browser === self, info.s("webSource") == source, store.selectedMedia == nil else { return }
      let id = try await Core.call(.addPlayable(url: address.absoluteString, title: title)).identifier
      if let text {
        let result = try await Core.call(.useText(id, segments: [["content": text]], selection: .manual(generation: nil)))
        guard result.n("saved") == 1 else { throw Problem(AppLanguage.text("This subtitle track is unavailable.")) }
      }
      try await store.reload()
      guard store.browser === self, info.s("webSource") == source, store.selectedMedia == nil,
            var item = store.playableMedia.first(where: { $0.identifier == id }) else { return }
      if text == nil { store.webAudio = WebCapture(web,source,"audio") }
      item["webCaptionSource"] = source
      item["browserMedia"] = 1
      item["webLive"] = text == nil ? 1 : 0
      store.select(item)
    }
  }
}
