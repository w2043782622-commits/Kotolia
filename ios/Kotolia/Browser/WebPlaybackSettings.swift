import SwiftUI

struct WebPlaybackMenu: Identifiable {
  let id: Int
  let data: Record
  let tracks: [String]

  init(_ data: Record) {
    self.data = data
    id = data.n("id")
    tracks = (data["tracks"] as? [String] ?? []).prefix(64).map { String($0.prefix(120)) }
  }
}

struct WebPlaybackSettings: View {
  let menu: WebPlaybackMenu
  let change: (String, Double) -> Void
  @State private var speed: Double
  @State private var hold: Double
  @State private var fit: Int
  @State private var zoom: Double
  @State private var track: Int

  init(menu: WebPlaybackMenu, change: @escaping (String, Double) -> Void) {
    self.menu = menu
    self.change = change
    let data = menu.data
    _speed = State(initialValue: data["speed"] as? Double ?? 1)
    _hold = State(initialValue: data["hold"] as? Double ?? 3)
    _fit = State(initialValue: min(4, max(0, data.n("fit"))))
    _zoom = State(initialValue: Double(min(250, max(50, data.n("zoom")))) / 100)
    _track = State(initialValue: menu.tracks.indices.contains(data.n("track")) ? data.n("track") : -1)
  }

  var body: some View {
    PlaybackPreferences(speed: $speed, hold: $hold, fit: $fit, zoom: $zoom)
      .onChange(of: speed) { change("speed", $0) }
      .onChange(of: hold) { change("hold", $0) }
      .onChange(of: zoom) { change("zoom", ($0 * 100).rounded()) }
      .onChange(of: fit) { change("fit", Double($0)) }
    let active = menu.data.n("active") == 1
    if !menu.tracks.isEmpty || menu.data.n("generate") == 1 {
      Section {
        if !menu.tracks.isEmpty && !active {
          Picker(selection: $track) {
            Text("Off").tag(-1)
            ForEach(menu.tracks.indices, id: \.self) { index in Text(menu.tracks[index]).tag(index) }
          } label: { Label("Web subtitles", systemImage: "captions.bubble") }
            .pickerStyle(.menu).onChange(of: track) { change("track", Double($0)) }
        }
        if menu.data.n("generate") == 1 {
          Button { change(active ? "stop" : "generate", 0) } label: {
            if active { Label("Stop", systemImage: "stop.circle") }
            else { Label("Generate while watching", systemImage: "text.bubble") }
          }
        }
      } footer: {
        if menu.tracks.isEmpty && !active { Text("No subtitles on this video") }
      }
    }
    if menu.data.n("save") == 1 {
      let saved = menu.data.n("saved") == 1
      Section {
        Button { change("save", 0) } label: {
          if saved { Label("Saved to library", systemImage: "checkmark.circle") }
          else { Label("Add to library", systemImage: "plus.rectangle.on.rectangle") }
        }.disabled(saved)
      }
    }
  }
}
