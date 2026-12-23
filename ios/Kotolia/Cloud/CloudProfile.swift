import Foundation

enum CloudProvider: String, Codable, CaseIterable {
  case deepseek, compatible

  var title: String {
    switch self {
    case .deepseek: return "DeepSeek Flash"
    case .compatible: return AppLanguage.text("OpenAI-compatible")
    }
  }
}

/// The prompt and context fields are retained to decode and migrate older Keychain records.
struct CloudOptions: Codable, Equatable {
  var concurrency = 4
  var contextLines = 10
  var retries = 2
  var thinking = false
  var prompt = ""
  var extra = ""

  func requestFields() throws -> Record {
    guard (1...8).contains(concurrency), (0...20).contains(contextLines), (0...5).contains(retries)
    else { throw CloudIssue.options }
    let raw = extra.trimmingCharacters(in: .whitespacesAndNewlines)
    if raw.isEmpty { return [:] }
    guard raw.utf8.count <= 8192, let object = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? Record
    else { throw CloudIssue.options }
    return object
  }
}

struct CloudProfile: Codable, Equatable {
  var provider = CloudProvider.deepseek
  var displayName = ""
  var endpoint = ""
  var model = ""
  var options = CloudOptions()

  var title: String {
    let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    return provider == .compatible && !name.isEmpty ? name : provider.title
  }

  var modelID: String {
    provider == .deepseek ? "deepseek-flash" : model.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  func destination() throws -> URL {
    let address = provider == .deepseek
      ? "https://api.deepseek.com/chat/completions" : endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
    guard address.hasPrefix("https://"), !address.hasPrefix("https:///"),
          address.utf8.count <= 2048, !address.contains("\\"),
          address.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
          var components = URLComponents(string: address), let host = components.host, !host.isEmpty,
          components.user == nil, components.password == nil, components.query == nil,
          components.fragment == nil, (1...65535).contains(components.port ?? 443),
          !components.percentEncodedPath.contains("%") else { throw CloudIssue.profile }
    var path = components.path
    if path.hasSuffix("/") { path.removeLast() }
    let parts = path.split(separator: "/")
    guard !path.contains("//"), !parts.contains("."), !parts.contains(".."),
          !path.contains("/v1/v1"), !path.contains("/chat/completions/") else { throw CloudIssue.profile }
    if path.isEmpty { path = "/v1" }
    if !path.hasSuffix("/chat/completions") { path += "/chat/completions" }
    components.path = path
    guard let url = components.url, url.absoluteString.utf8.count <= 2048 else { throw CloudIssue.profile }
    return url
  }

  /// Derive the list URL only from a validated chat endpoint. A response
  /// cannot choose the host or port to which a saved credential is sent.
  func modelsURL() throws -> URL {
    guard provider == .compatible else { throw CloudIssue.profile }
    let chat = try destination()
    let suffix = "/chat/completions"
    guard var parts = URLComponents(url: chat, resolvingAgainstBaseURL: false),
          parts.path.hasSuffix(suffix) else { throw CloudIssue.profile }
    parts.path = String(parts.path.dropLast(suffix.count)) + "/models"
    guard let result = parts.url, result.scheme == "https",
          result.host == chat.host, result.port == chat.port else { throw CloudIssue.profile }
    return result
  }

  func validate() async throws -> ValidatedCloudProfile {
    let url = try destination()
    guard !modelID.isEmpty, modelID.utf8.count <= 256, displayName.utf8.count <= 128 else { throw CloudIssue.profile }
    guard options.prompt.utf8.count <= 1024, !options.prompt.contains("\0") else { throw CloudIssue.prompt }
    _ = try options.requestFields()
    var fields: Record = [
      "model": modelID, "thinking": options.thinking,
      "deepseek": provider == .deepseek,
    ]
    do {
      let extraText = options.extra.trimmingCharacters(in: .whitespacesAndNewlines)
      let validation: Record = ["endpoint": url.absoluteString, "extraText": extraText.isEmpty ? "{}" : extraText]
      let reply = try await Core.call("cloudProfile", fields.merging(validation) { _, new in new })
      guard let extra = reply["extra"] as? Record else { throw CloudIssue.options }
      fields["extra"] = extra
      guard !reply.s("revision").isEmpty else { throw CloudIssue.profile }
      return ValidatedCloudProfile(profile: self, url: url, fields: fields, revision: reply.s("revision"))
    } catch let failure as CoreFailure where failure.code == "cloud_options" {
      if let field = failure.field, !field.isEmpty { throw CloudIssue.managed(field) }
      throw CloudIssue.options
    } catch let issue as CloudIssue { throw issue }
    catch { throw CloudIssue.profile }
  }
}

struct ValidatedCloudProfile {
  let profile: CloudProfile
  let url: URL
  let fields: Record
  let revision: String

  var options: CloudOptions { profile.options }
}

enum CloudIssue: LocalizedError, Equatable {
  case profile, options, credential, storage, permission, unsupported, offline, invalidReply, unavailable
  case limited(seconds: Int)
  case managed(String)
  case prompt, noModels

  var errorDescription: String? {
    switch self {
    case .noModels: return AppLanguage.text("Couldn’t load the model list. Enter a model ID manually.")
    case .profile: return CoreFailure.label("Check the service URL and model name.")
    case .options: return AppLanguage.text("Use a valid JSON object without duplicate or reserved fields.")
    case .managed(let field): return String(format: AppLanguage.text("Remove “%@” from custom parameters. The app sets this field."), field)
    case .prompt: return CoreFailure.label("The prompt is too long or contains invalid characters.")
    case .credential: return AppLanguage.text("Enter a valid API key for this service.")
    case .storage: return AppLanguage.text("Couldn’t access the saved service. Unlock this device and try again.")
    case .permission: return AppLanguage.text("The service rejected the API key. Check its permissions.")
    case .unsupported: return AppLanguage.text("Check the model, service address and request options.")
    case .offline: return AppLanguage.text("You’re offline. Reconnect to retry translation.")
    case .invalidReply: return CoreFailure.label("The service did not return a complete translation.")
    case .unavailable: return AppLanguage.text("The service is unavailable. Try again later.")
    case .limited: return AppLanguage.text("The service is rate-limiting requests. Try again later.")
    }
  }

  var canRetry: Bool {
    switch self {
    case .unavailable, .limited: return true
    default: return false
    }
  }

  static func status(_ status: Int, retryAfter: String? = nil) -> Self? {
    switch status {
    case 200...299: return nil
    case 401, 403: return .permission
    case 429: return .limited(seconds: min(60, max(1, Int(retryAfter ?? "") ?? 2)))
    case 408, 500...599: return .unavailable
    default: return .unsupported
    }
  }
}
