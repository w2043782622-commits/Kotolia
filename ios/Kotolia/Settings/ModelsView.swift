import SwiftUI

extension LibraryStore {
  var providerName: String { cloudEnabled ? AppLanguage.text("Cloud") : AppLanguage.text("On device") }

  var resourceSummary: String {
    let provider = providerName
    if let download = packDownload {
      if download.verifying { return provider + " · " + AppLanguage.text("Verifying model…") }
      let status = download.paused ? AppLanguage.text("Paused") : "\(Int(download.fraction * 100))%"
      return provider + " · " + status
    }
    if models.isEmpty { return provider }
    let bytes = offlineResources.downloadBytes
    let status = bytes == 0 ? AppLanguage.text("Ready")
      : String(format: AppLanguage.text("%@ to download"), sizeLabel(bytes))
    return provider + " · " + status
  }
}

struct ModelsView: View {
  @EnvironmentObject private var store: LibraryStore
  @State private var cloudModel = ""

  private var selectedName: String {
    if store.cloudEnabled {
      return cloudModel.isEmpty ? store.providerName : store.providerName + " · " + cloudModel
    }
    let selected = store.modelID("translation")
    guard let model = store.models.first(where: { $0.identifier == selected }) else { return store.providerName }
    if model.n("ready") == 1 { return model.s("name").components(separatedBy: " (").first ?? model.s("name") }
    if let download = store.packDownload,
       store.setup(download.id)?.resources.models.contains(where: { $0.identifier == selected }) == true {
      return download.paused ? AppLanguage.text("Paused") : AppLanguage.text("Downloading…")
    }
    return AppLanguage.text("Not downloaded")
  }

  var body: some View {
    PageList {
      if store.models.isEmpty {
        ProgressView()
      } else {
        LocalSubtitleSetup()
      }
      Section {
        NavigationLink { TranslationModelsView() } label: {
          LabeledContent {
            Text(selectedName).lineLimit(2)
          } label: {
            Label("Translation model", systemImage: "character.bubble")
          }
        }.accessibilityIdentifier("resources.translators")
      }
      if !store.models.isEmpty {
        Section {
          NavigationLink {
            ModelCatalogView()
          } label: {
            LabeledContent {
              let installed = store.models.filter { $0.n("ready") == 1 }
              Text(installed.isEmpty ? AppLanguage.text("No models downloaded")
                   : sizeLabel(SubtitleResources(models: installed).totalBytes))
            } label: {
              Label("Downloaded models", systemImage: "internaldrive")
            }
          }.accessibilityIdentifier("resources.installed")
          NavigationLink { TranslationPerformance() } label: {
            Label("Translation performance", systemImage: "slider.horizontal.3")
          }.accessibilityIdentifier("resources.advanced")
          NavigationLink { ModelLicensesView() } label: {
            Label("Third-party licenses", systemImage: "doc.text")
          }.accessibilityIdentifier("resources.licenses")
        }
      }
    }
    .navigationTitle("Models and services")
    .navigationBarTitleDisplayMode(.inline)
    .task(id: store.cloudEnabled) {
      cloudModel = ""
      if store.cloudEnabled, let active = try? await CloudVault.shared.profile(), !Task.isCancelled {
        cloudModel = active.modelID
      }
    }
  }
}

private struct TranslationModelsView: View {
  @EnvironmentObject private var store: LibraryStore
  @State private var services: [SavedCloudModel] = []

  var body: some View {
    PageList {
      if let download = store.packDownload {
        Section { SubtitleDownloadStatus(download: download) }
      }
      Section("Cloud models") {
        ForEach(services) { service in
          NavigationLink { CloudSettings(id: service.id) } label: {
            HStack {
              VStack(alignment: .leading, spacing: 4) {
                Text(service.profile.title)
                Text(service.profile.modelID).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
              }
              Spacer()
              if service.selected && store.cloudEnabled {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint).accessibilityLabel("In use")
              }
            }
          }
        }
        NavigationLink { CloudSettings() } label: {
          Label("Add cloud model", systemImage: "plus").foregroundStyle(.tint)
        }.accessibilityIdentifier("resources.provider")
      }
      LocalTranslators()
    }
    .navigationTitle("Translation model")
    .navigationBarTitleDisplayMode(.inline)
    .task(id: store.cloudEnabled) {
      do {
        let saved = try await CloudVault.shared.models()
        if !Task.isCancelled { services = saved }
      } catch { store.note = CloudIssue.storage.localizedDescription }
    }
  }
}

private struct LocalTranslators: View {
  @EnvironmentObject private var store: LibraryStore
  @State private var pending: ModelSetup?

  var body: some View {
    let local = store.models.filter { $0.s("category") == "translation" && $0.n("unavailable") == 0 }
    if !local.isEmpty {
      Section("On-device translation") {
        ForEach(local, id: \.identifier) { model in
          if let plan = store.setup("select:" + model.identifier) {
            row(model, plan: plan)
          }
        }
      }
      .alert(pending?.resources.models.first?.s("name") ?? "",
             isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
             presenting: pending) { plan in
        Button(String(format: AppLanguage.text("Download and use · %@"), sizeLabel(plan.resources.downloadBytes))) {
          guard store.packDownload == nil else { return }
          store.useSetup(plan)
        }
        Button("Cancel", role: .cancel) {}
      } message: { plan in
        Text(String(format: AppLanguage.text("Requires %@ of storage. Translation switches to this model after verification."),
                    sizeLabel(plan.resources.additionalBytes)))
      }
    }
  }

  private func row(_ model: Record, plan: ModelSetup) -> some View {
    let ready = model.n("ready") == 1
    let active = ready && !store.cloudEnabled && store.modelID("translation") == model.identifier
    let badge: String
    switch model.identifier {
    case "hy-mt3-1.8b-q4_k_m": badge = AppLanguage.text("Recommended")
    case "qwen3.5-0.8b-q4_k_m": badge = AppLanguage.text("Lightweight")
    default: badge = AppLanguage.text("Higher memory usage")
    }
    let size = ready ? AppLanguage.text("Downloaded") + " · " + sizeLabel(model.installationSize)
      : sizeLabel(plan.resources.downloadBytes)
    return HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 4) {
        Text(model.s("name").components(separatedBy: " (").first ?? model.s("name"))
        Text(badge + " · " + size).font(.footnote).foregroundStyle(.secondary)
      }
      .padding(.vertical, 3)
      Spacer(minLength: 0)
      if active {
        Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint).accessibilityLabel("In use")
      } else {
        Button(ready ? AppLanguage.text("Use") : AppLanguage.text("Download")) {
          if ready { store.useSetup(plan) } else { pending = plan }
        }
        .disabled(store.hasActiveTask || store.packDownload != nil)
        .accessibilityIdentifier("translator." + model.identifier)
      }
    }
  }
}

private struct LocalSubtitleSetup: View {
  @EnvironmentObject private var store: LibraryStore

  private func kitDescription(_ resources: SubtitleResources) -> String {
    let translate = resources.models.contains { $0.s("category") == "translation" }
    if resources.models.contains(where: { $0.s("category") == "separation" }) {
      return translate
        ? AppLanguage.text("On-device recognition, voice separation and translation.")
        : AppLanguage.text("On-device recognition and voice separation.")
    }
    return translate ? AppLanguage.text("On-device recognition and translation")
      : AppLanguage.text("On-device recognition only")
  }

  var body: some View {
    let current = store.offlineResources
    Section {
      VStack(alignment: .leading, spacing: 12) {
        if let download = store.packDownload {
          SubtitleDownloadStatus(download: download)
        } else {
          HStack {
            Label("Recommended kit", systemImage: "captions.bubble")
              .font(.headline).accessibilityIdentifier("resources.recommended")
            Spacer()
            if current.missing.isEmpty {
              Label("Ready", systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(.tint)
            }
          }
          Text(kitDescription(current)).font(.subheadline).foregroundStyle(.secondary)
          if !current.missing.isEmpty {
            Text(String(format: AppLanguage.text("Additional storage after installation · %@"),
                        sizeLabel(current.additionalBytes)))
              .font(.footnote).foregroundStyle(.secondary)
            Button {
              store.prepareResources(current.missing)
            } label: {
              Text(String(format: AppLanguage.text("Download kit · %@"), sizeLabel(current.downloadBytes)))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
            .accessibilityIdentifier("applyModelPack").disabled(store.hasActiveTask)
          }
        }
      }.padding(.vertical, 6)
    }
  }
}

struct SubtitleDownloadStatus: View {
  let download: PackDownload
  @EnvironmentObject private var store: LibraryStore
  @State private var discarding = false

  private var title: String {
    if download.paused { return AppLanguage.text("Download paused") }
    return download.verifying ? AppLanguage.text("Verifying model…")
      : AppLanguage.text("Downloading subtitle resources…")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title).font(.headline)
      if download.id.hasPrefix("select:"), let model = store.setup(download.id)?.resources.models.first {
        Text(model.s("name")).font(.subheadline).foregroundStyle(.secondary)
      }
      ProgressView(value: download.fraction)
      Text("\(Int(download.fraction * 100))% · \(sizeLabel(download.bytes)) / \(sizeLabel(download.total))")
        .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
      if download.paused {
        let request = store.resumedSetup(download)
        if let request {
          Text(request.resources.missing.map { $0.s("name") }.joined(separator: " · "))
            .font(.footnote).foregroundStyle(.secondary)
        } else {
          Text("This download is no longer needed for your current setup.")
            .font(.footnote).foregroundStyle(.secondary)
        }
        HStack {
          if let request {
            Button("Resume") { store.resumeSetup(request, for: download) }
              .accessibilityIdentifier("resumePack")
          }
          Button("Discard", role: .destructive) { discarding = true }
        }.disabled(store.hasActiveTask)
      } else if !download.verifying {
        Button("Pause") { store.cancel() }.accessibilityIdentifier("pausePack")
      }
    }
    .buttonStyle(.bordered)
    .confirmationDialog("Discard this download?", isPresented: $discarding, titleVisibility: .visible) {
      Button("Discard", role: .destructive) { store.discardPausedSetup() }
    } message: {
      Text("Downloaded models and your settings will be kept.")
    }
  }
}
