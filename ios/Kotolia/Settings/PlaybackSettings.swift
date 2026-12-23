import SwiftUI

struct PlaybackSettings: View {
  @AppStorage(.holdSpeed) private var holdSpeed: Double
  @AppStorage(.swipeToSeek) private var swipeToSeek: Bool
  @AppStorage(.autoPlayNext) private var autoPlayNext: Bool
  @AppStorage(Preference<ScreenDirection>.fullscreenDirection.key) private var direction = ScreenDirection.saved()

  var body: some View {
    PageForm {
      Section {
        let value = PlaybackSpeed.hold(holdSpeed)
        SpeedMenu(rate: value, hold: true, select: { holdSpeed = $0 }) {
          HStack {
            Text("Long-press speed").foregroundStyle(.primary)
            Spacer()
            Text("\(value.formatted())×")
            Image(systemName: "chevron.up.chevron.down").font(.caption)
          }.contentShape(Rectangle())
        }
      } footer: {
        Text("Press and hold to change speed. Release to return to normal. Up to 30×. High speeds may mute audio or skip frames.")
      }
      Section {
        Toggle("Play next episode automatically", isOn: $autoPlayNext)
          .accessibilityIdentifier("playback.autoPlayNext")
        Toggle("Swipe to seek", isOn: $swipeToSeek)
        Picker("Full-screen orientation", selection: $direction) {
          ForEach(ScreenDirection.allCases, id: \.self) { choice in
            Text(choice.title).tag(choice)
          }
        }
        .accessibilityIdentifier("playback.fullscreenDirection")
      }
    }
    .navigationTitle("Playback")
    .navigationBarTitleDisplayMode(.inline)
  }
}

/// How downloads run. The downloads themselves are one step back.
struct DownloadSettings: View {
  @EnvironmentObject private var store: LibraryStore
  @AppStorage(.videoLimit) private var videoLimit: Int
  @AppStorage(.segmentLimit) private var segmentLimit: Int
  @AppStorage(.globalRequestLimit) private var globalRequestLimit: Int

  var body: some View {
    PageForm {
      Section {
        Picker("Simultaneous downloads", selection: $videoLimit) {
          ForEach(1...6, id: \.self) { Text(String($0)) }
        }
        Picker("Parallel requests per video", selection: $segmentLimit) {
          ForEach(1...16, id: \.self) { Text(String($0)) }
        }
        Picker("Total parallel requests", selection: Binding(
          get: { VideoRequests.valid(globalRequestLimit) },
          set: { globalRequestLimit = $0; VideoRequests.shared.resize($0) }
        )) {
          ForEach(VideoRequests.choices, id: \.self) { Text(String($0)) }
        }
      } footer: {
        Text("Four of these requests are reserved for playback.")
      }
    }
    .onChange(of: videoLimit) { _ in store.downloads.admit() }
    .navigationTitle("Download settings")
    .navigationBarTitleDisplayMode(.inline)
  }
}

#Preview("Playback") { NavigationStack { PlaybackSettings() } }
