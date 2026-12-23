import Foundation

extension DownloadHost {
  func cleanAbandonedPreviews() {
    let preferences = UserDefaults.standard
    for preview in [Preference.transientPreview, .finishedPreview] {
      if let key = preferences[preview] {
        cleanDownload(key)
        preferences.remove(preview)
      }
    }
  }

  // Select a native-only endpoint. Never pass its token to page scripts.
  func prepareStream(_ item: inout MediaRecord) {
    guard let source = try? PlaybackDownload.mediaURL(item.url), PlaybackDownload.supports(source) else { return }
    if let session = (transfers + [streamCache].compactMap({ $0 })).first(where: {
      ($0.source == source || (!$0.mediaID.isEmpty && $0.mediaID == item.id)) && $0.occupiesSlot
    }) {
      if session.mediaID.isEmpty { session.mediaID = item.id }
      if !session.endpoint.isEmpty { item = item.withPreview(session.endpoint, live: session.live) }
      else if !session.plainTransfer && !session.finalizing { item = item.waitingFor(session.token) }
      return
    }
    guard source.scheme == "nas" || !state.downloads.contains(where: { $0.url == source.absoluteString }) else { return }
    let key = UUID().uuidString
    let session = PlaybackDownload(source, item.title, item.position, key)
    session.mediaID = item.id
    session.preparePreview()
    item = item.waitingFor(session.token)
    downloads.preview = session
    UserDefaults.standard[.transientPreview] = key
    runTransfer(session)
  }

  func releasePlaybackDownload(_ finished: PlaybackDownload? = nil) {
    guard let session = finished ?? saving, session.completed, downloads.remove(session) else { return }
    launch {
      _ = try await Core.call("previewClose", ["token": session.token])
      self.cleanDownload(session.key)
      if UserDefaults.standard[.finishedPreview] == session.key {
        UserDefaults.standard.remove(.finishedPreview)
      }
    }
  }

  func downloadVideo(_ source: URL, title: String, position: Int = 0, key: String = UUID().uuidString, play: Bool = false,
                     streamID: String = "") {
    if let session = downloads.existing(key: key, source: source, media: streamID) {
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
    let existing = state.downloads.first { $0.url == source.absoluteString }
    let key = existing?.id ?? key
    guard UUID(uuidString: key) != nil else { return }
    // A paused NAS download owns its checkpoint. Resume that ID instead of
    // promoting an independent playback cache into a duplicate download.
    if canDownload, let stream = streamCache, stream.source == source || (!streamID.isEmpty && stream.mediaID == streamID),
       existing == nil || stream.key == key {
      guard !stream.live else { note = AppLanguage.text("This video can only be streamed"); return }
      downloads.promote(stream)
      if !play { note = AppLanguage.text("Added to downloads") }
      else { stream.requestPlay(self, start: position) }
      return
    }
    let session = PlaybackDownload(source, title, position, key)
    session.mediaID = streamID
    if !canDownload { session.enqueue() }
    if session.queued {
      session.bytes = existing?.bytes ?? 0
      session.total = existing?.total ?? 0
      session.segments = existing?.segments ?? 0
      session.count = existing?.count ?? 0
      note = AppLanguage.text("Queued")
    } else if !play { note = AppLanguage.text("Added to downloads") }
    downloads.add(session)
    if play && !session.queued { session.requestPlay(self, start: position) }
    runTransfer(session)
  }

  private func discardFailedPreview(_ session: PlaybackDownload) {
    let source = session.source, key = session.key
    if source.scheme == "nas", streamCache === session, !Task.isCancelled {
      if selectedMedia?.url == source.absoluteString { close() }
      note = AppLanguage.text("Could not read this server. Check the address, permissions and network.")
    }
    if streamCache === session { downloads.preview = nil }
    cleanDownload(key)
    if UserDefaults.standard[.transientPreview] == key {
      UserDefaults.standard.remove(.transientPreview)
    }
  }

  private func runTransfer(_ session: PlaybackDownload) {
    let source = session.source, title = session.title, key = session.key
    let ext = source.pathExtension.lowercased()
    session.worker = Task { [self] in
      var meter: Task<Void, Never>?
      defer {
        meter?.cancel()
        downloads.admit()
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
        if UserDefaults.standard[.transientPreview] == key {
          UserDefaults.standard.remove(.transientPreview)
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
        session.beginFinalization()
        let dest = Core.root.appending(path: path)
        try manager.moveItem(at: session.file, to: dest)
        let saved = try await Core.call(.addDownload(
          url: source.absoluteString, title: title, path: path, streamID: session.mediaID))
        try await status("completed")
        Diagnostics.event("download.completed")
        if hls && manager.fileExists(atPath: dest.path) { session.mergedVideo = dest }
        session.complete()
        session.mediaID = saved.identifier
        if session.endpoint.isEmpty || selectedMedia?.preview != session.endpoint { releasePlaybackDownload(session) }
        else if hls { UserDefaults.standard[.finishedPreview] = key }
        note = AppLanguage.text("Saved to library")
      } catch {
        detachPreview(session)
        _ = try? await Core.call("previewClose", ["token":session.token])
        if session.streaming {
          discardFailedPreview(session)
          return
        }
        if !hls && !manager.fileExists(atPath: session.file.appendingPathExtension("ranges").path) {
          try? manager.removeItem(at: session.file)
          if !manager.fileExists(atPath: session.file.appendingPathExtension("resume").path) { session.bytes = 0 }
        }
        Diagnostics.event(Task.isCancelled ? "download.paused" : "download.failed", code: (error as NSError).code)
        try? await status(Task.isCancelled ? "paused" : "failed")
        downloads.remove(session)
        note = Task.isCancelled ? AppLanguage.text("Download paused") : failureMessage(error)
      }
      try? await reload()
      if session.completed, pendingPlayback == session.token,
         let saved = media.first(where: { $0.identifier == session.mediaID }) { select(saved) }
    }
  }
}
