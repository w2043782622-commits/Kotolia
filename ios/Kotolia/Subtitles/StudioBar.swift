import SwiftUI
import UniformTypeIdentifiers

struct StudioBar: View {
  let media: MediaRecord
  let time: Int
  @Binding var mode: String
  @Binding var cursor: SubtitleCursor
  let add: () -> Void
  @EnvironmentObject var store: LibraryStore
  @AppStorage(.language) var language: String
  @AppStorage(.style) var style: String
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
  var empty: Bool { store.timeline.rows.isEmpty }
  var online: Bool { media.stream }
  private var missing: [ModelRecord] {
    resumingOriginal ? store.playbackRequirements(translate: store.canAutoTranslate)
      : store.inferenceRequirements(translation, intent: intent)
  }

  private func resumeOriginal() {
    guard !store.hasActiveTask else { return }
    resumingOriginal = true
    if store.playbackRequirements(translate: store.canAutoTranslate).isEmpty {
      store.listen(CaptionStart(position: time, bilingual: store.canAutoTranslate, local: !online))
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
    let run = store.subtitleVersion.run
    let translation = store.subtitleVersion.translation
    estimating = true
    Task {
      defer { estimating = false }
      do {
        guard let profile = try await CloudVault.shared.profile() else { throw CloudIssue.credential }
        guard store.cloudEnabled, store.id == media.id, !store.hasActiveTask,
              store.subtitleVersion.run == run, store.subtitleVersion.translation == translation else { return }
        estimate = CloudRebuildEstimate(snapshot: store.subtitleSnapshot, target: store.translationTarget, profile: profile)
        confirmAll = true
      } catch {
        store.note = ((error as? CloudIssue) ?? .storage).localizedDescription
      }
    }
  }

  func export(_ format: String) {
    let version = store.subtitleVersion
    let command = CoreCommand.export(media.id, format: format, mode: mode, run: version.run, translation: version.translation)
    store.launch {
      let text = try await Core.call(command).s("content")
      let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      let url = dir.appending(path: "Kotolia." + format)
      try text.write(to: url, atomically: true, encoding: .utf8)
      share = ShareFile(url: url)
    }
  }
  /// The offer to translate stands where the languages are switched afterwards.
  private var offersTranslation: Bool {
    !empty && !store.timeline.bilingual && !store.captionActive && store.playbackDownload == nil && !store.subtitleVersion.resumable &&
      store.subtitleSnapshot.translatedCount < store.subtitleSnapshot.requiredCount && store.cloudRetryCount == 0
  }

  private var header: some View {
    HStack(spacing: 8) {
      if store.timeline.bilingual { LanguageSwitch(mode: $mode) }
      else { Text(empty ? AppLanguage.text("Subtitles") : AppLanguage.text("Lines")).font(.title2.weight(.bold)).padding(.leading, 4) }
      Spacer(minLength: 0)
      if offersTranslation {
        Button { start(true) } label: {
          Label("Translate", systemImage: "translate").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            .padding(.horizontal, 14).frame(minHeight: 38).background(.white.opacity(0.14), in: Capsule())
            .frame(minHeight: 44).contentShape(Rectangle())
        }.disabled(store.hasActiveTask).accessibilityIdentifier("subtitles.translate")
      }
      if !empty { find }
      options
    }
    .buttonStyle(PressStyle())
  }

  private var find: some View {
    let restore = !cursor.searching && !cursor.previousQuery.isEmpty
    return Button {
      if restore { cursor.restore() } else { cursor.searching.toggle() }
    } label: {
      Image(systemName: restore ? "clock.arrow.circlepath" : cursor.searching ? "xmark" : "magnifyingglass")
        .font(.body.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
    }
    .accessibilityLabel(restore ? AppLanguage.text("Restore search") : cursor.searching ? AppLanguage.text("Close search")
      : AppLanguage.text("Find subtitles"))
    .accessibilityIdentifier(restore ? "subtitles.restoreSearch" : "subtitles.find")
  }

  /// A finished script needs no caption about itself.
  @ViewBuilder private var status: some View {
    let done = store.subtitleSnapshot.translatedCount, required = store.subtitleSnapshot.requiredCount
    let partial = store.subtitleVersion.resumable
    if let download = store.playbackDownload {
      PlaybackResourceStatus(download: download).statusCard()
    } else if store.captionActive {
      HStack(spacing: 12) {
        ListeningBars()
        CaptionProgressView()
        Spacer(minLength: 0)
        // Lines already translated are kept, so this one only takes a rest.
        StopCaptions(title: store.captionsCanRest ? "Pause" : "Stop").disabled(store.stopping).buttonStyle(.bordered).accessibilityIdentifier("subtitles.stop")
      }.statusCard()
    } else if store.cloudRetryCount > 0 && !empty {
      HStack {
        Text(String(format: AppLanguage.text("%@ lines left to retry"), String(store.cloudRetryCount))).font(.subheadline).monospacedDigit()
        Spacer(minLength: 0)
        Button("Retry") { start(true) }.buttonStyle(.bordered)
          .disabled(store.hasActiveTask).accessibilityIdentifier("subtitles.retry")
      }.statusCard()
    } else if partial && (online || empty || !store.canAutoTranslate) {
      RestCard(title: AppLanguage.text("Subtitles paused"), detail: planned, amount: heard, action: AppLanguage.text("Continue"),
               identifier: "subtitles.resumeSource", resume: resumeOriginal)
    } else if !empty && !offersTranslation && !store.timeline.dual && (done < required || partial) {
      RestCard(title: AppLanguage.text(partial ? "Subtitles paused" : "Translation paused"),
               detail: partial ? planned : CaptionProgress.lineCount(done, required),
               amount: partial ? heard : Double(done) / Double(max(1, required)), action: AppLanguage.text("Continue"),
               identifier: "subtitles.translate") { start(true) }
    }
  }

  private var heard: Double { Double(store.subtitleSnapshot.recognizedMs) / Double(max(1, store.subtitleSnapshot.plannedMs)) }
  private var planned: String {
    store.subtitleSnapshot.plannedMs > 0 ? timeLabel(store.subtitleSnapshot.recognizedMs) + " / " + timeLabel(store.subtitleSnapshot.plannedMs) : ""
  }

  @ViewBuilder private var beginning: some View {
    // Nothing can be said about a film's subtitles before they have been looked for.
    if empty && store.subtitleSnapshot.isLoaded && !store.subtitleVersion.resumable && !store.captionActive && store.playbackDownload == nil {
      let hint = !store.pictureCues.isEmpty
        ? AppLanguage.text("These subtitles are pictures and appear on the film itself. Create subtitles to read and translate them line by line.")
        : store.subtitleSnapshot.heardNothing ? AppLanguage.text("No one was heard speaking in this video. If someone does, choose the video language in Settings and try again.")
        : online ? AppLanguage.text("Start transcription or import subtitles")
        : AppLanguage.text("Create or import subtitles, then tap a line to jump to it.")
      ScrollView {
        EmptyScript(hint: hint, enabled: !store.hasActiveTask, load: { importing = true }) {
          if online { OnlineButton(time: time).buttonStyle(RoomButton()) }
          else {
            Button { start(false) } label: { Label(store.subtitleSnapshot.heardNothing ? "Try again" : "Create subtitles", systemImage: "sparkles") }
              .buttonStyle(RoomButton()).disabled(store.hasActiveTask).accessibilityIdentifier("subtitles.generate")
          }
        }
      }.scrollBounceBehavior(.basedOnSize)
    } else if empty { Spacer(minLength: 0) }
  }

  /// Everything the menu shows, so that it is only built again when one of them changes.
  private var shown: [String] {
    let session = store.saving
    return [mode, "\(empty)", "\(estimating)", "\(store.hasActiveTask)", "\(store.canAutoTranslate)", "\(store.cloudRetryCount)",
            store.subtitleVersion.run, store.subtitleVersion.translation, "\(store.subtitleVersion.resumable ? 1 : 0)", "\(store.subtitleSnapshot.offsetMs)",
            session.map { "\($0.completed) \(store.downloadPercent)" } ?? "", media.id, "\(store.media.count)"]
      + store.subtitleSources.map { "\($0.id) \($0.name) \($0.selected)" } + store.subtitleVersion.translations.map(\.identifier)
  }

  private var options: some View { Steady(shown) { menu } }

  private var menu: some View {
    Menu {
      if online && !store.media.contains(where: { $0.identifier == media.id }) {
        Button("Add to library") { store.change(.saveMedia(media.id)) }
      }
      if !empty { SubtitleModePicker(mode: $mode) }
      if online, let url = try? PlaybackDownload.mediaURL(media.url) {
        if let session = store.saving, session.source == url {
          if session.completed { Text("Saved to library") }
          else { Button(String(format: AppLanguage.text("Pause download · %@%%"), String(store.downloadPercent))) { session.worker?.cancel() } }
        } else {
          Button("Download") { store.downloadVideo(url, title: media.title, position: time, play: true) }
        }
      }
      if !empty {
        Section {
          if store.subtitleVersion.resumable && (online || !store.canAutoTranslate) {
            Button("Translate subtitles") { start(true) }
          }
          if !online && store.subtitleVersion.resumable && store.cloudRetryCount > 0 {
            Button("Resume transcription", action: resumeOriginal)
          }
          Button("Retranslate all", action: confirmRebuild).disabled(estimating)
            .accessibilityIdentifier("subtitles.retranslateAll")
          if !store.subtitleVersion.translation.isEmpty {
            Button("Clear current translation", role: .destructive) {
              clearSelection = TranslationSelection(snapshot: store.subtitleSnapshot)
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
          SubtitleVersions(store: store, deleteOriginal: { removing = true }, deleteTranslation: { removeTranslation = true })
        } else if !store.subtitleSources.isEmpty {
          SubtitleVersions(store: store)
        }
        if !empty {
          Button("Adjust timing") {
            offset = store.subtitleSnapshot.offsetMs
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
      Image(systemName: "ellipsis").font(.body.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
    }.accessibilityLabel("Subtitle options").accessibilityIdentifier("subtitles.more")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      header
      if !cursor.typing { status }
      beginning
    }.padding(.horizontal, 16).padding(.top, 6)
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
        Button("Clear", role: .destructive) { store.applySubtitle(.clearTranslation) }
          .disabled(store.hasActiveTask)
        Button("Cancel", role: .cancel) {}
      } message: { selection in
        Text(String(format: AppLanguage.text("Version %@ contains %@ translated lines, including %@ edits. Originals and other versions stay. Automatic translation will pause."), selection.name, String(selection.affected), String(selection.edited)))
      }
      .generationDialog(isPresented: $generation,
                        title: resumingOriginal || translation ? AppLanguage.text("Resume transcription") : AppLanguage.text("Create subtitles"),
                        online: online,
                        missing: missing, enabled: !store.hasActiveTask) {
        if resumingOriginal {
          store.listen(CaptionStart(position: time, bilingual: store.canAutoTranslate, local: !online), missing: missing)
        }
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
          store.applySubtitle(.deleteTranslation(store.subtitleVersion.translation))
        }
        Button("Cancel", role: .cancel) {}
      }
      .alert("Delete this version and its translations?", isPresented: $removing) {
        Button("Delete", role: .destructive) { store.applySubtitle(.deleteRun(store.subtitleVersion.run)) }
        Button("Cancel", role: .cancel) {}
      }
      .actionDialog(isPresented: $adjusting, title: AppLanguage.text("Subtitle timing"),
                    confirm: AppLanguage.text("Apply"), action: {
        store.applySubtitle(.offset(run: store.subtitleVersion.run, milliseconds: offset))
      }) {
        Stepper(
          String(format: AppLanguage.text("%+.1f s"), Double(offset) / 1000), value: $offset,
          in: -3_600_000...3_600_000, step: 100)
        Button("Reset") { offset = 0 }
      }
      .sheet(item: $share) { item in ShareSheet(url: item.url) }
      .subtitleImporter(isPresented: $importing, mediaID: media.id, store: store)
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
          if store.id == mediaID { store.applySubtitle(.importText(content)) }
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
