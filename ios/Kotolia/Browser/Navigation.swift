import Foundation

enum BrowserAddress {
  static func parse(_ input: String) throws -> URL {
    let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, !text.contains(where: { $0.isNewline }) else {
      throw Problem(AppLanguage.text("Enter a valid URL"))
    }
    let url = try webURL(text.contains("://") ? text : "https://" + text)
    guard url.host?.isEmpty == false else { throw Problem(AppLanguage.text("Enter a valid URL")) }
    return url
  }
}

extension URL {
  var isVideo: Bool {
    ["mp4", "m4v", "mov", "m3u8", "webm", "flv", "mkv"].contains(pathExtension.lowercased())
  }
}
extension LibraryStore {
  func saveInlineVideo(_ video: URL, title: String, page: String, save: InlineVideoAction.Save) async throws -> String {
    let id = try await Core.call(.addPlayable(
      url: video.absoluteString, title: title, page: page, videoKey: save.videoKey)).identifier
    _ = try await Core.call(.saveMedia(id))
    let encoded = save.cover
    let data = !encoded.isEmpty && encoded.utf8.count <= 256000 ? Data(base64Encoded: encoded) : nil
    _ = await CoverFiles.save(id, data: data, time: save.coverTime)
    coverRevision += 1
    if save.position > 0 {
      _ = try await Core.call(.position(id, at: save.position, duration: save.duration))
    }
    try await reload()
    return id
  }

  func watch(_ url: URL, _ title: String, start: Int = 0, page: String = "", videoKey: String = "", tracks: [Record] = []) {
    launch {
      let key = try await Core.call(.addPlayable(
        url: url.absoluteString, title: title, page: page, videoKey: videoKey)).identifier
      if start > 0 { _ = try await Core.call(.position(key, at: start, duration: 0)) }
      try await self.reload()
      if var item = self.playableMedia.first(where: { $0.identifier == key }) {
        item["webTracks"] = tracks
        self.select(item)
      }
    }
  }
}
