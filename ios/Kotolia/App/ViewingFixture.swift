#if DEBUG && targetEnvironment(simulator)
  import Foundation

  /// Only the UI-test runner supplies the short synthetic, silent movie.
  /// Use the production import and edit contracts, in a separate database.
  enum ViewingFixture {
    static func installIfRequested() async throws {
      guard ProcessInfo.processInfo.arguments.contains("-viewingTest"),
            let input = ProcessInfo.processInfo.environment["KOTOLIA_TEST_MOVIE"],
            let data = Data(base64Encoded: input), data.count <= 65_536 else { return }
      let path = "media/sample.mp4"
      try data.write(to: Core.root.appending(path: path))
      let media = try await Core.call("add", ["path": path, "title": "Harbor"])
      if ProcessInfo.processInfo.arguments.contains("-movieWithoutSubtitles") {
        _ = try await Core.call("captionPolicy", ["id": media.identifier, "mode": "on"])
        return
      }
      var rows = [Record]()
      let translated = !ProcessInfo.processInfo.arguments.contains("-untranslatedMovie")
      for index in 0 ..< 60 {
        rows.append(["start": index * 1000, "end": (index + 1) * 1000,
                     "speaker": index % 2 == 0 ? "A" : "B",
                     "text": "The tide is coming in. \(index + 1)",
                     "translation": translated ? "潮水涨起来了。\(index + 1)" : "", "edited": 0])
      }
      if ProcessInfo.processInfo.arguments.contains("-overlapTest") {
        rows = [
          ["start": 0, "end": 60_000, "speaker": "A", "overlap": 1, "text": "The last ferry is leaving.",
           "translation": "最后一班渡轮要开走了。", "edited": 0],
          ["start": 0, "end": 60_000, "speaker": "B", "overlap": 1, "text": "まだ間に合いますよ。",
           "translation": "我们现在过去还来得及。", "edited": 0],
        ]
      }
      _ = try await Core.call("save", ["id": media.identifier, "rows": rows])
    }
  }
#endif
