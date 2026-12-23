import Foundation

extension ModelHost {
  func install(_ model: ModelRecord, packOffset: Int? = nil) async throws {
    var offset = packOffset
    let artifacts = model.artifacts
    taskLabel = packOffset == nil ? String(format: AppLanguage.text("Downloading %@"), model.name)
      : AppLanguage.text("Downloading subtitle resources…")
    for artifact in artifacts {
      let file = Core.root.appending(path: "incoming/" + artifact.id)
      let size = artifact.transferBytes
      let start = offset
      offset = start.map { $0 + size }
      if (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) == size {
        if let offset { modelManager.finishArtifact(offset) }
        continue
      }
      let mirrors = artifact.mirrors
      for (i, mirror) in mirrors.enumerated() {
        do {
          try await transfer(webURL(mirror), to: file, expected: size, packOffset: start)
          if let offset { modelManager.finishArtifact(offset) }
          break
        } catch {
          if Task.isCancelled || i == mirrors.count - 1 { throw error }
          Diagnostics.event("transfer.retry", code: i + 1)
          try? manager.removeItem(at: file.appendingPathExtension("resume"))
        }
      }
    }
    try Task.checkCancellation()
    if packOffset != nil { modelManager.verifying(true) }
    taskLabel = AppLanguage.text("Verifying model…")
    do { _ = try await Core.call(.installModel(model.identifier)) } catch {
      if let failure = error as? CoreFailure, failure.code == "model_verification_failed" {
        for item in artifacts {
          try? manager.removeItem(at: Core.root.appending(path: "incoming/" + item.id))
        }
      }
      throw error
    }
  }
}
