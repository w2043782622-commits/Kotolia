import CryptoKit
import Combine
import Foundation

extension LibraryStore {
  func cachedPart(_ address: URL, source: String) -> URL? {
    guard let saving, saving.source.absoluteString == source else { return nil }
    return saving.cachedParts[address.absoluteString]
  }

  func fetchHLS(_ link: URL, to file: URL, preview: PlaybackDownload) async throws {
    var base = link
    let manifest = file.appendingPathExtension("m3u8")
    let marker = file.appendingPathExtension("plan")
    var audio: URL?
    for _ in 0..<4 {
      base = try await transfer(base, to: manifest, limit: 8 * 1024 * 1024, video: preview)
      let text = try String(contentsOf: manifest, encoding: .utf8)
      if preview.captionManifest == nil {
        let safe = base.host == link.host && base.scheme == link.scheme &&
          (link.scheme == "https" || link.host == "127.0.0.1")
        preview.captionManifest = safe && text.contains("TYPE=SUBTITLES") ? text : ""
      }
      var plan = try await Core.call("playlist", ["content": text, "inspectLive": preview.onDemand && !preview.promoted])
      try? manager.removeItem(at: manifest)
      if let next = plan.list("variants").first {
        if !next.s("audio").isEmpty { audio = try webURL(next.s("audio"), relativeTo: base) }
        base = try webURL(next.s("url"), relativeTo: base)
        continue
      }
      if plan.n("live") == 1 {
        preview.live = true
        var plans = [plan], bases = [base]
        if let audio {
          bases.append(try await transfer(audio, to: manifest, limit: 8 * 1024 * 1024, video: preview))
          plans.append(try await Core.call("playlist", [
            "content": try String(contentsOf: manifest, encoding: .utf8), "inspectLive": true
          ]))
          try? manager.removeItem(at: manifest)
        }
        guard !preview.promoted else { throw Problem(CoreFailure.label("Live video can only be streamed")) }
        try await preview.begin(self, ["livePlans": plans])
        let staging = file.appendingPathExtension("live")
        var done = -1
        while true {
          let job = try await preview.next(done)
          let track = job.n("track")
          let refresh = job.n("manifest") == 1
          let url = refresh ? bases[track] : try webURL(job.s("url"), relativeTo: bases[track])
          let final = try await transfer(url, to: staging, limit: (refresh ? 8 : 32) * 1024 * 1024, video: preview)
          if refresh { bases[track] = final }
          done = job.n("index")
        }
      }
      if let audio {
        let source = try await transfer(audio, to: manifest, limit: 8 * 1024 * 1024, video: preview)
        let track = try await Core.call(
          "playlist", ["content": try String(contentsOf: manifest, encoding: .utf8)])
        try? manager.removeItem(at: manifest)
        guard !track.list("parts").isEmpty else { throw Problem(AppLanguage.text("Invalid audio playlist")) }
        var items = plan.list("parts")
        plan["split"] = items.count
        plan["audioFragmented"] = track["fragmented"]
        for var part in track.list("parts") {
          for key in ["url", "key"] where !part.s(key).isEmpty {
            part[key] = try webURL(part.s(key), relativeTo: source).absoluteString
          }
          items.append(part)
        }
        plan["parts"] = items
      }
      let snapshot = Data(
        SHA256.hash(
          data: try JSONSerialization.data(
            withJSONObject: [base.absoluteString, plan], options: .sortedKeys)))
      if (try? Data(contentsOf: marker)) != snapshot {
        cleanDownload(file.lastPathComponent)
        try snapshot.write(to: marker, options: .atomic)
      }
      let parts = plan.list("parts")
      var keys = [URL]()
      defer { for key in keys { try? manager.removeItem(at: key) } }
      preview.count = parts.count
      try await preview.begin(self, ["plan": plan])
      var keyFiles = [URL:URL]()
      try await withThrowingTaskGroup(of: (Int, Bool).self) { group in
        var done = -1
        while true {
          try Task.checkCancellation()
          let order = try await preview.next(done, parallel: true)
          preview.segments = order.n("readyCount")
          if saving === preview { objectWillChange.send() }
          for (slot, index) in (order["jobs"] as? [Int] ?? []).enumerated() {
            let playback = preview.streaming || slot < order.n("playbackCount")
            let target = file.appendingPathExtension(String(index))
            let address = try webURL(parts[index].s("url"), relativeTo: base)
            group.addTask {
              try Task.checkCancellation()
              if !FileManager.default.fileExists(atPath: target.path) {
                try await self.transfer(address, to: target, limit: 64 * 1024 * 1024, video: preview, playback: playback)
              }
              return (index, playback)
            }
          }
          guard let (index, playback) = try await group.next() else { break }
          let part = parts[index]
          let target = file.appendingPathExtension(String(index))
          if !part.s("key").isEmpty {
            let key = target.appendingPathExtension("key")
            keys.append(key)
            let keyURL = try webURL(part.s("key"), relativeTo: base)
            if let cached = keyFiles[keyURL] {
              try Data(contentsOf: cached).write(to: key, options: .atomic)
            } else {
              try await transfer(keyURL, to: key, expected: 16, video: preview, playback: playback)
              keyFiles[keyURL] = key
            }
          }
          preview.bytes += (try target.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0
          let address = try webURL(part.s("url"), relativeTo: base)
          preview.cachedParts[address.absoluteString] = target
          done = index
        }
      }
      guard preview.segments == parts.count else { throw Problem(AppLanguage.text("Incomplete download")) }
      try Task.checkCancellation()
      preview.finalizing = true
      _ = try await Core.call("merge", ["id": file.lastPathComponent, "plan": plan, "preview":true])
      return
    }
    throw Problem(AppLanguage.text("Too many nested playlists"))
  }
  func cleanDownload(_ key: String) {
    guard UUID(uuidString: key) != nil else { return }
    let dir = Core.root.appending(path: "incoming")
    for name in (try? manager.contentsOfDirectory(atPath: dir.path)) ?? []
    where name == key || name.hasPrefix(key + ".") {
      try? manager.removeItem(at: dir.appending(path: name))
    }
  }
}
