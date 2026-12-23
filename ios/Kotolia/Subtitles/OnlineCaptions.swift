import Foundation
import KotoliaAudio

func retryableCaptionError(_ error: Error) -> Bool {
  if let failure = error as? CoreFailure { return failure.code == "audio_decode_failed" }
  guard let urlError = error as? URLError else { return false }
  switch urlError.code {
  case .timedOut, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost,
       .dnsLookupFailed, .notConnectedToInternet, .resourceUnavailable, .cannotParseResponse:
    return true
  default: return false
  }
}

func checkCaptionResponse(_ response: URLResponse) throws {
  if let code = (response as? HTTPURLResponse)?.statusCode,
     code == 408 || code == 429 || (500...599).contains(code) { throw URLError(.resourceUnavailable) }
}

// Keep one identity key for the lifetime of the listening task.
private struct SegmentKey {
  private var cached: (URL, [UInt8])?

  mutating func read(_ url: URL) async throws -> [UInt8] {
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

extension LibraryStore {
  func listen(_ position: Int, _ bilingual: Bool, _ missing: [Record], local: Bool = false,
              automatic: Bool = false, foreignOnly: Bool = false, inputLanguage: String? = nil, requestedStyle: String? = nil,
              split: Bool? = nil, cue: CueRequest? = nil, fresh: Bool = false) {
    guard busy.isEmpty, let item = selected else { return }
    let split = split ?? captionSplit(resuming: !fresh)
    if !missing.isEmpty {
      preparePlaybackResources(missing, automatic: automatic) { store in
        store.listen(store.playbackMs, bilingual, [], local: local, automatic: automatic,
                     foreignOnly: foreignOnly,
                     inputLanguage: inputLanguage, requestedStyle: requestedStyle, split: split, cue: cue, fresh: fresh)
      }
      return
    }
    beginCaptions(cue != nil || bilingual || (!local && !automatic), follow: true, generate: cue == nil)
    let capture = item.n("browserMedia") == 1 && webLive ? webAudio : nil
    let original = item["original"] as? OriginalVideo
    func audioURL(_ preview: String) throws -> URL {
      if local { return original?.url ?? Core.root.appending(path: item.s("path")) }
      if preview.isEmpty { return try webURL(item.s("url")) }
      let url = try webURL(preview)
      return url.deletingLastPathComponent().appendingPathComponent("captions").appendingPathComponent(url.lastPathComponent)
    }
    let key = id
    let resumeRun = !fresh && studio.n("watch") == 1 ? studio.s("run") : ""
    let prior = resumeRun.isEmpty ? [] : studio.list("recognizedWindows")
    let priorLanguage = studio.s("watchLanguage")
    let model = modelID("asr")
    let vad = modelID("vad")
    let edition = fresh ? UUID().uuidString : studio.s("edition")
    let detectOverlap = playbackOverlapMode(split) == 2
    let cloud = bilingual && cloudEnabled
    let useLocalMT = bilingual && !cloud
    let llm = modelID("translation")
    let prompt = translationPrompt
    let backend = TranslationBackend.current
    perform(AppLanguage.text("Preparing subtitles…"), translating: useLocalMT) { [self] in
      guard key == id else { return }
      let session = UUID().uuidString
      while !local && selected?.s("waitingForCache").isEmpty == false {
        try await Task.sleep(for: .milliseconds(60))
      }
      var endpoint = selected?.s("preview") ?? ""
      let url = try audioURL(endpoint)
      var base = url
      var after = -1
      var segmentKey = SegmentKey()
      func playlist() async throws -> Record {
        for _ in 0..<4 {
          let file = Core.root.appending(path: "incoming/" + session + ".m3u8")
          base = try await self.transfer(base, to: file, limit: 8 * 1024 * 1024)
          let plan = try await Core.call(
            "playlist",
            [
              "content": try String(contentsOf: file, encoding: .utf8),
              "online": true, "windows": true, "after": after, "position": position,
            ])
          guard let next = plan.list("variants").first else { return plan }
          base = try webURL(
            next.s("audio").isEmpty ? next.s("url") : next.s("audio"), relativeTo: base)
        }
        throw Problem(AppLanguage.text("Too many nested playlists"))
      }
      defer {
        capture?.end()
        cleanDownload(session)
        listening = false
      }
      if !local && !webLive && endpoint.isEmpty { try await playbackTraffic.yieldToPlayer() }
      let ext: String
      if let capture { ext = try await capture.start() }
      else { ext = url.pathExtension.lowercased() }
      let duration = playbackDuration
      @MainActor func onlinePlan(_ preview: String) async throws -> Record? {
        base = try audioURL(preview)
        if ext == "m3u8" { return try await playlist() }
        if ["mp4", "m4v", "mov", "webm", "mkv"].contains(ext) {
          return try await rangePlan(base, duration: duration)
        }
        return nil
      }
      var first: Record?
      if capture != nil { first = nil }
      else if local {
        guard playbackDuration > 0 else { throw Problem(AppLanguage.text("Wait for the video to load and try again.")) }
        let saved: Record = resumeRun.isEmpty || item.s("kind") != "downloaded" ? [:] :
          try await Core.call("resumePlan", ["id": key, "run": resumeRun, "duration": playbackDuration])
        if saved.n("fromStream") == 1 {
          first = saved
        } else if original != nil {
          first = try await Core.call("rangePlan", ["duration":playbackDuration, "length":item.n("size"),
                                                   "validator":item.s("fingerprint")])
        } else {
          let info = try url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
          first = try await Core.call("rangePlan", [
            "duration": playbackDuration, "length": info.fileSize ?? 0,
            "validator": info.contentModificationDate?.timeIntervalSince1970 ?? 0,
          ])
        }
      } else {
        for attempt in 0...2 {
          try Task.checkCancellation()
          endpoint = selected?.s("preview") ?? ""
          do {
            first = try await onlinePlan(endpoint)
            break
          } catch {
            guard attempt < 2, retryableCaptionError(error) || endpoint != selected?.s("preview") else { throw error }
            try await Task.sleep(for: .milliseconds(350 * (attempt + 1)))
          }
        }
      }
      let length = first?.n("length") ?? 0
      let format = length > 0 ? ext : first.map { $0.n("fragmented") == 1 ? "mp4" : "ts" } ?? ext
      try Task.checkCancellation()
      listening = true
      busy = local ? AppLanguage.text("Generating bilingual subtitles…") : AppLanguage.text("Transcribing online audio…")
      let windows = first?.list("windows") ?? []
      let anchors = Dictionary(uniqueKeysWithValues: prior.map { ($0.n("anchor"), $0.n("end")) })
      var completed = Set(windows.compactMap { window -> Int? in
        let anchor = window.n("anchor")
        return anchors[anchor] == window.n("end") ? anchor : nil
      })
      captionProgress = CaptionProgress(
        phase: "recognize", coverage: windows.isEmpty ? nil : WindowCoverage(windows: windows, completed: completed),
        streaming: true, before: prior.isEmpty && cue == nil ? studio.s("run") : "")
      let live = first.map { $0.n("live") == 1 } ?? (capture != nil || ext == "flv")
      var cached = Set<Int>()
      var windowEnds = windows.map { $0.n("end") }
      let preview = !endpoint.isEmpty
      var fingerprint = first?.s("fingerprint") ?? ""
      if !local && !windowEnds.isEmpty && !resumeRun.isEmpty {
        let saved = try await Core.call("resumePlan", ["id": key, "run": resumeRun, "preview": preview,
          "windowEnds": windowEnds, "rangeLength": length])
        if !saved.s("fingerprint").isEmpty { fingerprint = saved.s("fingerprint") }
      }
      if automatic && (live || (windows.isEmpty && !["mp4", "mov", "m4v", "webm", "mkv"].contains(ext))) { return }
      let context = translationContext
      let language = inputLanguage ?? (priorLanguage.isEmpty
        ? UserDefaults.standard.string(forKey: "language") ?? "auto" : priorLanguage)
      let target = UserDefaults.standard.string(forKey: "target") ?? "zh-CN"
      let style = requestedStyle ?? UserDefaults.standard.string(forKey: "style") ?? "natural"
      var regenerated: Record?
      if cloud && self.cloudEnabled && cue == nil {
        cloudSession = CloudSession(store: self, style: style, watch: true, automatic: automatic || inputLanguage != nil)
      }
      let pipeline = cue == nil && !windows.isEmpty && supportsCaptionPipeline
      var windowClient: URLSession?
      var interrupted = false
      var deferred = false
      var activeWindows = [Int: Record]()
      @MainActor func reconnect() async throws {
        guard !local, let current = selected?.s("preview"), current != endpoint else { return }
        // Loopback URLs die with the transfer. Preserve the run only for matching media boundaries.
        guard let plan = try await onlinePlan(current), plan.n("length") == length,
              plan.n("fragmented") == first?.n("fragmented"),
              plan.list("windows").map({ $0.n("end") }) == windows.map({ $0.n("end") }) else {
          throw Problem(AppLanguage.text("The video changed. Download it again."))
        }
        activeWindows = Dictionary(uniqueKeysWithValues: plan.list("windows").map { ($0.n("anchor"), $0) })
        first = plan
        endpoint = current
      }
      @MainActor func process(_ initial: Record?, _ session: String, nextWindowEnd: Int = 0, deferPast: Bool = false) async throws {
        let anchor = initial?.n("anchor") ?? (live ? position : 0)
        let priority = useLocalMT ? prepareTranslation(key, session: session).1 : captionPosition
        var finished = false
        let reader = Task {
          defer { finished = true }
          let result = try await Core.call(
            local ? "watch" : "listen",
            [
              "position": priority, "deferPast": deferPast,
              "id": key, "session": session, "model": model, "vad": vad, "llm": useLocalMT ? llm : "",
              "overlapOnly": !windows.isEmpty && detectOverlap,
              "pipeline": pipeline, "edition": edition, "nextWindowEnd": nextWindowEnd,
              "format": format, "anchor": anchor, "foreignOnly": automatic || foreignOnly,
              "explicit": !automatic && useLocalMT,
              "translationBackend": useLocalMT ? backend.rawValue : "cpu",
              "vodKey": fingerprint, "preview": preview, "windowCount": windows.count,
              "windowEnds": windowEnds, "fromStream": first?.n("fromStream") == 1,
              "rangeLength": length, "windowEnd": initial?.n("end") ?? 0,
              "contextLines": useLocalMT ? context : 0,
              "translationPrompt": useLocalMT ? prompt : "",
              "language": language, "target": target, "style": style,
            ].merging(cue.map { ["regenerate": $0.selection] } ?? [:]) { _, new in new }, original: original)
          deferred = result.n("deferred") == 1
          if cue != nil { regenerated = result }
          windowEnds = []
          cached = Set(result.list("completed").map { $0.n("anchor") })
        }
        do {
          if local {
            try await reader.value
            return
          }
          while try await Core.call("status").s("stream") != session {
            if finished {
              try await reader.value
              return
            }
            try await Task.sleep(for: .milliseconds(60))
          }
          if interrupted { throw CancellationError() }
          let config = URLSessionConfiguration.ephemeral
          config.timeoutIntervalForRequest = 20
          config.urlCache = nil
          let client = URLSession(configuration: config)
          windowClient = client
          defer {
            windowClient = nil
            client.invalidateAndCancel()
          }
          if length > 0 {
            try await feedRanges(base, session, length: length, validator: first?.s("validator") ?? "",
                                 store: self, client: client, preview: !endpoint.isEmpty)
            try await reader.value
            return
          } else if let capture {
            try await capture.audio(session)
          } else if var plan = initial {
            while true {
              for part in plan.list("parts") {
                let address = try webURL(part.s("url"), relativeTo: base)
                let cached = live || !endpoint.isEmpty ? nil : cachedPart(address, source: item.s("url"))
                if !live && cached == nil && endpoint.isEmpty { try await playbackTraffic.yieldToPlayer() }
                let encrypted = !part.s("key").isEmpty
                if encrypted {
                  let key = try await segmentKey.read(webURL(part.s("key"), relativeTo: base))
                  _ = try await Core.call("streamCipher", ["session": session, "key": key, "iv": part.s("iv")])
                }
                try await feed(address, session, client: client, cached: cached)
                if encrypted {
                  _ = try await Core.call("streamCipher", ["session": session, "finish": true])
                }
                if part["sequence"] != nil { after = part.n("sequence") }
              }
              if plan.n("live") == 0 { break }
              try await Task.sleep(for: .milliseconds(1500))
              plan = try await playlist()
            }
          } else {
            try await feed(base, session, client: client)
          }
          _ = kt_stream_push(session, nil, 0)
          try await reader.value
        } catch {
          if finished {
            // Preserve the decoder's failure code when a simultaneous push sees a closed stream.
            try await reader.value
          } else {
            _ = try? await Core.call("interruptWindow", ["session": session])
            _ = kt_stream_push(session, nil, 0)
            try? await reader.value
          }
          throw error
        }
      }
      if let cue {
        guard !live, let window = cue.window(in: windows) else {
          throw Problem(AppLanguage.text("Download this video to regenerate a line."))
        }
        captionProgress.coverage = nil
        try await process(window, session)
        if cloud, let regenerated { try await translateRegenerated(key, style, regenerated) }
        return
      }
      if windows.isEmpty {
        try await process(first, session)
        await confirmCloudWindow(key)
      } else {
        var pending = windows
        var backfill = [Record]()
        while !pending.isEmpty || !backfill.isEmpty {
          try Task.checkCancellation()
          if !local && endpoint.isEmpty { try await playbackTraffic.yieldToPlayer() }
          if pending.isEmpty || interrupted && !backfill.isEmpty {
            pending = (pending + backfill).sorted { $0.n("anchor") < $1.n("anchor") }
            backfill.removeAll()
          }
          let next = CaptionScheduling.next(pending, at: captionPosition)
          let window = pending[next]
          var token = UUID().uuidString
          interrupted = false
          onWindowSeek = { ms in
            if ms < window.n("anchor") || ms >= window.n("end") {
              interrupted = true
              windowClient?.invalidateAndCancel()
              let active = token
              Task { _ = try? await Core.call("interruptWindow", ["session": active]) }
            }
          }
          var nextEnd = 0
          if pipeline, local, useLocalMT, pending.indices.contains(next + 1),
             pending[next + 1].n("anchor") == window.n("end") {
            nextEnd = pending[next + 1].n("end")
            onWindowReady = { [weak self, completed] end in
              guard end == window.n("end") else { return }
              self?.captionProgress.coverage = WindowCoverage(
                windows: windows, completed: completed.union([window.n("anchor")]))
              self?.onWindowReady = nil
            }
          }
          defer {
            onWindowSeek = nil
            onWindowReady = nil
          }
          do {
            for attempt in 0...2 {
              do {
                try await reconnect()
                if interrupted { throw CancellationError() }
                try await process(activeWindows[window.n("anchor")] ?? window, token, nextWindowEnd: nextEnd,
                                  deferPast: next + 1 < pending.count && window.n("end") > captionPosition)
                break
              } catch {
                try Task.checkCancellation()
                guard !local, !interrupted, attempt < 2,
                      retryableCaptionError(error) || endpoint != selected?.s("preview") else { throw error }
                try await Task.sleep(for: .milliseconds(350 * (attempt + 1)))
                guard !interrupted else { throw error }
                token = UUID().uuidString
              }
            }
            try await refreshSubtitles(key, confirmed: true)
            if deferred { backfill.append(window) }
            pending.remove(at: next)
            if !cached.isEmpty { pending.removeAll { cached.contains($0.n("anchor")) } }
            completed.formUnion(cached)
            completed.insert(window.n("anchor"))
            captionProgress.coverage = WindowCoverage(windows: windows, completed: completed)
          } catch {
            try Task.checkCancellation()
            if !interrupted { throw error }
            // A seek can interrupt the decoder after it committed individual rows.
            try await refreshSubtitles(key)
          }
        }
      }
      // Silence is an answer too. Without a word about it the page would look as if nothing had been done.
      try await refreshSubtitles(key, confirmed: true)
      if key == id, studio.heardNothing { note = CoreFailure.label("No speech detected") }
    }
  }
}
