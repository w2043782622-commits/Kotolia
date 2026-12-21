import SwiftUI
import UniformTypeIdentifiers

struct StudioBar: View {
  let media: Record
  let time: Int
  @Binding var mode: String
  let add: () -> Void
  @EnvironmentObject var store: LibraryStore
  @AppStorage("language") var language = "auto"
  @AppStorage("style") var style = "natural"
  @State private var importing = false
  @State private var removing = false
  @State private var removeTranslation = false
  @State private var adjusting = false
  @State private var offset = 0
  @State private var translation = false
  @State private var resumingOriginal = false
  @State private var intent = TranslationIntent.pending
  @State private var prompt = false
  @State private var generation = false
  @State private var confirmAll = false
  @State private var estimate: CloudRebuildEstimate?
  @State private var estimating = false
  @State private var clearSelection: TranslationSelection?
  @State private var share: ShareFile?
  var studio: Record { store.studio }
  var empty: Bool { store.timeline.rows.isEmpty }
  var online: Bool { media.s("kind") == "online_stream" }
  private var missing: [Record] {
    resumingOriginal ? store.playbackRequirements(translate: store.canAutoTranslate)
      : store.inferenceRequirements(translation, intent: intent)
  }

  private func resumeOriginal() {
    guard !store.hasActiveTask else { return }
    resumingOriginal = true
    if store.playbackRequirements(translate: store.canAutoTranslate).isEmpty {
      store.listen(time, store.canAutoTranslate, [], local: !online, foreignOnly: true)
    } else { generation = true }
  }

  func start(_ translate: Bool, intent: TranslationIntent = .pending) {
    guard !store.hasActiveTask else { return }
    translation = translate
    resumingOriginal = false
    self.intent = intent
    if store.inferenceRequirements(translate, intent: intent).isEmpty {
      store.infer(translate, language, style, intent: intent)
    } else if translate { prompt = true } else { generation = true }
  }

  private func confirmRebuild() {
    guard !store.hasActiveTask, !estimating else { return }
    estimate = nil
    guard store.cloudEnabled else { confirmAll = true; return }
    let run = studio.s("run")
    let translation = studio.s("translation")
    estimating = true
    Task {
      defer { estimating = false }
      do {
        guard let profile = try await CloudVault.shared.profile() else { throw CloudIssue.credential }
        guard store.cloudEnabled, store.id == media.identifier, !store.hasActiveTask,
              studio.s("run") == run, studio.s("translation") == translation else { return }
        estimate = CloudRebuildEstimate(studio: studio, target: store.translationTarget, profile: profile)
        confirmAll = true
      } catch {
        store.note = ((error as? CloudIssue) ?? .storage).localizedDescription
      }
    }
  }

  func export(_ format: String) {
    let args: Record = [
      "id": media.identifier, "format": format, "mode": mode, "run": studio.s("run"),
      "translation": studio.s("translation"),
    ]
    store.launch {
      let text = try await Core.call("export", args).s("content")
      let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      let url = dir.appending(path: "Kotolia." + format)
      try text.write(to: url, atomically: true, encoding: .utf8)
      share = ShareFile(url: url)
    }
  }
  private var primary: some View {
    HStack(spacing: 8) {
      if let download = store.playbackDownload {
        PlaybackResourceStatus(download: download)
      } else if store.captionActive {
        CaptionProgressView(time: time)
        Spacer(minLength: 0)
        StopCaptions()
          .disabled(store.stopping)
          .buttonStyle(.bordered).accessibilityIdentifier("subtitles.stop")
      } else if store.cloudRetryCount > 0 && !empty {
        Text(String(format: AppLanguage.text("%@ lines left to retry"), String(store.cloudRetryCount)))
          .font(.subheadline).monospacedDigit()
        Spacer(minLength: 0)
        Button("Retry") { start(true) }.buttonStyle(.bordered)
          .disabled(store.hasActiveTask).accessibilityIdentifier("subtitles.retry")
      } else if online && (empty || studio.n("watch") == 1) {
        OnlineButton(time: time)
        Spacer(minLength: 0)
      } else if empty {
        Button("Create subtitles") { start(false) }
          .buttonStyle(.borderedProminent).disabled(store.hasActiveTask)
          .accessibilityIdentifier("subtitles.generate")
        Spacer(minLength: 0)
      } else {
        let done = studio.n("translated"), required = studio.n("required")
        VStack(alignment: .leading, spacing: 1) {
          Text("Subtitles").font(.headline)
          if required > 0 && done > 0 {
            Text(CaptionProgress.lineCount(done, required)).font(.caption.monospacedDigit())
              .foregroundStyle(.secondary)
          }
        }
        Spacer(minLength: 0)
        if studio.n("watch") == 1 && !store.canAutoTranslate {
          Button("Resume transcription", action: resumeOriginal)
            .buttonStyle(.bordered).disabled(store.hasActiveTask)
            .accessibilityIdentifier("subtitles.resumeSource")
        } else if done < required || studio.n("watch") == 1 {
          Button(done > 0 ? AppLanguage.text("Continue translation") : AppLanguage.text("Translate")) {
            start(true)
          }.buttonStyle(.bordered).disabled(store.hasActiveTask)
            .accessibilityIdentifier("subtitles.translate")
        }
      }
      options
    }
  }

  private var options: some View {
    Menu {
      if !store.pictureCues.isEmpty {
        Button("Return to text subtitles") { store.pictureCues = [] }
      }
      ForEach(store.sourceTracks.indices, id: \.self) { index in
        let track = store.sourceTracks[index]
        let label = track.n("picture") == 1 ? AppLanguage.text("Picture subtitles") : AppLanguage.text("Video subtitles")
        Button([label, track.s("language"), String(index + 1)].filter { !$0.isEmpty }.joined(separator: " · ")) {
          store.chooseTrack(track)
        }.disabled(store.hasActiveTask)
      }
      if online && !store.media.contains(where: { $0.identifier == media.identifier }) {
        Button("Add to library") { store.change("saveMedia", ["id": media.identifier]) }
      }
      if !empty { SubtitleModePicker(mode: $mode) }
      if online, let url = try? webURL(media.s("url")) {
        if let session = store.saving, session.source == url {
          if session.completed { Text("Saved to library") }
          else { Button(String(format: AppLanguage.text("Pause download · %@%%"), String(store.downloadPercent))) { session.worker?.cancel() } }
        } else {
          Button("Download") { store.downloadVideo(url, title: media.s("title"), position: time, play: true) }
        }
      }
      if !empty {
        Section {
          if studio.n("watch") == 1 && (online || !store.canAutoTranslate) {
            Button("Translate subtitles") { start(true) }
          }
          if !online && studio.n("watch") == 1 && store.cloudRetryCount > 0 {
            Button("Resume transcription", action: resumeOriginal)
          }
          Button("Retranslate all", action: confirmRebuild).disabled(estimating)
            .accessibilityIdentifier("subtitles.retranslateAll")
          if !studio.s("translation").isEmpty {
            Button("Clear current translation", role: .destructive) {
              clearSelection = TranslationSelection(studio: studio)
            }.accessibilityIdentifier("subtitles.clearTranslation")
          }
        }.disabled(store.hasActiveTask)
      }
      Section {
        Button("Import SRT") { importing = true }
          .accessibilityIdentifier("subtitles.import")
        Button("Add a line", action: add)
        if !empty {
          Button("Generate a new version from audio") { start(false) }
          SubtitleVersions(deleteOriginal: { removing = true }, deleteTranslation: { removeTranslation = true })
          Button("Adjust timing") {
            offset = studio.n("offset")
            adjusting = true
          }
        }
      }.disabled(store.hasActiveTask)
      if !empty {
        Menu("Export subtitles") {
          Button("SRT") { export("srt") }
          Button("ASS") { export("ass") }
        }
      }
      if store.hasActiveTask { Text("Stop the current task to edit subtitles.") }
    } label: {
      Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44)
    }.accessibilityLabel("Subtitle options").accessibilityIdentifier("subtitles.more")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      primary
      if !media.s("preview").isEmpty && store.saving?.endpoint == media.s("preview") && store.downloadPercent < 100 {
        Text(String(format: AppLanguage.text("Video download · %@%%"), String(store.downloadPercent)))
          .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
      }
    }.padding(.horizontal, 12).padding(.vertical, 5)
      .confirmationDialog("Retranslate all?", isPresented: $confirmAll, titleVisibility: .visible) {
        Button("Keep my edits") { start(true, intent: .all(preserveEdits: true)) }
        Button("Translate edited lines too") { start(true, intent: .all(preserveEdits: false)) }
        Button("Cancel", role: .cancel) {}
      } message: {
        if let estimate { Text(estimate.message) }
        else { Text("Creates a new translation. You can switch back to earlier versions.") }
      }
      .alert("Clear current translation?", isPresented: Binding(
        get: { clearSelection != nil }, set: { if !$0 { clearSelection = nil } }
      ), presenting: clearSelection) { _ in
        Button("Clear", role: .destructive) { store.update("clearTranslation") }
          .disabled(store.hasActiveTask)
        Button("Cancel", role: .cancel) {}
      } message: { selection in
        Text(String(format: AppLanguage.text("Version %@ contains %@ translated lines, including %@ edits. Originals and other versions stay. Automatic translation will pause."), selection.name, String(selection.affected), String(selection.edited)))
      }
      .generationDialog(isPresented: $generation,
                        title: resumingOriginal || translation ? AppLanguage.text("Resume transcription") : AppLanguage.text("Create subtitles"),
                        online: online,
                        missing: missing, enabled: !store.hasActiveTask) {
        if resumingOriginal { store.listen(time, store.canAutoTranslate, missing, local: !online, foreignOnly: true) }
        else { store.infer(translation, language, style, intent: intent) }
      }
      .alert("Download offline models?", isPresented: $prompt) {
        Button("Download and start") {
          store.infer(translation, language, style, intent: intent)
        }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text(String(format: AppLanguage.text("First use requires a %@ download. Wi-Fi is recommended."), sizeLabel(SubtitleResources(models: missing).downloadBytes)))
      }
      .alert("Delete current translation?", isPresented: $removeTranslation) {
        Button("Delete", role: .destructive) {
          store.update("deleteTranslation", ["translation": studio.s("translation")])
        }
        Button("Cancel", role: .cancel) {}
      }
      .alert("Delete this version and its translations?", isPresented: $removing) {
        Button("Delete", role: .destructive) { store.update("deleteRun", ["run": studio.s("run")]) }
        Button("Cancel", role: .cancel) {}
      }
      .actionDialog(isPresented: $adjusting, title: AppLanguage.text("Subtitle timing"),
                    confirm: AppLanguage.text("Apply"), action: {
        store.update("offset", ["run": studio.s("run"), "offset": offset])
      }) {
        Stepper(
          String(format: AppLanguage.text("%+.1f s"), Double(offset) / 1000), value: $offset,
          in: -3_600_000...3_600_000, step: 100)
        Button("Reset") { offset = 0 }
      }
      .sheet(item: $share) { item in ShareSheet(url: item.url) }
      .subtitleImporter(isPresented: $importing, mediaID: media.identifier, store: store)
  }
}

extension View {
  func subtitleImporter(isPresented importing: Binding<Bool>, mediaID: String, store: LibraryStore) -> some View {
    fileImporter(
        isPresented: importing,
        allowedContentTypes: [UTType(filenameExtension: "srt") ?? .data, .plainText]
      ) { result in
        store.launch {
          let url = try result.get()
          let content = try await Task.detached {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 < 16_000_000 else {
              throw Problem(AppLanguage.text("Subtitle file is too large"))
            }
            return try String(contentsOf: url, encoding: .utf8)
          }.value
          if store.id == mediaID { store.update("import", ["content": content]) }
        }
      }
  }
}
private struct ShareFile: Identifiable {
  let url: URL
  let id = UUID()
}
private struct ShareSheet: UIViewControllerRepresentable {
  let url: URL
  func makeUIViewController(context: Context) -> UIActivityViewController {
    let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
    sheet.completionWithItemsHandler = { _, _, _, _ in
      try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }
    return sheet
  }
  func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
