import SwiftUI

/// Unlike a dedicated Create button, the player's CC button always asks first.
struct PlayerCaptionPrompt: ViewModifier {
  @Binding var presented: Bool
  @Binding var mode: String
  let media: Record
  let time: Int
  @EnvironmentObject private var store: LibraryStore
  @AppStorage("language") private var language = "auto"
  @AppStorage("style") private var style = "natural"
  @State private var importing = false
  private var online: Bool { media.s("kind") == "online_stream" }
  private var missing: [Record] {
    online ? store.playbackRequirements(translate: store.canAutoTranslate) : store.inferenceRequirements(false)
  }

  func body(content: Content) -> some View {
    content.alert("Create subtitles", isPresented: $presented) {
      Button(missing.isEmpty ? AppLanguage.text("Start") : AppLanguage.text("Download and start")) {
        guard store.id == media.identifier, !store.hasActiveTask, store.timeline.rows.isEmpty,
              store.pictureCues.isEmpty else { return }
        if mode == "hidden" { mode = UserDefaults.standard.string(forKey: "subtitleMode") ?? "bilingual" }
        if online { store.listen(time, store.canAutoTranslate, missing, foreignOnly: true) }
        else { store.infer(false, language, style) }
      }.disabled(store.hasActiveTask)
      Button("Import SRT") { importing = true }.disabled(store.hasActiveTask)
      Button("Cancel", role: .cancel) {}
    } message: {
      Text(message)
    }
    .subtitleImporter(isPresented: $importing, mediaID: media.identifier, store: store)
  }

  private var message: String {
    var lines = [store.studio.heardNothing
      ? AppLanguage.text("No one was heard speaking in this video. If someone does, choose the video language in Settings and try again.")
      : AppLanguage.text("This video has no subtitles. Create them from the audio?")]
    if online {
      lines.append(AppLanguage.text("Uses extra data. On-demand videos start at the playhead. Live streams are processed in order."))
    }
    if !missing.isEmpty {
      lines.append(String(format: AppLanguage.text("First use requires a %@ download. Wi-Fi is recommended."),
                          sizeLabel(SubtitleResources(models: missing).downloadBytes)))
    }
    if store.canAutoTranslate && store.cloudEnabled {
      lines.append(AppLanguage.text("Speech recognition stays on your device. Cloud translation sends subtitle text to your selected service and may cost money."))
    }
    return lines.joined(separator: "\n")
  }
}

struct OnlineButton: View {
  let time: Int
  @EnvironmentObject var store: LibraryStore
  @State private var prompt = false
  var body: some View {
    if store.listening {
      StopCaptions(title: "Stop generating")
        .disabled(store.stopping)
    } else {
      let bilingual = store.canAutoTranslate
      let missing = store.playbackRequirements(translate: bilingual)
      let start = { store.listen(time, bilingual, missing, foreignOnly: true) }
      Button("Online subtitles") {
        if missing.isEmpty { start() } else { prompt = true }
      }.disabled(store.hasActiveTask)
        .generationDialog(isPresented: $prompt, title: AppLanguage.text("Online subtitles"),
                          online: true, missing: missing, enabled: !store.hasActiveTask, start: start)
    }
  }
}

extension View {
  func generationDialog(isPresented: Binding<Bool>, title: String, online: Bool, missing: [Record],
                        enabled: Bool, start: @escaping () -> Void) -> some View {
    let bytes = SubtitleResources(models: missing).downloadBytes
    return actionDialog(isPresented: isPresented, title: title,
                        confirm: bytes == 0 ? AppLanguage.text("Start") : AppLanguage.text("Download and start"),
                        enabled: enabled, action: start) {
      VStack(alignment: .leading, spacing: 10) {
        if online {
          Text("Uses extra data. On-demand videos start at the playhead. Live streams are processed in order.")
            .font(.footnote).foregroundStyle(.secondary)
        }
        if bytes > 0 {
          Text(String(format: AppLanguage.text("Download %@ of models to continue."), sizeLabel(bytes)))
            .font(.subheadline).monospacedDigit()
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}
