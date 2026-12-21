import SwiftUI

struct PlaybackSettings: View {
  @AppStorage("holdSpeed") private var holdSpeed = 3.0
  @AppStorage("swipeToSeek") private var swipeToSeek = true
  @AppStorage("autoPlayNext") private var autoPlayNext = true
  @AppStorage(ScreenDirection.key) private var direction = ScreenDirection.saved()

  var body: some View {
    Form {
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

#Preview("Playback") { NavigationStack { PlaybackSettings() } }
