import Foundation

/// Only source text, selected context, translation instructions and provider
/// options are accepted here. No library or media record crosses this boundary.
struct CloudClient {
  let configuration: ValidatedCloudProfile
  private let key: String
  private let transport: any CloudTransport
  private let backoff = CloudBackoff()
  private let delay: @Sendable (Int) async throws -> Void

  init(credentials: CloudCredentials, transport: (any CloudTransport)? = nil,
       delay: @escaping @Sendable (Int) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) async throws {
    configuration = try await credentials.profile.validate()
    self.key = credentials.key
    #if DEBUG && targetEnvironment(simulator)
      if let transport { self.transport = transport }
      else if ViewingCloudMock.isolated { self.transport = ViewingCloudMock() }
      else { self.transport = CloudHTTP() }
    #else
      self.transport = transport ?? CloudHTTP()
    #endif
    self.delay = delay
  }

  func test() async throws {
    // Never submit a user's subtitles, context or custom prompt to test connectivity.
    _ = try await translate(text: "Good morning.", previous: "", prompt: "", style: "natural", target: "ja", test: true)
  }

  func translate(text: String, previous: String, prompt: String, style: String, target: String,
                 test: Bool = false) async throws -> String {
    let args: Record = ["text": text, "previous": previous, "translationPrompt": prompt,
                        "style": style, "target": target]
    let built = try await Core.call("cloudRequest", configuration.fields.merging(args) { _, new in new })
    guard let body = built["body"] as? Record else { throw CloudIssue.unsupported }
    var request = URLRequest(url: configuration.url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
    request.httpBody = try JSONSerialization.data(withJSONObject: body)
    let response = try await send(request, retries: test ? 0 : configuration.options.retries)
    try Task.checkCancellation()
    guard let json = try? JSONSerialization.jsonObject(with: response) as? Record,
          let reply = try? await Core.call("cloudReply", ["body": json]),
          !reply.s("text").isEmpty else { throw CloudIssue.invalidReply }
    return reply.s("text")
  }

  private func send(_ request: URLRequest, retries: Int) async throws -> Data {
    var attempt = 0
    while true {
      try await backoff.wait()
      try Task.checkCancellation()
      do { return try await transport.send(request) }
      catch let issue as CloudIssue {
        guard attempt < retries, issue.canRetry else { throw issue }
        let seconds = 1 << attempt
        attempt += 1
        if case .limited(let retryAfter) = issue {
          await backoff.pause(max(seconds, retryAfter))
        } else {
          try await delay(seconds)
        }
      }
    }
  }
}
