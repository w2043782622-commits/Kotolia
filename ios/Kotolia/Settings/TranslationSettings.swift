import SwiftUI

enum SubtitleLanguage {
  static func title(_ code: String) -> String {
    switch code {
    case "zh-CN": return AppLanguage.text("Chinese (Simplified)")
    case "zh-TW": return AppLanguage.text("Chinese (Traditional)")
    case "en": return AppLanguage.text("English")
    case "ja": return AppLanguage.text("target_japanese")
    default: return AppLanguage.text("Detect automatically")
    }
  }
}

struct TranslationSettings: View {
  @EnvironmentObject private var store: LibraryStore
  @AppStorage("autoTranslate") private var autoTranslate = true
  @AppStorage("language") private var language = "auto"
  @AppStorage("target") private var target = "zh-CN"
  @AppStorage("subtitleMode") private var display = "bilingual"

  var body: some View {
    PageForm {
      Section {
        Toggle("Translate foreign subtitles", isOn: Binding(
          get: { autoTranslate && display != "original" }, set: { autoTranslate = $0 }
        )).disabled(display == "original")
        Picker("Translate to", selection: $target) {
          ForEach(["zh-CN", "zh-TW", "ja", "en"], id: \.self) { code in
            Text(SubtitleLanguage.title(code)).tag(code)
          }
        }
        Picker("Video language", selection: $language) {
          Text("Detect automatically").tag("auto")
          Text("Japanese").tag("ja")
          Text("English").tag("en")
        }
      } footer: {
        if display == "original" { Text("Original subtitles pause automatic translation.") }
      }
      Section {
        NavigationLink { SubtitleDisplaySettings() } label: {
          Label("Subtitle display", systemImage: "textformat.size")
        }.accessibilityIdentifier("subtitles.display")
        NavigationLink { TranslationOptions() } label: {
          Label("Translation settings", systemImage: "character.bubble")
        }.accessibilityIdentifier("subtitles.options")
      }
      Section {
        NavigationLink { ModelsView() } label: {
          VStack(alignment: .leading, spacing: 4) {
            Text("Speech recognition and translation services")
            Text(store.cloudEnabled
              ? AppLanguage.text("On-device recognition · Cloud translation")
              : AppLanguage.text("On-device recognition and translation"))
              .font(.subheadline).foregroundStyle(.secondary)
          }
        }.accessibilityIdentifier("subtitles.resources")
      } footer: {
        Text("Videos without subtitles open in full screen. Tap CC to create or import subtitles. Existing and new subtitles can be translated automatically.")
      }
      VoiceprintStorage()
    }
    .navigationTitle("Subtitles and translation")
    .navigationBarTitleDisplayMode(.inline)
  }
}

private struct SubtitleDisplaySettings: View {
  @AppStorage("subtitleMode") private var mode = "bilingual"
  @AppStorage("font") private var font = 18.0
  @AppStorage("follow") private var follow = true

  private var sample: String {
    SubtitleTimeline.text([
      "text": AppLanguage.text("caption_preview_source"),
      "translation": AppLanguage.text("caption_preview"),
    ], mode: mode)
  }

  var body: some View {
    PageForm {
      Section {
        Text(sample)
          .font(.system(size: font)).lineSpacing(4)
          .foregroundStyle(.white).multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
          .padding(24).frame(maxWidth: .infinity, minHeight: 2 * (font + 6) + 52)
          .background(Color(red: 22.0/255, green: 37.0/255, blue: 62.0/255),
                      in: RoundedRectangle(cornerRadius: 20, style: .continuous))
          .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
          .accessibilityIdentifier("subtitles.preview")
      }
      Section {
        Picker("Subtitle display", selection: $mode) {
          Text("Bilingual").tag("bilingual")
          Text("Original").tag("original")
          Text("translation").tag("translation")
        }.accessibilityIdentifier("subtitleMode")
        Stepper(String(format: AppLanguage.text("Text size · %@"), String(Int(font))),
                value: $font, in: 14...30, step: 2)
        Toggle("Follow the current subtitle", isOn: $follow)
      } footer: {
        if mode == "original" { Text("Original subtitles pause automatic translation.") }
      }
    }
    .navigationTitle("Subtitle display")
    .navigationBarTitleDisplayMode(.inline)
  }
}

struct TranslationOptions: View {
  @EnvironmentObject private var store: LibraryStore
  @AppStorage("style") private var style = "natural"
  @AppStorage("contextLines") private var contextLines: Int?
  @AppStorage("promptEnabled") private var promptEnabled = false
  @AppStorage("translationPrompt") private var savedPrompt: String?
  @FocusState private var editing: Bool

  var body: some View {
    PageForm {
      Section {
        Picker("Translation style", selection: $style) {
          Text("Natural").tag("natural")
          Text("Literal").tag("literal")
          Text("Concise").tag("compact")
        }
      }
      sharedSettings
    }
    .navigationTitle("Translation settings")
    .navigationBarTitleDisplayMode(.inline)
    .scrollDismissesKeyboard(.interactively)
    .toolbar {
      if editing {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { editing = false }
        }
      }
    }
  }

  @ViewBuilder private var sharedSettings: some View {
    Section {
      let count = contextLines ?? store.translationContext
      Stepper(value: Binding(get: { count }, set: { contextLines = $0 }), in: 0...20) {
        LabeledContent("Previous lines", value: count == 0 ? AppLanguage.text("Off") : String(count))
      }.accessibilityIdentifier("translation.context")
    } footer: {
      Text("On-device and cloud translation share these settings. Cloud requests include the prompt and up to the selected number of previous lines.")
    }
    Section {
      Toggle("Custom translation prompt", isOn: $promptEnabled).accessibilityIdentifier("translation.prompt")
      if promptEnabled {
        let preset = store.state.s("faithfulPrompt")
        let prompt = savedPrompt ?? preset
        TextField("Enter translation instructions", text: Binding(
          get: { savedPrompt ?? preset },
          set: { if $0.utf8.count <= 1024 && !$0.contains("\0") { savedPrompt = $0 } }
        ), axis: .vertical)
        .lineLimit(3...6)
        .focused($editing)
        ViewThatFits(in: .horizontal) {
          HStack {
            resetButton(disabled: prompt == preset)
            Spacer()
            byteCount(prompt)
          }
          VStack(alignment: .leading, spacing: 8) {
            resetButton(disabled: prompt == preset)
            byteCount(prompt)
          }
        }.font(.footnote)
      }
    } footer: {
      if promptEnabled {
        Text("Saved automatically for online and offline subtitles. Turn off or leave blank for the default prompt. Earlier translations are kept.")
      }
    }
  }

  private func resetButton(disabled: Bool) -> some View {
    Button("Restore faithful translation") { savedPrompt = nil }.disabled(disabled)
  }

  private func byteCount(_ prompt: String) -> some View {
    Text(String(format: AppLanguage.text("%@ / 1024 bytes"), String(prompt.utf8.count))).foregroundStyle(.secondary)
  }
}

private struct VoiceprintStorage: View {
  @EnvironmentObject private var store: LibraryStore
  @AppStorage("splitOverlappingSpeech") private var split = false
  @State private var confirmClear = false
  @State private var offer: ModelSetup?
  @State private var vectorBytes: Int?
  @State private var allocatedBytes: Int?

  /// What this needs besides the recognition models, which are offered with the first subtitles.
  private var resources: SubtitleResources { store.activeResources(["diarization", "separation"]) }

  private func choose(_ enabled: Bool) {
    guard enabled, !resources.missing.isEmpty else {
      SubtitlePreferences().setSplitOverlap(enabled)
      return
    }
    guard !store.hasActiveTask else {
      store.note = AppLanguage.text("Wait for the current task to finish.")
      return
    }
    offer = store.preparationPlan(resources.missing)
  }

  private func updateUsage() async {
    let usage = try? await Core.call("voiceprintUsage")
    guard !Task.isCancelled else { return }
    vectorBytes = usage?.n("vectorBytes")
    allocatedBytes = usage?.n("allocatedBytes")
  }

  var body: some View {
    Section {
      Toggle("Split overlapping voices", isOn: Binding(get: { split }, set: choose))
        .accessibilityIdentifier("overlap.default")
      if let download = store.packDownload, let plan = store.setup(download.id),
         SubtitlePreferences.splitsOverlap(plan.resources.models) {
        SubtitleDownloadStatus(download: download)
      }
      if let vectorBytes, vectorBytes > 0 {
        clearButton
      }
    } footer: {
      VStack(alignment: .leading, spacing: 4) {
        Text("When two people speak at once, their words become two subtitles if possible. Applies to subtitles generated from now on.")
        if let allocatedBytes, (vectorBytes ?? 0) > 0 {
          Text(String(format: AppLanguage.text("Voice database tables use %@. Cleared space can be reused."), sizeLabel(allocatedBytes)))
        }
      }
    }
    .task(id: store.hasActiveTask) { if !store.hasActiveTask { await updateUsage() } }
    .alert("Download voice separation models?",
           isPresented: Binding(get: { offer != nil }, set: { if !$0 { offer = nil } }), presenting: offer) { plan in
      Button("Download") {
        SubtitlePreferences().splitOverlapWhenReady()
        store.useSetup(plan)
      }
      Button("Cancel", role: .cancel) {}
    } message: { plan in
      Text(String(format: AppLanguage.text("Needs a %@ download and turns on when it finishes. Videos and audio stay on your device."),
                  sizeLabel(plan.resources.downloadBytes)))
    }
  }

  private var clearButton: some View {
    Button(role: .destructive) { confirmClear = true } label: {
      LabeledContent {
        Text(vectorBytes.map { $0 == 0 ? "0 B" : sizeLabel($0) } ?? "—").foregroundStyle(.secondary)
      } label: {
        Text("Clear saved voices")
      }
    }
    .disabled(store.hasActiveTask || vectorBytes == 0)
    .accessibilityIdentifier("speakers.clear")
    .alert("Clear saved voices?", isPresented: $confirmClear) {
      Button("Clear", role: .destructive) {
        guard !store.hasActiveTask else { return }
        store.launch {
          _ = try await Core.call("clearVoiceprints")
          await updateUsage()
          store.note = AppLanguage.text("Saved voices cleared")
        }
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("Remove saved voiceprints for all videos? Existing subtitles and labels will stay.")
    }
  }
}
