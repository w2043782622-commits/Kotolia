import SwiftUI

/// Where the lines come from: a track inside the video, speech recognised here, or a file.
struct SubtitleSource: Identifiable {
  let id: String
  var name: String
  let selected: Bool
  let picture: Bool
  let track: Record?
  let run: String?

  static func key(_ track: Record) -> String { track["index"] == nil ? track.s("language") : String(track.n("index")) }

  /// Tracks of the video come first in their own order, then everything made or added here, newest first.
  static func all(studio: Record, tracks: [Record], picture: String?, label: (String) -> String = CoreFailure.label,
                  language: (String) -> String = languageName) -> [SubtitleSource] {
    let runs = studio.list("runs")
    let texts = tracks.filter { $0.n("picture") == 0 }
    func isTrack(_ run: Record) -> Bool { run.s("name") == "Video subtitles" }
    // Runs saved before the track was recorded can only be told apart when there is one of them.
    func belongs(_ run: Record, _ track: Record) -> Bool {
      isTrack(run) && (run.s("track").isEmpty ? texts.count == 1 : run.s("track") == key(track))
    }
    let current = picture == nil ? studio.s("run") : ""
    var sources = tracks.map { track -> SubtitleSource in
      let drawn = track.n("picture") == 1
      let saved = drawn ? [] : runs.filter { belongs($0, track) }
      let title = drawn ? AppLanguage.text("Picture subtitles") : AppLanguage.text("Video subtitles")
      return SubtitleSource(id: "track:" + key(track), name: [title, language(track.s("language"))].filter { !$0.isEmpty }.joined(separator: " · "),
                            selected: drawn ? picture == key(track) : saved.contains { $0.identifier == current },
                            picture: drawn, track: track, run: (saved.first { $0.identifier == current } ?? saved.first)?.identifier)
    }
    for run in runs where !texts.contains(where: { belongs(run, $0) }) {
      let name = run.s("name")
      let title = isTrack(run) ? AppLanguage.text("Video subtitles")
        : ["Edited manually", "Imported subtitles"].contains(name) ? label(name)
        : AppLanguage.text("Generated on device") + " · " + label(name)
      sources.append(SubtitleSource(id: run.identifier, name: title, selected: run.identifier == current, picture: false,
                                    track: nil, run: run.identifier))
    }
    // Number the ones that would read the same.
    let names = Dictionary(grouping: sources, by: \.name)
    var seen = [String: Int]()
    for index in sources.indices {
      let name = sources[index].name
      guard names[name]!.count > 1 else { continue }
      seen[name, default: 0] += 1
      sources[index].name += " · " + String(seen[name]!)
    }
    return sources
  }

  static func languageName(_ code: String) -> String {
    guard !code.isEmpty else { return "" }
    let chosen = UserDefaults.standard.string(forKey: AppLanguage.key).flatMap(AppLanguage.init(rawValue:)) ?? .system
    let locale = Locale(identifier: chosen == .system ? Bundle.main.preferredLocalizations.first ?? "en" : chosen.rawValue)
    return locale.localizedString(forLanguageCode: code) ?? code
  }
}

extension LibraryStore {
  var subtitleSources: [SubtitleSource] {
    SubtitleSource.all(studio: studio, tracks: sourceTracks, picture: pictureCues.isEmpty ? nil : pictureTrack)
  }

  func choose(_ source: SubtitleSource) {
    guard !source.selected else { return }
    if let run = source.run { update("studio", ["run": run]) }
    else if let track = source.track { chooseTrack(track) }
  }
}
