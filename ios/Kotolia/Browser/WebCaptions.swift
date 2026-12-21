import SwiftUI
import WebKit

// The web page supplies timing and geometry only. Keep transcript text in SwiftUI.
struct WebCaptions: View {
  @ObservedObject var page: BrowserPage
  @ObservedObject var viewport: WebVideoViewport
  let insets: EdgeInsets
  @EnvironmentObject private var store: LibraryStore
  @State private var recent = ""
  @State private var expires = Date.distantPast
  @State private var frame: Record = [:]
  @AppStorage("subtitleMode") private var mode = "bilingual"

  private var shareLive: Bool {
    page.captionPrompt?.pathExtension.lowercased() == "m3u8" && page.info.n("liveStream") == 1
  }

  private func start(inPlayer: Bool = false) {
    guard let url = page.captionPrompt, page.activeVideo == url else { return }
    page.captionPrompt = nil
    guard !store.hasActiveTask else {
      store.note = AppLanguage.text("Wait for the current task to finish.")
      return
    }
    let ext = url.pathExtension.lowercased()
    let live = ext == "flv" || (ext == "m3u8" && page.info.n("liveStream") == 1)
    guard live || page.info.n("duration") > 0 else {
      store.note = AppLanguage.text("Wait for the video to load and try again.")
      return
    }
    let address = page.current
    let title = page.web.title ?? address.host ?? AppLanguage.text("Web video")
    store.launch {
      let key = try await Core.call("add", ["title":title, "url":url.absoluteString, "playOnly":true,
          "page":address.absoluteString, "videoKey":page.info.s("videoKey")]).identifier
      try await store.reload()
      guard store.browser === page, page.current == address, page.activeVideo == url,
            store.selected == nil, page.info.n("inlineControls") == 1,
            var item = store.playableMedia.first(where: { $0.identifier == key }) else { return }
      item["webLive"] = live ? 1 : 0
      if !inPlayer { item["webCaptionSource"] = url.absoluteString }
      item["webTracks"] = page.info.list("subtitles")
      store.select(item)
    }
  }

  private func follow(_ source: String) async {
    frame = [:]
    recent = ""
    expires = .distantPast
    guard !source.isEmpty else { return }
    let player = store.selected?.n("browserMedia") == 1 ? "webPlayer" : "inline"
    while !Task.isCancelled {
      let result = try? await page.web.evaluateJavaScript("document[Symbol.for('kotolia.\(player)')]?.frame()")
      guard !Task.isCancelled, store.webCaptionSource == source else { return }
      guard let row = result as? Record, row.s("source") == source else { store.close(); return }
      if store.webLive, let previous = store.previousWebRun, previous != store.studio.s("run"),
         let last = store.timeline.rows.last {
        let key = String(last.n("start")) + last.s("translation")
        if recent != key { recent = key; expires = Date().addingTimeInterval(5.5) }
      }
      store.playbackTraffic.update(row.n("needsBuffer") == 1)
      frame = row
      store.playbackDuration = row.n("duration")
      store.playbackPosition(store.id, row.n("time"))
      if player == "inline", row.n("playing") == 1 { store.recordPlayback(store.id) }
      store.followPlayback(store.id, playing: row.n("playing") == 1)
      try? await Task.sleep(for: .milliseconds(180))
    }
  }

  private var caption: String {
    if store.webLive {
      guard frame.n("playing") == 1, expires > Date(), let last = store.timeline.rows.last else { return "" }
      return SubtitleTimeline.text(last, mode: mode == "hidden" ? "bilingual" : mode)
    }
    let cursor = store.timeline.selection(at: frame.n("time") - store.studio.n("offset"))
    let lines = cursor.active.prefix(2).map {
      SubtitleTimeline.text(store.timeline.rows[$0], mode: mode == "hidden" ? "bilingual" : mode)
    }.joined(separator: "\n")
    return lines
  }

  var body: some View {
    GeometryReader { geometry in
      let layout = WebVideoLayout(frame, size: geometry.size, insets: insets, position: viewport.position)
      let bottom = layout.rect.maxY - layout.bar
      if !store.webCaptionSource.isEmpty, frame.n("hide") == 0, (0...geometry.size.height).contains(bottom),
         layout.rect.width > 0, !caption.isEmpty {
        Text(caption).font(.system(size: 15)).foregroundStyle(.white)
          .multilineTextAlignment(.center).lineLimit(4)
          .padding(.horizontal, 7).padding(.vertical, 3)
          .background(.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 6))
          .padding(8)
          .frame(width: layout.rect.width, height: bottom, alignment: .bottom)
          .offset(x: layout.rect.minX)
      }
    }
    .allowsHitTesting(false)
    .task(id: store.webCaptionSource) { await follow(store.webCaptionSource) }
    .alert("Generate while watching", isPresented: Binding(
      get: { page.captionPrompt != nil }, set: { _ in }
    )) {
      if shareLive {
        Button("Play and caption in Kotolia") { start(inPlayer: true) }
        Button("Stay on webpage") { start() }
      } else { Button("Start") { start() } }
      Button("Cancel", role: .cancel) { page.captionPrompt = nil }
    } message: {
      if shareLive {
        Text("Kotolia can reuse live segments for subtitles. Staying on the webpage may use extra data.")
      } else {
        Text("Use extra data to read the video audio and show subtitles here. Existing subtitles are reused.")
      }
    }
    .alert("Download offline subtitle models?", isPresented: Binding(
      get: { !store.webCaptionSource.isEmpty && !store.autoOffer.isEmpty }, set: { _ in }
    )) {
      Button("Download and start") { store.resolveOffer(true) }
      Button("Not now", role: .cancel) { store.resolveOffer(false) }
    } message: {
      let size = sizeLabel(store.autoOffer.reduce(0) { $0 + $1.n("size") })
      if store.cloudEnabled {
        Text(String(format: AppLanguage.text("Download %@ for on-device speech recognition. Cloud translation sends only subtitle text and instructions."), size))
      } else {
        Text(String(format: AppLanguage.text("Download %@ to continue automatically. Videos and subtitles stay on your device."), size))
      }
    }
  }
}
