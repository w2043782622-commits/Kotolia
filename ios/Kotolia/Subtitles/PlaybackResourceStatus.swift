import SwiftUI

struct PlaybackResourceStatus: View {
  let download: PackDownload
  @EnvironmentObject private var store: LibraryStore

  private var title: String {
    if download.paused { return AppLanguage.text("Download paused") }
    return download.verifying ? AppLanguage.text("Verifying model…") : AppLanguage.text("Downloading models")
  }

  var body: some View {
    HStack(spacing: 8) {
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.subheadline.weight(.medium)).lineLimit(2)
        ProgressView(value: download.fraction)
        Text(sizeLabel(download.bytes) + " / " + sizeLabel(download.total))
          .font(.caption.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.75)
          .foregroundStyle(.secondary)
      }
      .accessibilityElement(children: .combine).accessibilityIdentifier("subtitles.resourcesProgress")
      if download.paused {
        Button("Resume") { store.resumePlaybackResources() }
          .buttonStyle(.bordered).disabled(store.hasActiveTask)
          .accessibilityIdentifier("subtitles.resumeResources")
        Button { store.forgetPlaybackPreparation() } label: {
          Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Keep paused in Models and services")
        .accessibilityIdentifier("subtitles.hideResources")
      } else if !download.verifying {
        Button("Pause") { store.cancel() }
          .buttonStyle(.bordered).accessibilityIdentifier("subtitles.pauseResources")
      }
    }.frame(maxWidth: .infinity)
  }
}
