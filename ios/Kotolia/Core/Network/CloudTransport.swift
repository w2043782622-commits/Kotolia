import Foundation

protocol CloudTransport: Sendable {
  func send(_ request: URLRequest) async throws -> Data
}

/// A chat endpoint never receives the browser's cookies or redirects a bearer token.
private final class RejectRedirects: NSObject, URLSessionTaskDelegate {
  func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                  newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
    completionHandler(nil)
  }
}

final class CloudHTTP: CloudTransport {
  private let session: URLSession
  private let byteLimit = 1_048_576

  init() {
    let config = URLSessionConfiguration.ephemeral
    config.httpShouldSetCookies = false
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.urlCache = nil
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    config.timeoutIntervalForRequest = 40
    config.timeoutIntervalForResource = 90
    config.httpMaximumConnectionsPerHost = 8
    session = URLSession(configuration: config, delegate: RejectRedirects(), delegateQueue: nil)
  }

  deinit { session.invalidateAndCancel() }

  func send(_ request: URLRequest) async throws -> Data {
    guard request.url?.scheme == "https" else { throw CloudIssue.profile }
    let limit = request.httpMethod == "GET" ? CloudModelList.byteLimit : byteLimit
    do {
      try Task.checkCancellation()
      let (bytes, response) = try await session.bytes(for: request)
      guard let http = response as? HTTPURLResponse else { throw CloudIssue.invalidReply }
      if let issue = CloudIssue.status(http.statusCode, retryAfter: http.value(forHTTPHeaderField: "Retry-After")) {
        bytes.task.cancel()
        throw issue
      }
      guard http.expectedContentLength <= limit else {
        bytes.task.cancel()
        throw CloudIssue.invalidReply
      }
      let transfer = bytes.task
      return try await withTaskCancellationHandler {
        var data = Data()
        for try await byte in bytes {
          guard data.count < limit else {
            transfer.cancel()
            throw CloudIssue.invalidReply
          }
          data.append(byte)
        }
        try Task.checkCancellation()
        return data
      } onCancel: {
        transfer.cancel()
      }
    } catch let issue as CloudIssue { throw issue }
    catch let failure as URLError {
      switch failure.code {
      case .cancelled:
        try Task.checkCancellation()
        throw CloudIssue.unavailable
      case .notConnectedToInternet, .dataNotAllowed: throw CloudIssue.offline
      case .timedOut, .networkConnectionLost, .cannotConnectToHost: throw CloudIssue.unavailable
      default: throw CloudIssue.unsupported
      }
    } catch {
      try Task.checkCancellation()
      throw CloudIssue.unavailable
    }
  }
}

/// All requests to a rate-limited service share the cooldown, including new cues.
actor CloudBackoff {
  private var resumeAt = ContinuousClock.now

  func pause(_ seconds: Int) {
    resumeAt = max(resumeAt, ContinuousClock.now.advanced(by: .seconds(seconds)))
  }

  func wait() async throws {
    while resumeAt > ContinuousClock.now {
      try await Task.sleep(until: resumeAt, clock: .continuous)
    }
  }
}

/// Listing is always an explicit, one-shot GET. It works before the user
/// has selected a model, and never carries any translation configuration.
enum CloudModelList {
  static let byteLimit = 512 * 1024

  static func fetch(_ credentials: CloudCredentials,
                    transport: (any CloudTransport)? = nil) async throws -> [String] {
    let url = try credentials.profile.modelsURL()
    var request = URLRequest(url: url)
    request.httpMethod = "GET"
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.setValue("Bearer " + credentials.key, forHTTPHeaderField: "Authorization")
    try Task.checkCancellation()
    do {
      let data = try await (transport ?? defaultTransport()).send(request)
      try Task.checkCancellation()
      return try names(from: data, credential: credentials.key)
    } catch let issue as CloudIssue where issue == .unsupported || issue == .invalidReply {
      throw CloudIssue.noModels
    }
  }

  private static func defaultTransport() -> any CloudTransport {
    #if DEBUG && targetEnvironment(simulator)
      if ViewingCloudMock.isolated { return ViewingCloudMock() }
    #endif
    return CloudHTTP()
  }

  static func names(from data: Data, credential: String) throws -> [String] {
    guard data.count <= byteLimit, let reply = try? JSONSerialization.jsonObject(with: data) as? Record,
          let entries = reply["data"] as? [Any] else { throw CloudIssue.noModels }
    let detectEmbeddedKey = credential.utf8.count >= 12
    var results = Set<String>()
    for entry in entries {
      guard let raw = (entry as? Record)?["id"] as? String, raw.utf8.count <= 256,
            raw.unicodeScalars.allSatisfy({ scalar in
              switch scalar.properties.generalCategory {
              case .control, .format, .lineSeparator, .paragraphSeparator: return false
              default: return true
              }
            }) else { continue }
      let model = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !model.isEmpty, model != credential, !model.lowercased().hasPrefix("bearer "),
            !detectEmbeddedKey || !model.contains(credential) else { continue }
      results.insert(model)
    }
    guard !results.isEmpty else { throw CloudIssue.noModels }
    return Array(results.sorted().prefix(256))
  }
}
