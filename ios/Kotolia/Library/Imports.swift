import Foundation

extension LibraryStore {
  func saveFolder(id: String, title: String, filing mediaID: String?) {
    launch {
      let folder = try await Core.call(.saveFolder(id, title: title))
      if let mediaID {
        do {
          _ = try await Core.call(.moveMedia(mediaID, folder: folder.identifier))
        } catch {
          try? await self.reload()
          throw error
        }
      }
      try await self.reload()
    }
  }

  func openMedia(_ source: Record, opening: CoverOpening? = nil) {
    let handle = source.s("reference")
    guard !handle.isEmpty else {
      openingCover = selectedMedia == nil ? opening : nil
      select(source)
      return
    }
    let prior = id
    launch {
      do {
        let (video, stale) = try await Task.detached { try OriginalVideo.resolve(handle) }.value
        _ = try await Core.call(.checkOriginal(source.identifier), original: video)
        if stale, let renewed = try? video.bookmark() {
          _ = try await Core.call(.linkOriginal(title: source.s("title"), reference: renewed), original: video)
          try await self.reload()
        }
        guard self.id == prior else { return }
        self.openingCover = self.selectedMedia == nil ? opening : nil
        self.select(source, original: video)
      } catch {
        guard self.id == prior else { return }
        self.note = AppLanguage.text("The original changed or is unavailable. Select it again to reconnect your subtitles and progress.")
      }
    }
  }
  func importVideo(_ url: URL) {
    let picked = OriginalVideo(url)
    perform(.importing, AppLanguage.text("Opening video…")) {
      let video: OriginalVideo
      let result: Record
      do {
        let handle = try await Task.detached { try picked.bookmark() }.value
        video = try await Task.detached { try OriginalVideo.resolve(handle).video }.value
        try Task.checkCancellation()
        result = try await Core.call(.linkOriginal(title: url.lastPathComponent, reference: handle),
                                     original: video)
      } catch {
        if !Task.isCancelled {
          Diagnostics.event("import.copy_required")
          self.copyOffer = picked
        }
        return
      }
      try Task.checkCancellation()
      try await self.reload()
      if let item = self.media.first(where: { $0.identifier == result.identifier }) {
        self.select(item, original: video)
      }
    }
  }

  func copyVideo(_ picked: OriginalVideo) {
    perform(.copying, AppLanguage.text("Copying video…")) {
      let url = picked.url
      let path = "media/\(UUID().uuidString).\(url.pathExtension)"
      let dest = Core.root.appending(path: path)
      let copy = Task.detached {
        defer { withExtendedLifetime(picked) {} }
        let source = try FileHandle(forReadingFrom: url)
        defer { try? source.close() }
        guard FileManager.default.createFile(atPath: dest.path, contents: nil) else {
          throw Problem(AppLanguage.text("Unable to save video"))
        }
        let output = try FileHandle(forWritingTo: dest)
        defer { try? output.close() }
        while let data = try source.read(upToCount: 1024 * 1024), !data.isEmpty {
          try Task.checkCancellation()
          try output.write(contentsOf: data)
        }
      }
      do {
        try await withTaskCancellationHandler {
          try await copy.value
        } onCancel: {
          copy.cancel()
        }
        try Task.checkCancellation()
      } catch {
        try? self.manager.removeItem(at: dest)
        throw error
      }
      let result: Record
      do {
        result = try await Core.call(.addFile(title: url.lastPathComponent, path: path))
      } catch {
        try? self.manager.removeItem(at: dest)
        throw error
      }
      try await self.reload()
      if let item = self.media.first(where: { $0.identifier == result.identifier }) { self.select(item) }
    }
  }
}
