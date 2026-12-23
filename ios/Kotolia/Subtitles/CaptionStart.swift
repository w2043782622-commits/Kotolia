import Foundation

/// Options that may override the saved recognition settings.
struct RecognitionOptions {
  var language: String?
  var style: String?
  var split: Bool?
  var fresh = false
}

struct CaptionStart {
  var position: Int
  let bilingual: Bool
  var local = false
  var automatic = false
  var cue: CueRequest?
  var includeAllLanguages = false

  var foreignOnly: Bool { automatic || (cue == nil && !includeAllLanguages) }
  var operation: CaptionOperation {
    .playback(regenerating: cue != nil, bilingual: bilingual, local: local, automatic: automatic)
  }
}
