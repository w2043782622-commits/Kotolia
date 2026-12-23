import XCTest
@testable import Kotolia

/// In-memory requests and synthetic replies only. No URLSession or Keychain.
private actor SimulatedService: CloudTransport {
  static let reply = #"{"choices":[{"message":{"content":"<think>discard</think> Answer","reasoning_content":"private"},"finish_reason":"stop"}]}"#
  private var failures: [CloudIssue]
  private let response: Data
  private(set) var requests = [URLRequest]()

  init(failures: [CloudIssue] = [], response: String = reply) {
    self.failures = failures
    self.response = Data(response.utf8)
  }

  func send(_ request: URLRequest) async throws -> Data {
    requests.append(request)
    if !failures.isEmpty { throw failures.removeFirst() }
    return response
  }
}

private actor InFlight {
  private var count = 0
  private(set) var peak = 0
  private(set) var started = 0

  func translate(_ cue: CloudCue, slow: Bool = false) async throws -> String {
    count += 1
    started += 1
    peak = max(peak, count)
    defer { count -= 1 }
    try await Task.sleep(for: .milliseconds(slow ? 5000 : cue.id.isMultiple(of: 2) ? 4 : 20))
    return "answer-\(cue.id)"
  }
}

final class CloudTranslationTests: XCTestCase {
  private func syntheticProfile() -> CloudProfile {
    CloudProfile(provider: .compatible, displayName: "Sample", endpoint: "https://service.invalid/v1", model: "test")
  }

  private func client(_ service: SimulatedService, profile: CloudProfile = CloudProfile()) async throws -> CloudClient {
    try await CloudClient(credentials: CloudCredentials(profile: profile, key: "synthetic"),
                          transport: service, delay: { _ in try Task.checkCancellation() })
  }

  func testSavedModelsPreserveExistingKeyAndKeepAccountsIndependent() throws {
    let previous = CloudCredentials(profile: CloudProfile(), key: "synthetic-first")
    var accounts = try CloudAccounts.decode(JSONEncoder().encode(previous))
    XCTAssertEqual(accounts.credentials(accounts.selected)?.key, "synthetic-first")
    XCTAssertNil(accounts.credentials(nil))
    let next = CloudCredentials(profile: CloudProfile(), key: "synthetic-second")
    let id = try accounts.save(next, id: nil, activate: false)
    accounts = try CloudAccounts.decode(JSONEncoder().encode(accounts))
    XCTAssertEqual(accounts.entries.count, 2)
    XCTAssertEqual(accounts.credentials(accounts.selected)?.key, "synthetic-first")
    XCTAssertEqual(accounts.credentials(id)?.key, "synthetic-second")
    _ = try accounts.save(next, id: id, activate: true)
    XCTAssertEqual(accounts.credentials(accounts.selected)?.key, "synthetic-second")
    accounts.remove(id)
    XCTAssertNil(accounts.selected)
    XCTAssertNil(accounts.credentials(id))
    XCTAssertEqual(accounts.credentials("legacy")?.key, "synthetic-first")
    XCTAssertThrowsError(try accounts.save(next, id: id, activate: true))
    XCTAssertThrowsError(try CloudAccounts.decode(Data("invalid".utf8)))
  }

  func testInitialOptionsAndNormalizedEndpoints() throws {
    let preset = CloudProfile()
    XCTAssertEqual(preset.options.concurrency, 4)
    XCTAssertEqual(preset.options.contextLines, 10)
    XCTAssertEqual(preset.options.retries, 2)
    XCTAssertFalse(preset.options.thinking)
    XCTAssertEqual(preset.options.prompt, "")
    XCTAssertTrue(try preset.options.requestFields().isEmpty)
    XCTAssertEqual(try preset.destination().absoluteString, "https://api.deepseek.com/chat/completions")
    XCTAssertEqual(preset.modelID, "deepseek-flash")
    var custom = syntheticProfile()
    for path in ["", "/", "/v1", "/v1/", "/v1/chat/completions"] {
      custom.endpoint = "https://service.invalid" + path
      XCTAssertEqual(try custom.destination().absoluteString, "https://service.invalid/v1/chat/completions")
    }
    for badURL in ["http://service.invalid", "https:///missing", "https://name@service.invalid",
                   "https://service.invalid?query=1", "https://service.invalid#fragment",
                   "https://service.invalid/v1/v1", "https://service.invalid/chat/completions/chat/completions",
                   "https://service.invalid/../elsewhere", "https://service.invalid//v1"] {
      custom.endpoint = badURL
      XCTAssertThrowsError(try custom.destination())
    }
  }

  func testModelsEndpointIsBoundToCompatibleChatOrigin() throws {
    XCTAssertThrowsError(try CloudProfile().modelsURL())
    var profile = syntheticProfile()
    let origin = "https://service.invalid:8443"
    for path in ["/vendor/v1", "/vendor/v1/", "/vendor/v1/chat/completions"] {
      profile.endpoint = origin + path
      XCTAssertEqual(try profile.modelsURL().absoluteString, origin + "/vendor/v1/models")
    }
    profile.endpoint = "http://service.invalid/v1"
    XCTAssertThrowsError(try profile.modelsURL())
    profile.endpoint = "https://service.invalid/v1?next=https://other.invalid"
    XCTAssertThrowsError(try profile.modelsURL())
  }

  func testModelListIsOneBodylessAuthenticatedRequestWithoutSelectingOrEnabling() async throws {
    var profile = syntheticProfile()
    profile.model = ""
    profile.options.prompt = "private instruction"
    let credentials = CloudCredentials(profile: profile, key: "fixture")
    let service = SimulatedService(response: #"{"data":[{"id":"fixture-fast"},{"id":"fixture-chat"}]}"#)
    let result = try await CloudModelList.fetch(credentials, transport: service)
    XCTAssertEqual(result, ["fixture-chat", "fixture-fast"])
    let requests = await service.requests
    XCTAssertEqual(requests.count, 1)
    let request = try XCTUnwrap(requests.first)
    XCTAssertEqual(request.httpMethod, "GET")
    XCTAssertEqual(request.url?.absoluteString, "https://service.invalid/v1/models")
    XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture")
    XCTAssertNil(request.httpBody)
    XCTAssertEqual(credentials.profile.modelID, "")
  }

  func testModelListFiltersUntrustedNamesAndBoundsResults() throws {
    let credential = "synthetic-private"
    let inputs: [Any] = ["vendor/chat-1", "vendor/chat-1", "   ", 42, "fast", "a\nb",
                         "a\u{202e}b", "a\u{2028}b", credential, "Bearer " + credential,
                         "prefix_" + credential, String(repeating: "文", count: 100)]
    let invalid = try JSONSerialization.data(withJSONObject: ["data": inputs.map { ["id": $0] }])
    XCTAssertEqual(try CloudModelList.names(from: invalid, credential: credential), ["fast", "vendor/chat-1"])
    let all = (0..<400).map { ["id": String(format: "m-%03d", $0)] }
    let data = try JSONSerialization.data(withJSONObject: ["data": all])
    let models = try CloudModelList.names(from: data, credential: credential)
    XCTAssertEqual(models.count, 256)
    XCTAssertEqual(models.last, "m-255")
    for bad in [Data(), Data("{}".utf8), Data(#"{"data":[]}"#.utf8),
                data + Data(repeating: 32, count: CloudModelList.byteLimit)] {
      XCTAssertThrowsError(try CloudModelList.names(from: bad, credential: credential)) {
        XCTAssertEqual($0 as? CloudIssue, .noModels)
      }
    }
  }

  func testModelLookupDoesNotRetryOrExposeErrorDetails() async throws {
    let credentials = CloudCredentials(profile: syntheticProfile(), key: "fixture")
    for failure: CloudIssue in [.unsupported, .permission, .offline, .unavailable] {
      let service = SimulatedService(failures: [failure])
      do {
        _ = try await CloudModelList.fetch(credentials, transport: service)
        XCTFail("Unexpected model list")
      } catch {
        XCTAssertEqual(error as? CloudIssue, failure == .unsupported ? .noModels : failure)
        XCTAssertFalse(error.localizedDescription.contains("fixture"))
      }
      let calls = await service.requests.count
      XCTAssertEqual(calls, 1)
    }
  }

  func testChangingServiceCannotForwardKeys() throws {
    var profile = syntheticProfile()
    let previous = CloudCredentials(profile: profile, key: "synthetic")
    profile.model = "changed"
    let reused = try CloudCredentials.resolve(profile: profile, typed: "", saved: previous)
    XCTAssertEqual(reused.key, "synthetic")
    profile.endpoint = "https://elsewhere.invalid"
    XCTAssertThrowsError(try CloudCredentials.resolve(profile: profile, typed: "", saved: previous))
    XCTAssertThrowsError(try CloudCredentials.resolve(profile: profile, typed: "x\nbad", saved: previous))
    profile.provider = .deepseek
    XCTAssertThrowsError(try CloudCredentials.resolve(profile: profile, typed: "", saved: previous))
  }

  func testProfileRevisionAndStrictRequestOptions() async throws {
    var profile = syntheticProfile()
    let base = try await profile.validate()
    profile.options.concurrency = 7
    profile.options.retries = 0
    let same = try await profile.validate()
    XCTAssertEqual(base.revision, same.revision)
    profile.options.thinking = true
    let different = try await profile.validate()
    XCTAssertNotEqual(base.revision, different.revision)
    for invalid in ["[]", #"{"temperature":1,"temperature":2}"#, #"{"key":"value"}"#,
                    #"{"tools":[]}"#, #"{"temperature":1,}"#, #"{"nested":{"Messages":[]}}"#] {
      profile.options.extra = invalid
      do {
        _ = try await profile.validate()
        XCTFail("Reserved or invalid options must be rejected")
      } catch {
        if case .managed(let name) = error as? CloudIssue {
          XCTAssertTrue(["key", "tools", "messages"].contains(name.lowercased()))
        } else { XCTAssertEqual(error as? CloudIssue, .options) }
      }
    }
    profile.options.extra = "{}"
    profile.options.prompt = String(repeating: "文", count: 400)
    XCTAssertTrue(try profile.options.requestFields().isEmpty)
    do {
      _ = try await profile.validate()
      XCTFail("Overlong prompt accepted")
    } catch { XCTAssertEqual(error as? CloudIssue, .prompt) }
  }

  func testManagedFieldHintNeverEchoesItsValue() async throws {
    var profile = syntheticProfile()
    profile.options.extra = #"{"messages":[{"content":"synthetic private value"}]}"#
    do {
      _ = try await profile.validate()
      XCTFail("Managed messages were accepted")
    } catch {
      XCTAssertEqual(error as? CloudIssue, .managed("messages"))
      XCTAssertFalse(error.localizedDescription.contains("synthetic private value"))
    }
  }

  func testTextOnlyRequestAndReasoningExclusion() async throws {
    var profile = CloudProfile()
    profile.options.extra = #"{"temperature":0.1}"#
    let service = SimulatedService()
    let client = try await client(service, profile: profile)
    let reply = try await client.translate(text: "Sample cue", previous: "Prior cue", prompt: "test style",
                                           style: "natural", target: "ja")
    XCTAssertEqual(reply, "Answer")
    let requests = await service.requests
    let request = try XCTUnwrap(requests.first)
    XCTAssertEqual(request.httpMethod, "POST")
    XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer synthetic")
    let raw = try XCTUnwrap(request.httpBody)
    let body = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? Record)
    XCTAssertEqual(Set(body.keys), ["model", "thinking", "temperature", "messages"])
    XCTAssertEqual((body["thinking"] as? Record)?.s("type"), "disabled")
    XCTAssertFalse(String(decoding: raw, as: UTF8.self).contains("synthetic"))
    XCTAssertEqual(body.list("messages").map { $0.s("role") }, ["system", "user"])
    XCTAssertTrue(body.list("messages").last?.s("content").contains("Prior cue") == true)
    XCTAssertTrue(body.list("messages").first?.s("content").contains("test style") == true)
  }

  func testConnectivityUsesOneBuiltInSentenceAndNoUserPrompt() async throws {
    var profile = syntheticProfile()
    profile.options.prompt = "private instruction"
    let service = SimulatedService()
    let client = try await client(service, profile: profile)
    try await client.test()
    let requests = await service.requests
    XCTAssertEqual(requests.count, 1)
    let raw = try XCTUnwrap(requests.first?.httpBody)
    let body = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? Record)
    XCTAssertEqual(body.list("messages").last?.s("content"), "Good morning.")
    XCTAssertNil(body["reasoning_effort"])
    XCTAssertNil(body["thinking"])
    XCTAssertFalse(String(decoding: raw, as: UTF8.self).contains("private instruction"))
  }

  func testOnlyTransientFailuresRetryWithinBudget() async throws {
    XCTAssertNil(CloudIssue.status(200))
    XCTAssertEqual(CloudIssue.status(302), .unsupported)
    XCTAssertEqual(CloudIssue.status(401), .permission)
    XCTAssertEqual(CloudIssue.status(429, retryAfter: "4"), .limited(seconds: 4))
    XCTAssertEqual(CloudIssue.status(429, retryAfter: "800"), .limited(seconds: 60))
    XCTAssertEqual(CloudIssue.status(503), .unavailable)
    let service = SimulatedService(failures: [.unavailable, .unavailable])
    let active = try await client(service)
    let reply = try await active.translate(text: "source", previous: "", prompt: "", style: "natural", target: "en")
    XCTAssertEqual(reply, "Answer")
    let count = await service.requests.count
    XCTAssertEqual(count, 3)
    for issue: CloudIssue in [.permission, .unsupported, .offline, .invalidReply, .unavailable] {
      let service = SimulatedService(failures: Array(repeating: issue, count: 4))
      let active = try await client(service)
      do {
        _ = try await active.translate(text: "source", previous: "", prompt: "", style: "natural", target: "en")
        XCTFail("Unexpected success")
      } catch { XCTAssertEqual(error as? CloudIssue, issue) }
      let calls = await service.requests.count
      XCTAssertEqual(calls, issue == .unavailable ? 3 : 1)
    }
  }

  func testBadPayloadNeverBecomesSubtitle() async throws {
    for response in ["{}", "not json", #"{"choices":[{"message":{"content":""}}]}"#,
                     #"{"choices":[{"message":{"content":"cut"},"finish_reason":"length"}]}"#,
                     #"{"choices":[{"message":{"content":"<think>unfinished"}}]}"#] {
      let active = try await client(SimulatedService(response: response))
      do {
        try await active.test()
        XCTFail("Unexpected success")
      } catch { XCTAssertEqual(error as? CloudIssue, .invalidReply) }
    }
  }

  private func cues(_ count: Int) -> [CloudCue] {
    (1...count).map { index in
      CloudCue(["cue": index, "start": index * 100, "end": index * 100 + 100, "text": "cue-\(index)"])
    }
  }

  func testQueueUsesCurrentPositionAndDeduplicatesByStableID() {
    var queue = CloudQueue(cues(6) + cues(2))
    XCTAssertEqual(queue.count, 6)
    XCTAssertEqual(queue.next(at: 310)?.id, 3)
    XCTAssertEqual(queue.next(at: 510)?.id, 5)
    XCTAssertEqual(queue.next(at: 550)?.id, 6)
    XCTAssertEqual(queue.next(at: 700)?.id, 1)
    XCTAssertEqual(queue.next(at: 300)?.id, 4)
    XCTAssertEqual(queue.next(at: 410)?.id, 2)
    XCTAssertNil(queue.next(at: 0))
  }

  @MainActor func testConcurrentRepliesKeepTheirOwnIDs() async throws {
    let service = InFlight()
    var received = [Int: String]()
    try await CloudDispatcher.dispatch(cues(16), concurrency: 4, position: { 200 }) { cue in
      try await service.translate(cue)
    } commit: { id, text in received[id] = text }
    let peak = await service.peak
    XCTAssertEqual(peak, 4)
    XCTAssertEqual(received.count, 16)
    for index in 1...16 { XCTAssertEqual(received[index], "answer-\(index)") }
  }

  @MainActor func testCancellationDoesNotCommitLateRepliesOrDispatchMore() async throws {
    let service = InFlight()
    let task = Task {
      try await CloudDispatcher.dispatch(cues(20), concurrency: 4, position: { 0 }) { cue in
        try await service.translate(cue, slow: true)
      } commit: { _, _ in XCTFail("Late reply") }
    }
    for _ in 0..<100 {
      if await service.started >= 4 { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    task.cancel()
    do { try await task.value; XCTFail("Cancellation was ignored") }
    catch { XCTAssertTrue(error is CancellationError) }
    let started = await service.started
    XCTAssertEqual(started, 4)
  }

  @MainActor func testAuthenticationFailureStopsTheQueue() async throws {
    let service = InFlight()
    do {
      try await CloudDispatcher.dispatch(cues(20), concurrency: 4, position: { 0 }) { cue in
        if cue.id == 1 { throw CloudIssue.permission }
        return try await service.translate(cue, slow: true)
      } commit: { _, _ in XCTFail("Reply after authorization failed") }
      XCTFail("Authorization failure was ignored")
    } catch {
      XCTAssertEqual(error as? CloudIssue, .permission)
    }
    let otherRequests = await service.started
    XCTAssertLessThanOrEqual(otherRequests, 3)
  }

  @MainActor func testRejectedBatchDrainsAndReusesRepliesOnReplan() async throws {
    var issued = [Int]()
    var replies = [Int: String]()
    try await CloudDispatcher.dispatch(cues(6), concurrency: 2,
      shouldReplan: { _ in !replies.isEmpty }, didIssue: { issued.append($0) }, position: { 110 }
    ) { $0.text } commit: { id, text in replies[id] = text }
    XCTAssertEqual(issued, [1, 2])
    XCTAssertEqual(replies.count, 2)
    var writes = [Int: String]()
    try await CloudDispatcher.dispatch(cues(6), concurrency: 2, savedReplies: replies,
      didIssue: { issued.append($0) }, position: { 410 }
    ) { $0.text } commit: { id, text in writes[id] = text }
    XCTAssertEqual(issued, [1, 2, 4, 5, 6, 3])
    XCTAssertEqual(writes.count, 6)
    XCTAssertEqual(writes[1], replies[1])
  }

  @MainActor func testNewlyRecognizedSeekWindowPreemptsOldBacklogWithoutDuplicateRequests() async throws {
    var issued = [Int]()
    var committed = Set<Int>()
    var newerTimeline = false
    try await CloudDispatcher.dispatch(cues(20), concurrency: 4,
      shouldReplan: { _ in newerTimeline }, didIssue: { issued.append($0) }, position: { 0 }
    ) { cue in cue.text } commit: { id, _ in
      newerTimeline = true
      XCTAssertTrue(committed.insert(id).inserted)
    }
    XCTAssertEqual(issued, [1, 2, 3, 4])
    XCTAssertEqual(committed.count, 4)
    let latest = cues(21).filter { !committed.contains($0.id) }
    try await CloudDispatcher.dispatch(latest, concurrency: 4,
      didIssue: { issued.append($0) }, position: { 2150 }
    ) { cue in cue.text } commit: { id, _ in XCTAssertTrue(committed.insert(id).inserted) }
    XCTAssertEqual(issued[4], 21)
    XCTAssertEqual(issued.count, 21)
    XCTAssertEqual(committed.count, 21)
  }

  func testSourceCompletionSurfacesRemainingTranslationProgress() {
    let coverage = WindowCoverage(ranges: [0..<30000], completed: [0])
    var status = CaptionProgress(phase: "recognize", required: 50, translated: 10, coverage: coverage, streaming: true)
    XCTAssertEqual(status.fraction, 1)
    status.finishSource()
    XCTAssertEqual(status.phase, "translate")
    XCTAssertEqual(status.fraction, 0.2)
    XCTAssertNil(status.coverage)
  }

  func testRebuildingEstimatesChargesUsingTheSelectedTargetAndProtectedRows() {
    let studio: Record = [
      "translation": "a", "versions": [["id": "a", "target_lang": "ja"]],
      "rows": [["edited": 1, "translation": "二"], ["edited": 1, "translation": ""],
               ["edited": 0, "translation": "三"]],
    ]
    let same = CloudRebuildEstimate(snapshot: SubtitleSnapshot(studio), target: "ja", profile: syntheticProfile())
    XCTAssertEqual(same.keepingEdits, 2)
    XCTAssertEqual(same.includingEdits, 3)
    XCTAssertEqual(same.retries, 2)
    XCTAssertTrue(same.provider.contains("Sample"))
    let different = CloudRebuildEstimate(snapshot: SubtitleSnapshot(studio), target: "en", profile: syntheticProfile())
    XCTAssertEqual(different.keepingEdits, 3)
  }

  func testFailureCountsSurviveRestartWithoutStoringText() throws {
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var first = CloudFailures(defaults: defaults)
    first.mark(3, run: "run", target: "ja", translation: "a")
    var reopened = CloudFailures(defaults: defaults)
    XCTAssertEqual(reopened.count(run: "run", target: "ja"), 3)
    XCTAssertEqual(reopened.count(run: "run", target: "en"), 0)
    XCTAssertEqual(reopened.count(run: "other", target: "ja"), 0)
    var studio: Record = ["run": "run", "translation": "a", "required": 23, "translated": 22]
    XCTAssertEqual(reopened.visibleCount(studio: SubtitleSnapshot(studio), target: "ja"), 1)
    studio["translation"] = "b"
    XCTAssertEqual(reopened.visibleCount(studio: SubtitleSnapshot(studio), target: "ja"), 0)
    studio["translation"] = "a"
    studio["translated"] = 23
    XCTAssertEqual(reopened.visibleCount(studio: SubtitleSnapshot(studio), target: "ja"), 0)
    reopened.mark(0, run: "run", target: "ja")
    XCTAssertEqual(CloudFailures(defaults: defaults).count(run: "run", target: "ja"), 0)
  }
}
