import Foundation
import KotoliaAudio

func rangePlan(_ url: URL, duration: Int) async throws -> Record? {
  guard (1...86_400_000).contains(duration) else { return nil }
  let client = URLSession(configuration: .ephemeral)
  defer { client.invalidateAndCancel() }
  let (_, response) = try await client.bytes(for: rangeRequest(url, start: 0, count: 1))
  try checkCaptionResponse(response)
  guard let http = response as? HTTPURLResponse, http.statusCode == 206,
    let header = http.value(forHTTPHeaderField: "Content-Range"), header.hasPrefix("bytes 0-0/"),
    let length = Int(header.dropFirst("bytes 0-0/".count)), length > 0
  else { return nil }
  let validator = http.value(forHTTPHeaderField: "ETag") ?? http.value(forHTTPHeaderField: "Last-Modified") ?? ""
  var plan = try await Core.call("rangePlan", ["duration": duration, "length": length, "validator": validator])
  plan["validator"] = validator
  return plan
}

private func cachedRange(_ file: URL, start: Int, count: Int) async -> [UInt8]? {
  guard let input = try? FileHandle(forReadingFrom: file) else { return nil }
  defer { try? input.close() }
  do {
    try input.seek(toOffset: UInt64(start))
    guard let data = try input.read(upToCount: count), data.count == count else { return nil }
    return Array(data)
  } catch { return nil }
}

func feedRanges(_ url: URL, _ session: String, length: Int, validator: String, store: LibraryStore,
                client: URLSession, preview: Bool) async throws {
  while true {
    try Task.checkCancellation()
    let range = try await Core.call("streamRange", ["session": session])
    if range.n("done") == 1 { return }
    let start = range.n("start"), count = range.n("count")
    if start < 0 { continue }
    if let file = await store.cachedVideo(url, validator: validator, length: length, start: start, count: count),
       let bytes = await cachedRange(file, start: start, count: count) {
      try Task.checkCancellation()
      guard bytes.withUnsafeBufferPointer({ kt_stream_push(session, $0.baseAddress, Int32(count)) }) == 1
      else { throw Problem(AppLanguage.text("Incomplete audio range")) }
      continue
    }
    if !preview { try await store.playbackTraffic.yieldToPlayer() }
    let (stream, response) = try await client.bytes(for: rangeRequest(url, start: start, count: count))
    try checkCaptionResponse(response)
    guard let http = response as? HTTPURLResponse, http.statusCode == 206,
      http.value(forHTTPHeaderField: "Content-Range") == "bytes \(start)-\(start + count - 1)/\(length)"
    else { throw Problem(AppLanguage.text("Seeking is no longer supported. Download to create subtitles.")) }
    var data = [UInt8]()
    data.reserveCapacity(count)
    for try await byte in stream {
      data.append(byte)
      if data.count == count { break }
    }
    guard data.count == count else { throw URLError(.networkConnectionLost) }
    guard data.withUnsafeBufferPointer({ kt_stream_push(session, $0.baseAddress, Int32($0.count)) }) == 1
    else { throw Problem(AppLanguage.text("Incomplete audio range")) }
  }
}

extension LibraryStore {
  func cachedVideo(_ url: URL, validator: String, length: Int, start: Int, count: Int) async -> URL? {
    guard let download = saving, download.source.absoluteString == url.absoluteString,
          !download.endpoint.isEmpty, download.total == length, !download.finalizing,
          download.rangeValidator == validator,
          let state = try? await Core.call("previewRange", ["token": download.token, "length": length,
            "start": start, "count": count]), state.n("ready") == 1,
          saving === download, !download.finalizing else { return nil }
    return download.file
  }
}
