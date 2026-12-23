import SwiftUI

struct TranslationSelection {
  let name: String
  let affected: Int
  let edited: Int

  init(snapshot: SubtitleSnapshot) {
    let versions = snapshot.version.translations
    let selected = versions.firstIndex { $0.identifier == snapshot.version.translation }
    name = selected.map { "\(versions.count - $0) · " + CoreFailure.label(versions[$0].name) } ?? ""
    let rows = snapshot.timeline.rows.filter { !$0.translation.isEmpty }
    affected = rows.count
    edited = rows.filter { $0.edited }.count
  }
}

struct CloudRebuildEstimate {
  let provider: String
  let keepingEdits: Int
  let includingEdits: Int
  let retries: Int

  init(snapshot: SubtitleSnapshot, target: String, profile: CloudProfile) {
    provider = profile.title + " · " + profile.modelID
    let rows = snapshot.timeline.rows
    let version = snapshot.version.translations.first { $0.identifier == snapshot.version.translation }
    let protected = version?.target == target
      ? rows.filter { $0.edited && !$0.translation.isEmpty }.count : 0
    keepingEdits = rows.count - protected
    includingEdits = rows.count
    retries = profile.options.retries
  }

  var message: String {
    String(format: AppLanguage.text("With %@, keeping edits takes about %@ requests. Including edits takes %@. Each request may retry up to %@ times. Your provider sets the fees. Earlier versions stay available."),
           provider, String(keepingEdits), String(includingEdits), String(retries))
  }
}

/// Everything the lines can be switched to: where they come from first, then the translations of that source.
struct SubtitleVersions: View {
  let store: LibraryStore
  var deleteOriginal: (() -> Void)?
  var deleteTranslation: (() -> Void)?
  var snapshot: SubtitleSnapshot { store.subtitleSnapshot }

  var body: some View {
    Menu("Subtitle versions") {
      Section("Subtitle source") {
        ForEach(store.subtitleSources) { source in
          Button { store.choose(source) } label: {
            if source.selected { Label(source.name, systemImage: "checkmark") } else { Text(source.name) }
          }
        }
      }
      let versions = snapshot.version.translations
      if !versions.isEmpty {
        Section("translation") {
          ForEach(versions.indices, id: \.self) { i in
            let label = name(versions[i], number: versions.count - i)
            Button {
              store.selectSubtitleVersion(run: snapshot.version.run, translation: versions[i].identifier)
            } label: {
              if versions[i].identifier == snapshot.version.translation { Label(label, systemImage: "checkmark") } else { Text(label) }
            }
          }
        }
      }
      if let deleteTranslation, !snapshot.version.translation.isEmpty {
        Button("Delete current translation", role: .destructive, action: deleteTranslation)
      }
      if let deleteOriginal { Button("Delete original version", role: .destructive, action: deleteOriginal) }
    }.accessibilityIdentifier("subtitles.versions")
  }

  private func name(_ entry: TranslationVersion, number: Int) -> String {
    let lines = entry.contextLines
    var label = "\(number) · " + CoreFailure.label(entry.name) + " · " + SubtitleLanguage.title(entry.target)
    if lines > 0 { label += String(format: AppLanguage.text(" · Context %@"), String(lines)) }
    if entry.cloud { label += " · " + AppLanguage.text("Cloud") }
    else if entry.cpuFallback { label += AppLanguage.text(" · CPU fallback") }
    else { label += entry.metal ? " · Metal GPU" : " · CPU" }
    if entry.customPrompt { label += AppLanguage.text(" · Custom prompt") }
    if entry.partial { label += AppLanguage.text(" (partial)") }
    return label
  }
}

struct SubtitleModePicker: View {
  @Binding var mode: String

  var body: some View {
    Picker("Subtitle display", selection: $mode) {
      Text("Bilingual").tag("bilingual")
      Text("Original").tag("original")
      Text("translation").tag("translation")
      Text(AppLanguage.text("Off")).tag("hidden")
    }.pickerStyle(.menu)
  }
}
