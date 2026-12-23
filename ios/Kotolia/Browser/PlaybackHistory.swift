import SwiftUI

struct PlaybackHistory: View {
  @EnvironmentObject private var store: LibraryStore
  @State private var confirm = false

  var body: some View {
    let rows = store.playbackHistory
    PageList {
      Picker("Keep playback history", selection: Binding(
        get: { store.state.historyDays },
        set: { store.change(.keepPlayback(days: $0)) }
      )) {
        Text("Until cleared").tag(0)
        Text("7 days").tag(7)
        Text("30 days").tag(30)
      }
      if rows.isEmpty { Text("No playback history").foregroundStyle(.secondary) }
      ForEach(rows, id: \.id) { media in
        HStack {
          Button { store.openMedia(media.row) } label: {
            VStack(alignment: .leading, spacing: 4) {
              Text(media.title).lineLimit(2)
              Text(timeLabel(media.position) + " / " + timeLabel(media.duration))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
          }.buttonStyle(.plain)
          Menu {
            if media.hidden {
              Button("Add to library") { store.change(.saveMedia(media.id)) }
            }
            Button("Remove from history", role: .destructive) {
              store.change(.forgetPlayback(media.id))
            }
          } label: { Label("More", systemImage: "ellipsis.circle").labelStyle(.iconOnly).frame(width: 44, height: 44) }
        }
      }
    }
    .navigationTitle("Playback history")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.visible, for: .navigationBar)
    .toolbar {
      Button { confirm = true } label: { Label("Clear history", systemImage: "trash") }
        .disabled(rows.isEmpty)
        .alert("Clear playback history?", isPresented: $confirm) {
          Button("Clear", role: .destructive) { store.change(.clearPlayback) }
          Button("Cancel", role: .cancel) {}
        } message: { Text("Videos, progress and subtitles will be kept.") }
    }
  }
}
