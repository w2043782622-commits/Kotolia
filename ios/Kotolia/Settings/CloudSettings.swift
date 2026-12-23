import SwiftUI

struct CloudSettings: View {
  @EnvironmentObject private var store: LibraryStore
  @Environment(\.dismiss) private var dismiss
  @State private var editingID: String?
  @State private var selected = false
  private var active: Bool { selected && store.cloudEnabled }

  init(id: String? = nil) {
    _editingID = State(initialValue: id)
  }

  @State private var profile = CloudProfile()
  @State private var saved: CloudProfile?
  @State private var key = ""
  @State private var ready = false
  @State private var confirmation: Confirmation?
  @State private var task: Task<Void, Never>?
  @State private var testing = false
  @State private var models: ModelChoices?

  private enum Confirmation: Identifiable, Hashable {
    case enable, test, remove, models(URL)
    var id: Self { self }
  }

  private var canReuseKey: Bool {
    guard let saved, saved.provider == profile.provider,
          let previous = try? saved.destination(), let current = try? profile.destination()
    else { return false }
    return previous == current
  }

  private var changed: Bool { saved != profile || !key.isEmpty }
  private var usable: Bool { task == nil && ready && (canReuseKey || !key.isEmpty) }

  var body: some View {
    PageForm {
      Section {
        Toggle("Use this cloud model", isOn: Binding(
          get: { active },
          set: { value in
            if value { confirmation = .enable }
            else {
              cancelTest()
              store.setCloudEnabled(false)
            }
          }
        ))
        .disabled((task != nil && !testing) || (!active && !usable))
        .accessibilityIdentifier("cloud.enabled")
      } footer: {
        Text("Speech recognition stays on your device. Cloud translation sends subtitle text to your selected service and may cost money.")
      }
      if ready {
        connection
        Section {
          NavigationLink { CloudOptionsView(options: $profile.options) } label: {
            Label("Translation options", systemImage: "slider.horizontal.3")
          }.accessibilityIdentifier("cloud.options")
        }.disabled(task != nil)
        if !active && changed {
          Section {
            Button("Save without enabling") { run { try await save(activate: false) } }
              .disabled(!usable).accessibilityIdentifier("cloud.saveOnly")
          }
        }
        if saved != nil {
          Section {
            Button("Delete service and key", role: .destructive) { confirmation = .remove }
              .accessibilityIdentifier("cloud.delete")
          }.disabled(task != nil)
        }
      } else {
        ProgressView()
      }
    }
    .scrollDismissesKeyboard(.interactively)
    .navigationTitle(editingID == nil ? AppLanguage.text("Add cloud model") : AppLanguage.text("Edit cloud model"))
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        if testing {
          Button("Cancel") { cancelTest() }
        } else if task != nil {
          ProgressView()
        } else if changed || !active {
          Button(active ? AppLanguage.text("Save") : AppLanguage.text("Enable")) {
            confirmation = .enable
          }.disabled(!usable).accessibilityIdentifier("cloud.save")
        }
      }
    }
    .alert(item: $confirmation) { action in
      switch action {
      case .enable:
        return Alert(
          title: Text("Use cloud translation?"),
          message: Text(String(format: AppLanguage.text("Send original subtitles, up to %@ previous lines, translation instructions and request options to %@. Charges may apply. Video, audio and voice data stay on this device."),
                              String(store.translationContext), destination)),
          primaryButton: .default(Text("Confirm")) { run { try await save(activate: true) } }, secondaryButton: .cancel())
      case .test:
        return Alert(
          title: Text("Test connection?"),
          message: Text(String(format: AppLanguage.text("Send one sample sentence and your request options to %@. No subtitles or custom prompt will be sent. Charges may apply."), destination)),
          primaryButton: .default(Text("Test")) { run(testing: true) { try await test() } }, secondaryButton: .cancel())
      case .models(let url):
        return Alert(
          title: Text("Fetch models?"),
          message: Text(String(format: AppLanguage.text("Send your API key to %@ to fetch the available models? This request contains no subtitles."), url.absoluteString)),
          primaryButton: .default(Text("Fetch models")) {
            run(testing: true) { try await loadModels(confirmed: url) }
          }, secondaryButton: .cancel())
      case .remove:
        return Alert(
          title: Text("Delete service and key?"),
          message: Text("Saved subtitles and translations will stay on this device."),
          primaryButton: .destructive(Text("Delete")) { run { try await remove() } }, secondaryButton: .cancel())
      }
    }
    .sheet(item: $models) { choices in
      ModelChooser(choices: choices, current: $profile.model)
        .presentationDetents([.medium, .large])
    }
    .task {
      guard !ready else { return }
      do {
        if let editingID {
          guard let loaded = try await CloudVault.shared.models().first(where: { $0.id == editingID }) else {
            throw CloudIssue.storage
          }
          profile = loaded.profile
          saved = loaded.profile
          selected = loaded.selected
        }
      } catch { store.note = CloudIssue.storage.localizedDescription; dismiss(); return }
      ready = true
    }
    .onDisappear(perform: cancelTest)
  }

  private var destination: String {
    let host = (try? profile.destination().host) ?? ""
    return profile.title + (host.isEmpty ? "" : " (\(host))")
  }

  private var connection: some View {
    Section {
      Picker("Service", selection: $profile.provider) {
        ForEach(CloudProvider.allCases, id: \.self) { provider in Text(provider.title).tag(provider) }
      }
      .accessibilityIdentifier("cloud.provider")
      .onChange(of: profile.provider) { _ in key = ""; models = nil }
      if profile.provider == .compatible {
        TextField("Service name (optional)", text: $profile.displayName).accessibilityIdentifier("cloud.name")
        TextField("HTTPS service URL", text: $profile.endpoint)
          .keyboardType(.URL).accessibilityIdentifier("cloud.endpoint")
          .onChange(of: profile.endpoint) { _ in key = ""; models = nil }
        TextField("Model ID", text: $profile.model).accessibilityIdentifier("cloud.model")
      } else {
        LabeledContent("Model ID", value: profile.modelID)
      }
      SecureField(canReuseKey ? AppLanguage.text("API key saved · Enter to replace") : AppLanguage.text("API key"), text: $key)
        .textContentType(.password).accessibilityLabel("API key").accessibilityIdentifier("cloud.apiKey")
      if profile.provider == .compatible {
        Button("Fetch models") {
          guard let url = try? profile.modelsURL() else {
            store.note = CloudIssue.profile.localizedDescription
            return
          }
          confirmation = .models(url)
        }.disabled(!usable || profile.endpoint.isEmpty).accessibilityIdentifier("cloud.models")
      }
      Button("Test connection") { confirmation = .test }
        .disabled(!usable).accessibilityIdentifier("cloud.test")
    } header: {
      Text("Connection")
    } footer: {
      if profile.provider == .compatible {
        Text("Use an HTTPS base URL or the full chat completions URL. A new address requires a new key.")
      } else {
        Text("Keys are kept in this device’s Keychain.")
      }
    }
    .disabled(task != nil)
    .textInputAutocapitalization(.never)
    .autocorrectionDisabled()
  }

  private func cancelTest() {
    if testing { task?.cancel() }
  }

  private func run(testing: Bool = false, _ operation: @escaping @MainActor () async throws -> Void) {
    guard task == nil else { return }
    self.testing = testing
    task = Task {
      defer { task = nil; self.testing = false }
      do { try await operation() }
      catch {
        if !Task.isCancelled { store.note = ((error as? CloudIssue) ?? .unsupported).localizedDescription }
      }
    }
  }

  private func save(activate: Bool) async throws {
    _ = try await profile.validate()
    let credentials = try await CloudVault.shared.credentials(for: profile, key: key, id: editingID)
    // Confirmed writes and their consent change are indivisible from the UI.
    // Leaving this page only cancels optional network checks.
    editingID = try await CloudVault.shared.save(credentials, id: editingID, activate: activate)
    saved = profile
    key = ""
    if activate {
      selected = true
      store.setCloudEnabled(true)
    }
    store.note = activate ? AppLanguage.text("Cloud translation enabled") : AppLanguage.text("Cloud model saved")
  }

  private func test() async throws {
    let credentials = try await CloudVault.shared.credentials(for: profile, key: key, id: editingID)
    let client = try await CloudClient(credentials: credentials)
    try await client.test()
    try Task.checkCancellation()
    store.note = AppLanguage.text("Connection successful")
  }

  private func loadModels(confirmed: URL) async throws {
    let credentials = try await CloudVault.shared.credentials(for: profile, key: key, id: editingID)
    guard try credentials.profile.modelsURL() == confirmed else { throw CloudIssue.profile }
    let names = try await CloudModelList.fetch(credentials)
    try Task.checkCancellation()
    guard try profile.modelsURL() == confirmed else { return }
    models = ModelChoices(names: names)
  }

  private func remove() async throws {
    guard let editingID else { return }
    try await CloudVault.shared.delete(editingID)
    if active { store.setCloudEnabled(false) }
    dismiss()
    saved = nil
    key = ""
    profile = CloudProfile()
    store.note = AppLanguage.text("Service and key deleted")
  }
}

private struct ModelChoices: Identifiable {
  let id = UUID()
  let names: [String]
}

private struct ModelChooser: View {
  let choices: ModelChoices
  @Binding var current: String
  @Environment(\.dismiss) private var dismiss
  @State private var query = ""

  var body: some View {
    NavigationStack {
      let matches = choices.names.filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) }
      PageList {
        if matches.isEmpty { Text("No matching models").foregroundStyle(.secondary) }
        ForEach(matches.indices, id: \.self) { index in
          let name = matches[index]
          Button {
            current = name
            dismiss()
          } label: {
            HStack {
              Text(verbatim: name).foregroundStyle(.primary).multilineTextAlignment(.leading)
              Spacer()
              if current == name { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
            .frame(minHeight: 44).contentShape(Rectangle())
          }
          .buttonStyle(.plain).accessibilityIdentifier("cloud.modelChoice.\(index)")
          .accessibilityAddTraits(current == name ? .isSelected : [])
        }
      }
      .searchable(text: $query, prompt: "Model ID")
      .navigationTitle("Model ID").navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
      }
    }
  }
}

private struct CloudOptionsView: View {
  @Binding var options: CloudOptions
  private var validJSON: Bool { (try? options.requestFields()) != nil }

  var body: some View {
    PageForm {
      Section {
        Stepper(value: $options.concurrency, in: 1...8) {
          LabeledContent("Concurrent requests", value: String(options.concurrency))
        }.accessibilityIdentifier("cloud.concurrency")
        Stepper(value: $options.retries, in: 0...5) {
          LabeledContent("Retries", value: String(options.retries))
        }.accessibilityIdentifier("cloud.retries")
        Toggle("Thinking", isOn: $options.thinking).accessibilityIdentifier("cloud.thinking")
      } footer: {
        Text("Each request translates one line. Thinking requires service support and can increase latency and cost.")
      }
      Section {
        TextField("{}", text: $options.extra, axis: .vertical)
          .font(.body.monospaced()).textInputAutocapitalization(.never).autocorrectionDisabled()
          .lineLimit(3...8).accessibilityIdentifier("cloud.extra")
        if !validJSON { Text("Check the JSON object and input length.").foregroundStyle(.red) }
      } header: { Text("Custom request parameters") }
        footer: {
          Text("Use a JSON object. Keep credentials, messages, model selection and tools out of this field. Save changes on the provider page.")
        }
    }
    .navigationTitle("Translation options").navigationBarTitleDisplayMode(.inline)
    .scrollDismissesKeyboard(.interactively)
  }
}
