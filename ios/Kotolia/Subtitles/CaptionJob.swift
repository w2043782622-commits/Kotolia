import Foundation

/// Identity and model choices survive preparation. Language and style defaults are read when audio is ready.
struct CaptionJob {
  let start: CaptionStart
  let options: RecognitionOptions
  let version: SubtitleVersion
  let cloudEnabled: Bool
  let overlap: Bool
  let model, vad, llm, backend, prompt: String
  private let freshEdition = UUID().uuidString

  var resumeRun: String { version.resumeRun(fresh: options.fresh) }
  var prior: [Record] { resumeRun.isEmpty ? [] : version.recognizedWindows }
  var edition: String { options.fresh ? freshEdition : version.edition }
  var cloud: Bool { start.bilingual && cloudEnabled }
  var localTranslation: Bool { start.bilingual && !cloud }

  func language(default fallback: String) -> String {
    options.language ?? (version.watchLanguage.isEmpty ? fallback : version.watchLanguage)
  }

  func request(_ key: String, _ prepared: CaptionSource.Prepared, defaultLanguage: String, style: String,
               target: String, context: Int, pipeline: Bool) -> CaptionRequest {
    let plan = prepared.plan
    return CaptionRequest(
      mediaID: key, local: start.local, format: prepared.format, model: model, vad: vad, edition: edition,
      overlap: overlap, pipeline: start.cue == nil && !plan.windows.isEmpty && pipeline,
      automatic: start.automatic, foreignOnly: start.foreignOnly, language: language(default: defaultLanguage),
      target: target, style: style, localTranslation: localTranslation,
      llm: llm, backend: backend, prompt: prompt, context: context,
      fingerprint: prepared.fingerprint, windowCount: plan.windows.count,
      fromStream: prepared.first?.n("fromStream") == 1, rangeLength: plan.length,
      regenerate: start.cue?.selection)
  }
}
