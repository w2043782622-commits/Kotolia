import Foundation

extension PlaybackDownload {
  /// Probe range support once. A server without byte ranges can only supply a background save.
  func direct(_ runtime: any DownloadRuntime) async throws {
    func plain() async throws {
      if streaming { throw CancellationError() }
      try await switchToPlain(runtime)
      try? FileManager.default.removeItem(at: file.appendingPathExtension("ranges"))
      try await runtime.transferFile(self)
    }
    if FileManager.default.fileExists(atPath: file.appendingPathExtension("resume").path) {
      return try await plain()
    }
    let header = try await budget.run(playback: startingPlayback(runtime)) {
      let client = URLSession(configuration: .ephemeral)
      defer { client.invalidateAndCancel() }
      let (_, response) = try await client.bytes(for: rangeRequest(source, start: 0, count: 1))
      if let http = response as? HTTPURLResponse { try DownloadThrottle.check(http) }
      return response
    }
    guard let response = header as? HTTPURLResponse, response.statusCode == 206,
          let range = response.value(forHTTPHeaderField: "Content-Range"), range.hasPrefix("bytes 0-0/"),
          let length = Int(range.dropFirst(10)), length > 0 else {
      return try await plain()
    }
    let etag = response.value(forHTTPHeaderField: "ETag")
    let validator = (etag?.hasPrefix("W/") == false ? etag : nil) ?? response.value(forHTTPHeaderField: "Last-Modified")
    rangeValidator = validator ?? ""
    total = length
    try await begin(runtime, ["length": length, "ext": source.pathExtension.lowercased(),
                            "source":source.absoluteString, "validator":validator ?? ""])
    try await fetchRanges(runtime, length: length, parallel: true) { [self] from, count, chunk in
      var request = rangeRequest(source, start: from, count: count)
      if let validator { request.setValue(validator, forHTTPHeaderField: "If-Range") }
      let transfer = Transfer(chunk, count, count) { [weak self] delta, _, _ in
        Task { @MainActor in self?.received += delta }
      }
      _ = try await transfer.run(source, request: request, range: "bytes \(from)-\(from+count-1)/\(length)")
    }
  }
}
