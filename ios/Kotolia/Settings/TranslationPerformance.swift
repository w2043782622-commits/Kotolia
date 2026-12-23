import SwiftUI

struct TranslationPerformance: View {
  @AppStorage(TranslationBackend.preferenceKey) private var backend: TranslationBackend = .metal
  @AppStorage(TranslationBackend.idleKey) private var idleMinutes = 10
  @AppStorage(TranslationBackend.cacheKey) private var cacheMiB = 64
  @EnvironmentObject var store: LibraryStore

  var body: some View {
    PageForm {
      Section {
        if TranslationBackend.metalAvailable {
          Picker("Translation hardware", selection: $backend) {
            Text("Metal GPU").tag(TranslationBackend.metal)
            Text("CPU").tag(TranslationBackend.cpu)
          }
          .accessibilityIdentifier("translationBackend")
          .onChange(of: backend) { _ in
            store.launch { _ = try await Core.call("releaseTranslation") }
          }
        } else {
          LabeledContent("Translation hardware", value: "CPU")
        }
      } footer: {
        if TranslationBackend.metalAvailable {
          Text("Uses Metal GPU first and switches to CPU if needed. Applies to subsequent translations, including online subtitles. Speech recognition is unchanged.")
        } else {
          Text("Metal GPU is unavailable. Translation will use the CPU.")
        }
      }
      Section {
        Picker("Prompt cache limit", selection: $cacheMiB) {
          Text(AppLanguage.text("Off")).tag(0)
          ForEach([16, 32, 64, 128, 256], id: \.self) { amount in
            Text(verbatim: "\(amount) MiB").tag(amount)
          }
        }
        .accessibilityIdentifier("promptCacheLimit")
        .onChange(of: cacheMiB) { _ in
          store.launch { _ = try await Core.call("releaseTranslation") }
        }
      } footer: {
        Text("Reuses matching instructions and context in memory. This limit excludes model weights and working memory.")
      }
      Section {
        Picker("Unload idle model", selection: $idleMinutes) {
          Text("Immediately after use").tag(0)
          ForEach([1, 5, 10, 30, 60], id: \.self) { minutes in
            Text(String(format: AppLanguage.text("%@ min"), String(minutes))).tag(minutes)
          }
        }
        .onChange(of: idleMinutes) { minutes in
          store.launch { _ = try await Core.call("translationIdle", ["minutes": minutes]) }
        }
      } footer: {
        Text("Keeping the model in memory speeds up the next translation. It unloads early if memory is low.")
      }
    }
    .navigationTitle("Translation performance")
    .navigationBarTitleDisplayMode(.inline)
  }
}
