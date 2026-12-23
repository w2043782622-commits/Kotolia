import SwiftUI
import WebKit

private struct WebSurface: UIViewRepresentable {
  let web: WKWebView
  let toolbarHeight: CGFloat
  let viewportInsets: UIEdgeInsets
  let expanded: Bool
  final class Coordinator {
    var originalPinch: Bool?
    var expanded = false
    func updatePinch(_ web: WKWebView, expanded: Bool) {
      guard let pinch = web.scrollView.pinchGestureRecognizer else { return }
      if expanded {
        if originalPinch == nil { originalPinch = pinch.isEnabled }
        if pinch.isEnabled { pinch.isEnabled = false }
      } else if let originalPinch {
        pinch.isEnabled = originalPinch
        self.originalPinch = nil
      }
    }
  }
  /// WebKit extends the color of fixed elements behind the bars, and keeps the black of a full screen video there
  /// until another one comes and goes. This one is too faint to see, but WebKit ignores a fully transparent one.
  private static let refreshEdges = """
    (() => {
      const edge = document.createElement("div");
      edge.style.cssText = "position:fixed!important;inset:0!important;pointer-events:none!important;background:rgba(255,255,255,.004)!important";
      document.documentElement.append(edge);
      setTimeout(() => edge.remove(), 100);
    })()
    """
  func makeCoordinator() -> Coordinator { Coordinator() }
  static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
    coordinator.updatePinch(uiView, expanded: false)
  }
  func makeUIView(context: Context) -> WKWebView { web }
  func updateUIView(_ uiView: WKWebView, context: Context) {
    context.coordinator.updatePinch(uiView, expanded: expanded)
    // Scroll insets expose the last row. WebKit's viewport insets separately
    // move fixed and sticky page controls out from behind the floating bar.
    if uiView.scrollView.contentInset.bottom != toolbarHeight {
      uiView.scrollView.contentInset.bottom = toolbarHeight
      uiView.scrollView.verticalScrollIndicatorInsets.bottom = toolbarHeight
    }
    if #available(iOS 26, *) {
      var insets = viewportInsets
      insets.bottom += toolbarHeight
      if uiView.obscuredContentInsets != insets { uiView.obscuredContentInsets = insets }
      if context.coordinator.expanded && !expanded { uiView.evaluateJavaScript(Self.refreshEdges) }
      context.coordinator.expanded = expanded
    }
  }
}

struct BrowserView: View {
  @ObservedObject var page: BrowserPage
  let openTab: (Int) -> Void
  @Binding var path: [ExploreRoute]
  @EnvironmentObject private var store: LibraryStore
  @AppStorage("blockAds") private var blockAds = false
  @State private var sheet: Sheet?
  @State private var toolbarHeight: CGFloat = 0

  private enum Sheet: String, Identifiable {
    case videos, address, downloads, tabs, history
    var id: String { rawValue }
  }

  private func webPanel(_ safeArea: EdgeInsets) -> some View {
    ZStack(alignment: .bottom) {
      let expanded = page.info.n("expanded") == 1
      // The web view can still report landscape insets during the first portrait layout.
      let insets = UIEdgeInsets(top: safeArea.top, left: safeArea.leading,
                                bottom: safeArea.bottom, right: safeArea.trailing)
      WebSurface(web: page.web, toolbarHeight: expanded ? 0 : toolbarHeight, viewportInsets: expanded ? .zero : insets, expanded: expanded)
        .overlay {
          if page.info.n("inlineControls") == 1 && page.info.n("layerID") > 0 {
            WebPlayerControls(page: page, id: page.info.n("layerID"), insets: safeArea).id(page.info.n("layerID"))
          }
        }
        .overlay { WebCaptions(page: page, viewport: page.videoViewport, insets: safeArea) }
        .ignoresSafeArea(.container)
      if expanded { WebOrientation(page: page) }
      if let capture = page.capture {
        VStack {
          Button {
            if capture.recording { capture.end(save: true) }
            else { page.captureTask?.cancel() }
          } label: {
            if capture.recording { Text("Stop and save") }
            else { Label("Saving video…", systemImage: "xmark.circle").accessibilityLabel(Text("Cancel")) }
          }.buttonStyle(.borderedProminent)
          Spacer()
        }
      }
      if page.failed {
        VStack(spacing: 12) {
          Text("Unable to load page")
          Button("Retry") { page.visit(page.current) }.buttonStyle(.bordered)
        }.padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
          .frame(maxHeight: .infinity)
      }
      if !expanded { BrowserToolbar(page: page, openTab: openTab, editAddress: { sheet = .address }, videos: { sheet = .videos },
                     history: { sheet = .history },
                     tabs: { store.previewTab(page); sheet = .tabs }, downloads: { sheet = .downloads })
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { toolbarHeight = $0 + 8 } }
    }
  }

  var body: some View {
    GeometryReader { geometry in
      // Keep the same live web view and history across posture changes.
      let division = geometry.activeDivision
      let vertical = division.map { $0.height > $0.width } ?? false
      let webStart = vertical ? division?.maxX ?? 0 : 0
      let webHeight = vertical ? geometry.size.height : division?.minY ?? geometry.size.height
      webPanel(geometry.safeAreaInsets)
        .frame(width: max(0, geometry.size.width - webStart), height: max(0, webHeight))
        .padding(.leading, max(0, webStart))
      if let division {
        ExploreView(path: $path, currentPage: page.current, openInBrowser: page.visit)
          .frame(width: vertical ? max(0, division.minX) : geometry.size.width)
          .padding(.top, vertical ? 0 : max(0, division.maxY))
      }
    }
    .background(Palette.background.ignoresSafeArea())
    .statusBarHidden(page.info.n("expanded") == 1)
    .persistentSystemOverlays(page.info.n("expanded") == 1 ? .hidden : .automatic)
    .onAppear { page.start(store) }
    .onChange(of: blockAds) { _ in Task { await page.updateAdRules(); await page.scan() } }
    .task {
      while !Task.isCancelled {
        try? await Task.sleep(for: page.scanDelay)
        if !Task.isCancelled { await page.scan() }
      }
    }
    .overlay {
      PlaybackSettingsPanel(presented: page.playbackMenu != nil, close: {
        if let menu = page.playbackMenu { page.configure(id: menu.id, action: "close") }
      }) { EmptyView() } content: {
        if let menu = page.playbackMenu {
          WebPlaybackSettings(menu: menu) { action, value in
            page.configure(id: menu.id, action: action, value: value)
          }.id(menu.id)
        }
      }
    }
    .sheet(item: $sheet) { selection in
      switch selection {
      case .history:
        NavigationStack {
          ExploreCollection(route: .history, currentPage: page.current) { link in
            sheet = nil
            page.visit(link)
          }.toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { sheet = nil } }
          }
        }
      case .tabs: TabSwitcher()
      case .downloads:
        NavigationStack {
          DownloadsView().toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { sheet = nil } }
          }
        }
      case .videos: BrowserVideos(page: page)
      case .address:
        EditAddressSheet(address: page.current.absoluteString) { link in
          if link.isVideo { store.watch(link, link.lastPathComponent) }
          else { page.visit(link) }
        }
      }
    }
  }
}

// Only the two overlays observe scrolling. The web view and toolbar stay in place.
@MainActor
final class WebVideoViewport: ObservableObject {
  @Published private(set) var position: Position?

  struct Position: Equatable {
    let offset: CGPoint
    let scale: CGFloat
  }

  func update(_ scroll: UIScrollView) {
    let next = Position(offset: scroll.contentOffset, scale: scroll.zoomScale)
    if position != next { position = next }
  }
}

struct WebVideoLayout {
  let rect: CGRect
  let bar: CGFloat

  init(_ frame: Record, size: CGSize, insets: EdgeInsets, position: WebVideoViewport.Position?) {
    func value(_ key: String) -> CGFloat {
      let number = (frame[key] as? NSNumber)?.doubleValue ?? 0
      return number.isFinite ? CGFloat(min(10, max(-10, number))) : 0
    }
    if frame.n("expanded") == 1 {
      rect = CGRect(origin: .zero, size: size)
      bar = size.height * value("bar") + insets.bottom
      return
    }
    let width = max(0, size.width - insets.leading - insets.trailing)
    let height = width * value("viewportAspect")
    bar = value("bar") > 0 ? 44 : 0
    // The document origin is stable across scrolls. Apply UIKit's live zoom and
    // offset once, including its adjusted content inset and rubber-band travel.
    if let position, let box = frame["documentRect"] as? [Double], box.count == 5,
       box.allSatisfy({ $0.isFinite && abs($0) < 100_000_000 }), box[2] > 0, box[3] > 0 {
      let picture = CGRect(x: box[0] * position.scale - position.offset.x,
                           y: box[1] * position.scale - position.offset.y,
                           width: box[2] * position.scale, height: box[3] * position.scale)
      let visible = CGRect(x: insets.leading, y: insets.top, width: width,
                           height: max(0, size.height - insets.top - insets.bottom))
      let clipped = picture.intersection(visible)
      if clipped.isNull { rect = .zero }
      else if position.scale > 1.001 || picture.width > width { rect = clipped }
      else { rect = picture }
      return
    }
    rect = CGRect(x: insets.leading + width * value("x"), y: insets.top + height * value("y"),
                  width: max(0, width * value("width")), height: max(0, height * value("height")))
  }
}
