import SwiftUI

/// Where the lines come from: a track inside the video, speech recognised here, or a file.
struct SubtitleSource: Identifiable {
  let id: String
  var name: String
  let selected: Bool
  let picture: Bool
  let track: SubtitleTrack?
  let run: String?

  /// Tracks of the video come first in their own order, then everything made or added here, newest first.
  static func all(snapshot: SubtitleSnapshot, tracks: [SubtitleTrack], picture: String?, label: (String) -> String = CoreFailure.label,
                  language: (String) -> String = languageName) -> [SubtitleSource] {
    let runs = snapshot.runs
    let texts = tracks.filter { !$0.picture }
    // Runs saved before the track was recorded can only be told apart when there is one of them.
    func belongs(_ run: SubtitleRun, _ track: SubtitleTrack) -> Bool {
      run.fromTrack && (run.trackKey.isEmpty ? texts.count == 1 : run.trackKey == track.key)
    }
    let current = picture == nil ? snapshot.version.run : ""
    var sources = tracks.map { track -> SubtitleSource in
      let drawn = track.picture
      let saved = drawn ? [] : runs.filter { belongs($0, track) }
      let title = drawn ? AppLanguage.text("Picture subtitles") : AppLanguage.text("Video subtitles")
      return SubtitleSource(id: "track:" + track.key, name: [title, language(track.language)].filter { !$0.isEmpty }.joined(separator: " · "),
                            selected: drawn ? picture == track.key : saved.contains { $0.id == current },
                            picture: drawn, track: track, run: (saved.first { $0.id == current } ?? saved.first)?.id)
    }
    for run in runs where !texts.contains(where: { belongs(run, $0) }) {
      let name = run.name
      let title = run.fromTrack ? AppLanguage.text("Video subtitles")
        : ["Edited manually", "Imported subtitles"].contains(name) ? label(name)
        : AppLanguage.text("Generated on device") + " · " + label(name)
      sources.append(SubtitleSource(id: run.id, name: title, selected: run.id == current, picture: false,
                                    track: nil, run: run.id))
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
    let chosen = UserDefaults.standard[.appLanguage]
    let locale = Locale(identifier: chosen == .system ? Bundle.main.preferredLocalizations.first ?? "en" : chosen.rawValue)
    return locale.localizedString(forLanguageCode: code) ?? code
  }
}

extension CaptionHost {
  var subtitleSources: [SubtitleSource] {
    SubtitleSource.all(snapshot: subtitleSnapshot, tracks: sourceTracks, picture: pictureCues.isEmpty ? nil : pictureTrack)
  }

  func choose(_ source: SubtitleSource) {
    guard !source.selected else { return }
    if let run = source.run { selectSubtitleVersion(run: run) }
    else if let track = source.track { chooseTrack(track) }
  }
}
