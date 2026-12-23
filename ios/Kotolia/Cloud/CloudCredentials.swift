import Foundation
import Security

/// Both the profile and its bearer token live in a single, device-only Keychain
/// item. UserDefaults contains only the user's enablement decision.
struct CloudCredentials: Codable {
  let profile: CloudProfile
  let key: String

  static func resolve(profile: CloudProfile, typed: String, saved: Self?) throws -> Self {
    let entered = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    if entered.isEmpty {
      guard let saved, saved.profile.provider == profile.provider,
            try saved.profile.destination() == profile.destination() else { throw CloudIssue.credential }
      return Self(profile: profile, key: saved.key)
    }
    guard entered.utf8.count <= 4096, entered.utf8.allSatisfy({ (33...126).contains($0) }) else {
      throw CloudIssue.credential
    }
    return Self(profile: profile, key: entered)
  }
}

enum CloudConsent {
  static var active: Bool {
    #if DEBUG && targetEnvironment(simulator)
      if ViewingCloudMock.isolated { return false }
    #endif
    return UserDefaults.standard[.cloudEnabled]
  }

  static func save(_ enabled: Bool) {
    #if DEBUG && targetEnvironment(simulator)
      if ViewingCloudMock.isolated { return }
    #endif
    UserDefaults.standard[.cloudEnabled] = enabled
  }
}

struct SavedCloudModel: Identifiable {
  let id: String
  let profile: CloudProfile
  let selected: Bool
}

/// All records and their selection are written in one device-only Keychain update.
struct CloudAccounts: Codable {
  struct Entry: Codable {
    let id: String
    var credentials: CloudCredentials
  }
  var entries: [Entry] = []
  var selected: String?

  static func decode(_ data: Data) throws -> Self {
    let decoder = JSONDecoder()
    if let current = try? decoder.decode(Self.self, from: data) { return current }
    guard let legacy = try? decoder.decode(CloudCredentials.self, from: data) else { throw CloudIssue.storage }
    return Self(entries: [Entry(id: "legacy", credentials: legacy)], selected: "legacy")
  }

  func credentials(_ id: String?) -> CloudCredentials? {
    entries.first { $0.id == id }?.credentials
  }

  mutating func save(_ value: CloudCredentials, id: String?, activate: Bool) throws -> String {
    let key = id ?? UUID().uuidString
    if let id {
      guard let index = entries.firstIndex(where: { $0.id == id }) else { throw CloudIssue.storage }
      entries[index].credentials = value
    } else {
      entries.append(Entry(id: key, credentials: value))
    }
    if activate { selected = key }
    return key
  }

  mutating func remove(_ id: String) {
    entries.removeAll { $0.id == id }
    if selected == id { selected = nil }
  }
}

actor CloudVault {
  static let shared = CloudVault()
  #if DEBUG && targetEnvironment(simulator)
    private var fixture = CloudAccounts()
  #endif

  private var query: [String: Any] {
    let service = (Bundle.main.bundleIdentifier ?? "com.siulyn.kotolia") + ".translation"
    return [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: "translation-service",
    ]
  }

  private func read() throws -> CloudAccounts {
    #if DEBUG && targetEnvironment(simulator)
      if ViewingCloudMock.isolated { return fixture }
    #endif
    var lookup = query
    lookup[kSecReturnData as String] = true
    lookup[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    let status = SecItemCopyMatching(lookup as CFDictionary, &item)
    if status == errSecItemNotFound { return CloudAccounts() }
    guard status == errSecSuccess, let data = item as? Data else { throw CloudIssue.storage }
    return try CloudAccounts.decode(data)
  }

  func models() throws -> [SavedCloudModel] {
    let accounts = try read()
    return accounts.entries.map {
      SavedCloudModel(id: $0.id, profile: $0.credentials.profile, selected: accounts.selected == $0.id)
    }
  }

  func profile() throws -> CloudProfile? {
    let accounts = try read()
    return accounts.credentials(accounts.selected)?.profile
  }

  func active() throws -> CloudCredentials {
    let accounts = try read()
    guard let record = accounts.credentials(accounts.selected) else { throw CloudIssue.credential }
    return record
  }

  func credentials(for profile: CloudProfile, key: String, id: String?) throws -> CloudCredentials {
    try CloudCredentials.resolve(profile: profile, typed: key, saved: key.isEmpty ? read().credentials(id) : nil)
  }

  func save(_ credentials: CloudCredentials, id: String?, activate: Bool) throws -> String {
    var accounts = try read()
    let key = try accounts.save(credentials, id: id, activate: activate)
    try write(accounts)
    return key
  }

  private func write(_ accounts: CloudAccounts) throws {
    #if DEBUG && targetEnvironment(simulator)
      if ViewingCloudMock.isolated { fixture = accounts; return }
    #endif
    let values: [String: Any] = [
      kSecValueData as String: try JSONEncoder().encode(accounts),
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]
    let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
    if status == errSecItemNotFound {
      let item = query.merging(values) { _, new in new }
      guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw CloudIssue.storage }
    } else if status != errSecSuccess { throw CloudIssue.storage }
  }

  func delete(_ id: String) throws {
    var accounts = try read()
    accounts.remove(id)
    if !accounts.entries.isEmpty { try write(accounts); return }
    #if DEBUG && targetEnvironment(simulator)
      if ViewingCloudMock.isolated { fixture = CloudAccounts(); return }
    #endif
    let status = SecItemDelete(query as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else { throw CloudIssue.storage }
  }
}
