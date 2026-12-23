import Foundation
import SwiftUI

private struct CaptionReader {
  private var remaining = 8 * 1024 * 1024

  mutating func read(_ url: URL) async throws -> String {
    guard url.scheme == "https" || (url.scheme == "http" && url.host == "127.0.0.1") else {
      throw URLError(.unsupportedURL)
    }
    let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let transfer = Transfer(file, 0, remaining) { _, _, _ in }
    defer {
      try? FileManager.default.removeItem(at: file)
      try? FileManager.default.removeItem(at: transfer.resume)
    }
    let final = try await transfer.run(url, request: URLRequest(url: url, timeoutInterval: 5))
    guard final.host == url.host && final.scheme == url.scheme else { throw URLError(.badURL) }
    let data = try Data(contentsOf: file)
    remaining -= data.count
    guard remaining >= 0, let text = String(data: data, encoding: .utf8) else { throw URLError(.badServerResponse) }
    return text
  }
}

enum SourceTracks {
  @MainActor
  static func discover(_ item: MediaRecord, target: String, transfer: PlaybackDownload? = nil) async throws -> [SubtitleTrack] {
    if !item.stream {
      return try await Core.call(.embeddedTracks(item.id, target: target),
                                 original: item.original).list("tracks").map(SubtitleTrack.init)
    }
    let base = try webURL(item.url)
    var tracks = item.row.list("webTracks").filter { $0.n("associated") == 1 }
    var reader = CaptionReader()
    var master: String?
    if base.pathExtension.lowercased() == "m3u8" {
      if let transfer, transfer.source.absoluteString == base.absoluteString {
        for _ in 0..<100 {
          if transfer.captionManifest != nil || transfer.worker == nil { break }
          try await Task.sleep(for: .milliseconds(50))
        }
        master = transfer.captionManifest
      } else { master = try? await reader.read(base) }
    }
    if let master, master.contains("TYPE=SUBTITLES"),
       let plan = try? await Core.call(.playlistTracks(master, target: target)) {
      for var t in plan.list("tracks") {
        guard let url = try? webURL(t.s("url"), relativeTo:base) else { continue }
        t["url"] = url.absoluteString
        tracks.append(t)
      }
    }
    return try await Core.call(.rankTracks(tracks, target: target)).list("tracks").map(SubtitleTrack.init)
  }

  private static func checkSelection(_ current: () -> Bool) throws {
    try Task.checkCancellation()
    guard current() else { throw CancellationError() }
  }

  @MainActor
  static func load(_ item: MediaRecord, track: SubtitleTrack, generation: Int? = nil,
                   current: () -> Bool) async throws -> Record {
    try checkSelection(current)
    let selection = TrackSelection(generation: generation)
    if let index = track.index {
      return try await Core.call(.useEmbeddedTrack(item.id, index: index, selection: selection), original: item.original)
    }
    let url = try webURL(track.url)
    var reader = CaptionReader()
    let segments = try await textSegments(url, current: current) { try await reader.read($0) }
    try checkSelection(current)
    return try await Core.call(.useText(item.id, segments: segments, language: track.language, selection: selection))
  }

  @MainActor
  static func textSegments(_ url: URL, current: () -> Bool,
                           read: (URL) async throws -> String) async throws -> [Record] {
    let text = try await read(url)
    try checkSelection(current)
    var segments = [Record]()
    if text.hasPrefix("#EXTM3U") {
      let plan = try await Core.call(.playlistParts(text))
      let deadline = Date().addingTimeInterval(18)
      for part in plan.list("parts") {
        try checkSelection(current)
        let child = try webURL(part.s("url"), relativeTo:url)
        guard child.scheme == url.scheme, child.host == url.host, child.port == url.port,
              Date() < deadline else { throw URLError(.badURL) }
        let content = try await read(child)
        segments.append(["duration":part.n("duration"),"content":content])
      }
    } else { segments = [["content":text]] }
    try checkSelection(current)
    return segments
  }
}

struct PictureOverlay: View {
  let rows: [Record]
  let time: Int

  private var current: Record? {
    var low = 0, high = rows.count
    while low < high {
      let middle = (low + high) / 2
      if rows[middle].n("start") <= time { low = middle + 1 } else { high = middle }
    }
    guard low > 0, rows[low-1].n("end") > time else { return nil }
    return rows[low-1]
  }

  var body: some View {
    if let row = current {
      GeometryReader { geometry in
        let width = CGFloat(max(1, row.n("width")))
        let height = CGFloat(max(1, row.n("height")))
        let scale = min(geometry.size.width / width, geometry.size.height / height)
        let images = row.list("images")
        ForEach(images.indices, id: \.self) { index in
          let rect = images[index]
          let w = CGFloat(rect.n("w")), h = CGFloat(rect.n("h"))
          PictureRectangle(encoded: rect.s("png"))
            .frame(width: w * scale, height: h * scale)
            .position(x: geometry.size.width / 2 + scale * (CGFloat(rect.n("x")) + (w-width)/2),
                      y: geometry.size.height / 2 + scale * (CGFloat(rect.n("y")) + (h-height)/2))
        }
      }.allowsHitTesting(false)
    }
  }
}

private struct PictureRectangle: View {
  let encoded: String
  @State private var image: UIImage?
  var body: some View {
    Group {
      if let image { Image(uiImage:image).resizable() }
      else { Color.clear }
    }.task(id: encoded) {
      let result = await Task.detached { Data(base64Encoded: encoded) }.value
      if !Task.isCancelled { image = result.flatMap { UIImage(data:$0) } }
    }
  }
}
