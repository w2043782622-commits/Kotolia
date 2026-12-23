import SwiftUI

/// Subtitle and model work. Video downloads have their own page.
struct ActiveTasks: View {
  @EnvironmentObject private var store: LibraryStore

  var body: some View {
    if store.taskRunning {
      Section("Task progress") {
        if let pack = store.packDownload, !pack.paused {
          SubtitleDownloadStatus(download: pack)
        } else {
          HStack {
            VStack(alignment: .leading, spacing: 6) {
              Text(store.stopping ? AppLanguage.text("Stopping…") : store.taskLabel).font(.subheadline)
              if store.progress > 0 { ProgressView(value: min(1, store.progress)) }
              else { ProgressView().controlSize(.small) }
            }
            Spacer()
            StopCaptions().buttonStyle(.borderless).disabled(store.stopping)
          }
        }
      }
    }
  }
}
