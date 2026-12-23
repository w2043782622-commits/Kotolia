import Foundation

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

/// Retry only a transient read or an expired preview. Stop and seek outrank every retry.
@MainActor
func retryCaption<T>(changed: () -> Bool, interrupted: () -> Bool = { false },
                     sleep: (Int) async throws -> Void = { try await Task.sleep(for: .milliseconds($0)) },
                     attempt: (Int) async throws -> T) async throws -> T {
  var index = 0
  while true {
    try Task.checkCancellation()
    if interrupted() { throw CancellationError() }
    do {
      return try await attempt(index)
    } catch {
      try Task.checkCancellation()
      guard !(error is CancellationError), !interrupted(), index < 2,
            retryableCaptionError(error) || changed() else { throw error }
      index += 1
      try await sleep(350 * index)
    }
  }
}

/// Matching boundaries restore recognition. Translation still needs core confirmation.
struct CaptionPlan {
  let windows: [CaptionWindow]
  let length: Int
  let ends: [Int]
  private let fragmented: Bool
  private let ranges: [Range<Int>]

  func coverage(_ completed: Set<Int>) -> WindowCoverage {
    WindowCoverage(ranges: ranges, completed: completed)
  }

  init?(_ input: Record?) {
    let rows = input?.list("windows") ?? []
    windows = rows.compactMap(CaptionWindow.init)
    guard windows.count == rows.count,
          zip(windows, windows.dropFirst()).allSatisfy({ $0.end <= $1.start }) else { return nil }
    length = input?.n("length") ?? 0
    ends = windows.map(\.end)
    ranges = windows.map { $0.start..<$0.end }
    fragmented = input?.n("fragmented") == 1
  }

  func matches(_ other: CaptionPlan) -> Bool {
    length == other.length && fragmented == other.fragmented && ends == other.ends &&
      zip(windows, other.windows).allSatisfy { $0.start == $1.start }
  }

  func recognized(_ prior: [Record]) -> Set<Int> {
    var seen = [Int: Int]()
    for row in prior {
      if let window = CaptionWindow(row) { seen[window.start] = window.end }
    }
    return Set(windows.compactMap { seen[$0.start] == $0.end ? $0.start : nil })
  }
}
