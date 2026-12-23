import WebKit

/// A tab can pause and resume the same web view, or restore its history in a new one.
@MainActor
final class BrowserSession {
  let web: WKWebView = {
    let config = WKWebViewConfiguration()
    config.allowsInlineMediaPlayback = true
    if let script = BrowserSession.fastHLS {
      config.userContentController.addUserScript(
        WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }
    return WKWebView(frame: .zero, configuration: config)
  }()
  private static let fastHLS: String? = {
    func script(_ name: String) -> String? {
      Bundle.main.url(forResource: name, withExtension: "js")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }
    guard let engine = script("hls.min"), let setup = script("fast-hls") else { return nil }
    // Lazy CommonJS module. Leave the site's own Hls constructor untouched.
    return setup + "(() => {const module={exports:{}}, exports=module.exports;\n" +
      engine + "\nreturn module.exports;})"
  }()

  private(set) var suspended = false
  var restoredHistory: Any?
  private var adRules: WKContentRuleList?

  func updateAdRules() async {
    let controller = web.configuration.userContentController
    guard UserDefaults.standard[.blockAds] else {
      if let adRules { controller.remove(adRules) }
      adRules = nil
      return
    }
    guard adRules == nil, let file = Bundle.main.url(forResource: "ad-hosts", withExtension: "txt"),
          let hosts = try? String(contentsOf: file, encoding: .utf8) else { return }
    let rules = hosts.split(separator: "\n").flatMap { host in
      ["^https?://", "^https?://[a-z0-9.-]+[.]"].map { prefix -> Record in
        let pattern = prefix + host.replacingOccurrences(of: ".", with: "[.]") + "/"
        return ["trigger": ["url-filter": pattern, "resource-type": ["script", "image", "media", "raw", "style-sheet"]] as Record,
                "action": ["type": "block"]]
      }
    }
    guard let data = try? JSONSerialization.data(withJSONObject: rules),
          let compiled = try? await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "KotoliaAdHosts", encodedContentRuleList: String(decoding: data, as: UTF8.self)),
          UserDefaults.standard[.blockAds], adRules == nil else { return }
    controller.add(compiled)
    adRules = compiled
  }

  func attach(delegate: WKNavigationDelegate & WKUIDelegate & UIScrollViewDelegate,
              edge: UIScreenEdgePanGestureRecognizer, currentURL: @escaping () -> URL?) {
    web.isFindInteractionEnabled = true
    web.navigationDelegate = delegate
    web.uiDelegate = delegate
    web.scrollView.delegate = delegate
    web.allowsBackForwardNavigationGestures = true
    web.addGestureRecognizer(edge)
    Task {
      await updateAdRules()
      let loader = await Task.detached { UserScript.loader() }.value
      guard let current = currentURL() else { return }
      if let loader {
        web.configuration.userContentController.addUserScript(
          WKUserScript(source: loader, injectionTime: .atDocumentStart, forMainFrameOnly: false))
      }
      if let restoredHistory {
        web.interactionState = restoredHistory
        self.restoredHistory = nil
        if let item = web.backForwardList.currentItem { web.go(to: item); return }
      }
      web.load(URLRequest(url: current))
    }
  }

  func resume() {
    guard suspended else { return }
    web.setAllMediaPlaybackSuspended(false, completionHandler: nil)
    suspended = false
  }

  func suspendForPlayer() {
    guard !suspended else { return }
    suspended = true
    web.pauseAllMediaPlayback(completionHandler: nil)
    web.setAllMediaPlaybackSuspended(true, completionHandler: nil)
  }

  func releaseWebView() {
    web.uiDelegate = nil
    web.navigationDelegate = nil
    web.scrollView.delegate = nil
    web.stopLoading()
    web.pauseAllMediaPlayback(completionHandler: nil)
  }
}
