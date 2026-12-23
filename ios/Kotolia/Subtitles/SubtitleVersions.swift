import SwiftUI

struct TranslationSelection {
  let name: String
  let affected: Int
  let edited: Int

  init(studio: Record) {
    let versions = studio.list("versions")
    let selected = versions.firstIndex { $0.identifier == studio.s("translation") }
    name = selected.map { "\(versions.count - $0) · " + CoreFailure.label(versions[$0].s("name")) } ?? ""
    let rows = studio.list("rows").filter { !$0.s("translation").isEmpty }
    affected = rows.count
    edited = rows.filter { $0.n("edited") == 1 }.count
  }
}

struct CloudRebuildEstimate {
  let provider: String
  let keepingEdits: Int
  let includingEdits: Int
  let retries: Int

  init(studio: Record, target: String, profile: CloudProfile) {
    provider = profile.title + " · " + profile.modelID
    let rows = studio.list("rows")
    let version = studio.list("versions").first { $0.identifier == studio.s("translation") }
    let protected = version?.s("target_lang") == target
      ? rows.filter { $0.n("edited") == 1 && !$0.s("translation").isEmpty }.count : 0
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
  var studio: Record { store.studio }

  var body: some View {
    Menu("Subtitle versions") {
      Section("Subtitle source") {
        ForEach(store.subtitleSources) { source in
          Button { store.choose(source) } label: {
            if source.selected { Label(source.name, systemImage: "checkmark") } else { Text(source.name) }
          }
        }
      }
      let versions = studio.list("versions")
      if !versions.isEmpty {
        Section("translation") {
          ForEach(versions.indices, id: \.self) { i in
            let label = name(versions[i], number: versions.count - i)
            Button {
              store.update("studio", ["run": studio.s("run"), "translation": versions[i].identifier])
            } label: {
              if versions[i].identifier == studio.s("translation") { Label(label, systemImage: "checkmark") } else { Text(label) }
            }
          }
        }
      }
      if let deleteTranslation, !studio.s("translation").isEmpty {
        Button("Delete current translation", role: .destructive, action: deleteTranslation)
      }
      if let deleteOriginal { Button("Delete original version", role: .destructive, action: deleteOriginal) }
    }.accessibilityIdentifier("subtitles.versions")
  }

  private func name(_ entry: Record, number: Int) -> String {
    let lines = entry.n("contextLines")
    var label = "\(number) · " + CoreFailure.label(entry.s("name")) + " · " + SubtitleLanguage.title(entry.s("target_lang"))
    if lines > 0 { label += String(format: AppLanguage.text(" · Context %@"), String(lines)) }
    if entry.n("cloud") == 1 { label += " · " + AppLanguage.text("Cloud") }
    else if entry.n("cpuFallback") == 1 { label += AppLanguage.text(" · CPU fallback") }
    else { label += entry.n("metal") == 1 ? " · Metal GPU" : " · CPU" }
    if entry.n("customPrompt") == 1 { label += AppLanguage.text(" · Custom prompt") }
    if entry.s("status") == "partial" { label += AppLanguage.text(" (partial)") }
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
