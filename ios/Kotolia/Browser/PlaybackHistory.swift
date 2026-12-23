import SwiftUI

struct PlaybackHistory: View {
  @EnvironmentObject private var store: LibraryStore
  @State private var confirm = false

  var body: some View {
    let rows = store.playbackHistory
    PageList {
      Picker("Keep playback history", selection: Binding(
        get: { store.state.n("historyDays") },
        set: { store.change("historyPolicy", ["days": $0]) }
      )) {
        Text("Until cleared").tag(0)
        Text("7 days").tag(7)
        Text("30 days").tag(30)
      }
      if rows.isEmpty { Text("No playback history").foregroundStyle(.secondary) }
      ForEach(rows, id: \.identifier) { row in
        HStack {
          Button { store.openMedia(row) } label: {
            VStack(alignment: .leading, spacing: 4) {
              Text(row.s("title")).lineLimit(2)
              Text(timeLabel(row.n("position")) + " / " + timeLabel(row.n("duration")))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
          }.buttonStyle(.plain)
          Menu {
            if row.n("hidden") == 1 {
              Button("Add to library") { store.change("saveMedia", ["id": row.identifier]) }
            }
            Button("Remove from history", role: .destructive) {
              store.change("forgetPlayback", ["id": row.identifier])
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
          Button("Clear", role: .destructive) { store.change("clearPlayback") }
          Button("Cancel", role: .cancel) {}
        } message: { Text("Videos, progress and subtitles will be kept.") }
    }
  }
}
