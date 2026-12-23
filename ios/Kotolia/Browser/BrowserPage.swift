import SwiftUI
import WebKit

@MainActor
final class BrowserPage: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, UIScrollViewDelegate, UIGestureRecognizerDelegate {
  @Published private(set) var current: URL
  @Published var compact = false
  @Published var videos = [URL]()
  @Published var failed = false
  @Published var info: Record = [:]
  private let session = BrowserSession()
  var web: WKWebView { session.web }
  private var suspended: Bool { session.suspended }
  var restoredHistory: Any? {
    get { session.restoredHistory }
    set { session.restoredHistory = newValue }
  }
  private let scanner = Bundle.main.url(forResource: "media", withExtension: "js")
    .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
  private let inlinePlayer = Bundle.main.url(forResource: "inline", withExtension: "js")
    .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "undefined"
  @Published var capture: WebCapture?
  var captureTask: Task<Void, Never>?
  @Published var captionPrompt: URL?
  @Published var playbackMenu: WebPlaybackMenu?
  private var addedSource: URL?
  private var addedID = ""
  var rotationAvailable = true
  var rotation: Record? {
    guard !protected, info.n("expanded") == 1, info.n("inlineControls") == 1,
          let rotation = info["rotation"] as? Record, rotation.s("ticket") == ticket else { return nil }
    return rotation
  }
  private var ticket = UUID().uuidString
  private var controlKey = UUID().uuidString
  private weak var store: LibraryStore?
  let videoViewport = WebVideoViewport()
  private var scroll = BrowserScroll()
  private var generation = 0
  private var awaitingCommit = false
  private var earlyScans = 0

  var scanDelay: Duration { info.n("expanded") == 1 || earlyScans > 0 ? .milliseconds(350) : .milliseconds(1200) }
  private var protected = false

  init(initial: URL) {
    current = initial
    super.init()
  }

  func showControls() {
    scroll.reset()
    compact = false
  }

  func visit(_ url: URL) {
    showControls()
    guard current != url || failed else { return }
    current = url
    web.load(URLRequest(url: url))
  }

  func updateAdRules() async { await session.updateAdRules() }

  func start(_ store: LibraryStore) {
    session.resume()
    guard self.store == nil else { Task { await updateAdRules() }; return }
    self.store = store
    let edge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(exitFirstPage))
    edge.edges = .left
    edge.delegate = self
    session.attach(delegate: self, edge: edge) {
      self.store == nil ? nil : self.current
    }
  }

  func suspendForPlayer() { session.suspendForPlayer() }

  func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
    guard let edge = gesture as? UIScreenEdgePanGestureRecognizer,
          !web.canGoBack, info.n("expanded") != 1 else { return false }
    let speed = edge.velocity(in: web)
    return speed.x > abs(speed.y)
  }

  func gestureRecognizer(_ gesture: UIGestureRecognizer,
                         shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
    other === web.scrollView.panGestureRecognizer
  }

  @objc private func exitFirstPage(_ edge: UIScreenEdgePanGestureRecognizer) {
    guard edge.state == .ended, !web.canGoBack, info.n("expanded") != 1 else { return }
    let delta = edge.translation(in: web)
    if delta.x > max(64, abs(delta.y) * 1.5) { close() }
  }

  func close() { store?.selectTab(nil) }

  func park() {
    captureTask?.cancel()
    generation += 1
    playbackMenu = nil
    captionPrompt = nil
    if let store, store.browser === self, !store.webCaptionSource.isEmpty { store.close() }
    suspendForPlayer()
    showControls()
  }

  func releaseWebView() {
    captureTask?.cancel()
    generation += 1
    session.releaseWebView()
    store = nil
  }
  func webView(_ webView: WKWebView, contextMenuConfigurationFor element: WKContextMenuElementInfo,
               completionHandler: @escaping (UIContextMenuConfiguration?) -> Void) {
    guard let url = element.linkURL, (try? webURL(url.absoluteString)) != nil else {
      completionHandler(nil)
      return
    }
    completionHandler(UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] actions in
      let open = UIAction(title: AppLanguage.text("Open in new tab"), image: UIImage(systemName: "plus.square")) { _ in
        self?.store?.openTab(url)
      }
      let background = UIAction(title: AppLanguage.text("Open in background"), image: UIImage(systemName: "square.on.square")) { _ in
        self?.store?.openTab(url, background: true)
      }
      return UIMenu(children: [open, background] + actions)
    })
  }

  func webView(
    _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    guard let url = action.request.url, (try? webURL(url.absoluteString)) != nil else {
      decisionHandler(.cancel)
      return
    }
    if action.targetFrame == nil {
      if !UserDefaults.standard[.blockAds] { web.load(action.request) }
      decisionHandler(.cancel)
    } else {
      decisionHandler(.allow)
    }
  }
  func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
    captureTask?.cancel()
    awaitingCommit = true
    Diagnostics.event("browser.started")
    generation += 1
    playbackMenu = nil
    captionPrompt = nil
    if let store, store.browser === self, !store.webCaptionSource.isEmpty { store.close() }
    showControls()
    ticket = UUID().uuidString
    controlKey = UUID().uuidString
    protected = false
    failed = false
    videos = []
    info = [:]
  }
  func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
    awaitingCommit = false
    earlyScans = 5
    Task { await scan() }
  }
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    guard let link = web.url else { return }
    Diagnostics.event("browser.loaded")
    current = link
    store?.updateTab(self)
    Task { await SiteIcons.capture(webView, link) }
    store?.change(.visit(url: link.absoluteString, title: web.title ?? link.host ?? AppLanguage.text("Web page")))
  }
  func webView(
    _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: Error
  ) {
    if (error as NSError).code != NSURLErrorCancelled {
      Diagnostics.event("browser.failed", code: (error as NSError).code)
      failed = true
    }
  }
  func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
    scroll.reset()
    updateScroll(scrollView)
  }

  func scrollViewDidZoom(_ scrollView: UIScrollView) {
    videoViewport.update(scrollView)
  }

  func scrollViewDidScroll(_ scrollView: UIScrollView) {
    videoViewport.update(scrollView)
    guard scrollView.isDragging || scrollView.isDecelerating else { return }
    updateScroll(scrollView)
  }

  private func updateScroll(_ view: UIScrollView) {
    let inset = view.adjustedContentInset
    let limit = view.contentSize.height + inset.top + inset.bottom - view.bounds.height
    let value = scroll.update(position: view.contentOffset.y + inset.top, limit: limit,
                              size: view.bounds.size, compact: compact)
    if compact != value { compact = value }
  }

  func scrollViewDidScrollToTop(_ scrollView: UIScrollView) {
    showControls()
  }
  func scan(_ action: String = "", rate: Double? = nil) async {
    guard store?.browser === self else { return }
    let epoch = generation
    guard !suspended, !(awaitingCommit && web.isLoading), let host = web.url?.host?.lowercased(), !scanner.isEmpty else { return }
    if action.isEmpty && earlyScans > 0 { earlyScans -= 1 }
    let script = action.isEmpty ? AdapterScripts.script(for: host) : ""
    var args: Record = ["apple": true, "blockAds": UserDefaults.standard[.blockAds], "host": host, "script": script, "action": action,
                        "fastLabel": AppLanguage.text("Fast-forwarding"),
                        "playLabel": AppLanguage.text("Playing"),
                        "limitLabel": AppLanguage.text("This video supports up to 2×."),
                        "holdSpeed": PlaybackSpeed.hold(UserDefaults.standard[.holdSpeed])]
    if action.isEmpty && UserDefaults.standard[.inlinePlayer] {
      let saved = store?.media.contains {
        (!$0.s("url").isEmpty && $0.s("url") == info.s("source")) ||
          (addedSource == activeVideo && $0.identifier == addedID)
      } ?? false
      let source = info.s("source")
      let ranges = store.flatMap { !source.isEmpty && $0.webCaptionSource == source ? $0.subtitleSnapshot.captionRanges : nil } ?? []
      let cached = store?.transfers.first(where: { $0.source.absoluteString == source })?.downloaded ?? []
      args["ui"] = ["captionRanges": ranges, "downloaded": cached, "ticket": ticket, "controlKey": controlKey, "hold": args["holdSpeed"] ?? 3,
        "apple": true, "nativePinch": true, "rotationAvailable": rotationAvailable,
        "orientation": AppLanguage.text("Rotate screen"),
        "defaultDirection": ScreenDirection.saved().rawValue,
        "lock": AppLanguage.text("Lock rotation"), "unlock": AppLanguage.text("Unlock rotation"),
        "saved": saved,
        "active": !(store?.webCaptionSource.isEmpty ?? true),
        "stop": AppLanguage.text("Stop"), "exit": AppLanguage.text("Exit full screen"),
        "swipe": UserDefaults.standard[.swipeToSeek],
        "play": AppLanguage.text("Play or pause"), "sound": AppLanguage.text("Mute"),
        "unmute": AppLanguage.text("Unmute"), "download": AppLanguage.text("Download"),
        "position": AppLanguage.text("Playback position"), "rate": AppLanguage.text("Playback speed"),
        "cc": AppLanguage.text("Subtitles"), "full": AppLanguage.text("Full screen"),
        "create": AppLanguage.text("Create subtitles"), "show": AppLanguage.text("Show subtitles"),
        "hide": AppLanguage.text("Hide subtitles"), "more": AppLanguage.text("More"),
        "back": AppLanguage.text("Back 10 seconds"), "forward": AppLanguage.text("Forward 10 seconds")] as Record
    }
    if let rate { args["rate"] = rate }
    guard let json = try? JSONSerialization.data(withJSONObject: args),
          let result = try? await web.evaluateJavaScript(scanner + "(" + String(decoding: json, as: UTF8.self) + "," + inlinePlayer + ")") as? Record,
          generation == epoch else { return }
    if result.n("rateError") == 1 { store?.note = AppLanguage.text("This player doesn’t support that speed.") }
    if action == "speed" && result.n("rateLimited") == 1 { store?.note = AppLanguage.text("This video supports up to 2×.") }
    guard action.isEmpty else { return }
    applyScan(result, host: host, keepPrevious: script.isEmpty)
  }

  private func applyScan(_ result: Record, host: String, keepPrevious: Bool) {
    if store?.browser === self, !suspended {
      store?.playbackTraffic.update(result.n("needsBuffer") == 1)
    }
    protected = protected || result.n("blocked") == 1
    if protected || result.n("inlineControls") != 1 || result.s("source") != captionPrompt?.absoluteString { captionPrompt = nil }
    if let store, store.browser === self, !store.webCaptionSource.isEmpty,
       protected || (store.selectedMedia?.browserMedia == true
        ? store.webCaptionSource != result.s("webSource")
        : result.n("inlineControls") != 1 || store.webCaptionSource != result.s("source")) { store.close() }
    if let menu = playbackMenu, protected || result.n("settingsID") != menu.id { playbackMenu = nil }
    if !protected, result.n("inlineControls") == 1, let settings = result["inlineSettings"] as? Record,
       settings.s("ticket") == ticket, settings.n("id") > 0, settings.n("id") == result.n("settingsID"),
       store?.browser === self, !suspended, UserDefaults.standard[.inlinePlayer] {
      playbackMenu = WebPlaybackMenu(settings)
    }
    if protected { videos = []; info = result; info["subtitles"] = []; info["blocked"] = 1; return }
    info = result
    let found = (result["links"] as? [String] ?? []).compactMap { link -> URL? in
      guard link.count < 8192, let url = try? webURL(link), url.isVideo else { return nil }
      return url
    }
    var seen = Set<URL>()
    videos = Array((found + (keepPrevious ? videos : [])).filter { seen.insert($0).inserted }.prefix(32))
    if result["inlineIntent"] != nil, let video = activeVideo,
       UserDefaults.standard[.inlinePlayer],
       let intent = InlineVideoAction(result, ticket: ticket, source: video) {
      handleInlineAction(intent, video: video, host: host)
    }
  }

  private func handleInlineAction(_ action: InlineVideoAction, video: URL, host: String) {
    switch action {
    case .generate:
      if store?.selectedMedia == nil { captionPrompt = video }
    case .stop:
      if store?.webCaptionSource == video.absoluteString { store?.close() }
    case .download:
      if store?.transfers.contains(where: { $0.source == video }) != true { openVideo(video, play: false) }
    case .save(let save):
      guard let store else { return }
      let title = web.title ?? host
      let page = current.absoluteString
      store.launch {
        let id = try await store.saveInlineVideo(video, title: title, page: page, save: save)
        self.addedSource = video
        self.addedID = id
        store.note = AppLanguage.text("Saved to library")
      }
    }
  }

  var activeVideo: URL? { videos.first { $0.absoluteString == info.s("source") } }

  func openVideo(_ video: URL, play: Bool) {
    guard let store, !protected, videos.contains(video) else { return }
    let at = activeVideo == video ? info.n("time") : 0
    let title = web.title ?? current.host ?? AppLanguage.text("Web video")
    if play { web.pauseAllMediaPlayback(completionHandler: nil) }
    if !play && activeVideo == video {
      let page = current.absoluteString, videoKey = info.s("videoKey")
      store.launch {
        let id = try await Core.call(.addPlayable(
          url: video.absoluteString, title: title, page: page, videoKey: videoKey)).identifier
        if store.media.contains(where: { $0.identifier == id && $0.s("kind") == "downloaded" }) {
          store.note = AppLanguage.text("Video already downloaded")
        } else { store.downloadVideo(video, title: title, position: at, streamID: id) }
      }
    } else if !play {
      store.downloadVideo(video, title: title, position: at)
    } else if let active = store.transfers.first(where: { $0.source == video }), !active.endpoint.isEmpty, !active.finalizing {
      store.downloadVideo(video, title: title, position: at, play: true)
    } else {
      store.watch(video, title, start: at, page: current.absoluteString, videoKey: activeVideo == video ? info.s("videoKey") : "",
                  tracks: activeVideo == video ? info.list("subtitles") : [])
    }
  }

  func pinch(layer: Int, delta: PicturePinch.Delta?) {
    guard !protected, !suspended, store?.browser === self, layer == info.n("layerID") else { return }
    var args = [layer, controlKey] as [Any]
    if let delta {
      let w = max(1, delta.size.width), h = max(1, delta.size.height)
      args += [delta.scale, delta.focus.x / w, delta.focus.y / h, delta.motion.width / w, delta.motion.height / h]
    }
    guard let input = try? JSONSerialization.data(withJSONObject: args) else { return }
    web.evaluateJavaScript("document[Symbol.for('kotolia.inline')]?.pinch(...\(String(decoding: input, as: UTF8.self)))")
  }

  func configure(id: Int, action: String, value: Double = 0) {
    guard !protected, !suspended, store?.browser === self, id > 0, value.isFinite,
          info.n("settingsID") == id,
          let input = try? JSONSerialization.data(withJSONObject: [id, action, value, controlKey]) else { return }
    let epoch = generation
    if ["close", "save", "generate", "stop"].contains(action) { playbackMenu = nil }
    let args = String(decoding: input, as: UTF8.self)
    web.evaluateJavaScript("document[Symbol.for('kotolia.inline')]?.configure(...\(args))") { [weak self] result, _ in
      guard let self, self.generation == epoch else { return }
      if action == "speed" && result as? String == "limited" {
        self.configure(id: id, action: "close")
        self.store?.note = AppLanguage.text("This video supports up to 2×.")
      } else if action == "speed" && result as? Bool != true {
        self.configure(id: id, action: "close")
        self.store?.note = AppLanguage.text("This player doesn’t support that speed.")
      }
      if ["save", "generate", "stop"].contains(action) {
        Task { await self.scan() }
      }
    }
  }
}
