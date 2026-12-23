import SwiftUI
import WebKit

struct WebTab: Identifiable {
  let id = UUID()
  var url: URL
  var title: String
  var preview: UIImage?
  var page: BrowserPage?
  var history: Any?
  var name: String { title.isEmpty ? (url.host ?? url.absoluteString) : title }
}

extension LibraryStore {
  static func restoredTabs() -> [WebTab] {
    let saved = UserDefaults.standard.array(forKey: "browserTabs") as? [[String:String]] ?? []
    return saved.compactMap {
      guard let link = try? webURL($0["url"] ?? "") else { return nil }
      return WebTab(url: link, title: $0["title"] ?? "")
    }
  }

  private func saveTabs() {
    UserDefaults.standard.set(webTabs.map { ["url": $0.url.absoluteString, "title": $0.title] }, forKey: "browserTabs")
  }

  func updateTab(_ page: BrowserPage) {
    guard let index = webTabs.firstIndex(where: { $0.page === page }),
          let url = page.web.url, (try? webURL(url.absoluteString)) != nil else { return }
    webTabs[index].url = url
    webTabs[index].title = page.web.title ?? ""
    saveTabs()
  }

  func previewTab(_ page: BrowserPage) {
    guard page.web.bounds.width > 0, let id = webTabs.first(where: { $0.page === page })?.id else { return }
    let config = WKSnapshotConfiguration()
    config.snapshotWidth = 180
    config.rect = CGRect(origin: .zero, size: CGSize(width: page.web.bounds.width,
      height: min(page.web.bounds.height, page.web.bounds.width * 0.65)))
    page.web.takeSnapshot(with: config) { [weak self] image, _ in
      guard let self, let image, let index = self.webTabs.firstIndex(where: { $0.id == id }) else { return }
      self.webTabs[index].preview = image
      for i in self.webTabs.indices.dropFirst(12) where self.webTabs[i].preview != nil {
        self.webTabs[i].preview = nil
      }
    }
  }

  func openTab(_ url: URL, background: Bool = false) {
    guard (try? webURL(url.absoluteString)) != nil else { return }
    let tab = WebTab(url: url, title: "")
    webTabs.insert(tab, at: 0)
    saveTabs()
    if !background { selectTab(tab.id) }
  }

  func selectTab(_ id: UUID?) {
    if let page = browser {
      if let id, webTabs.contains(where: { $0.id == id && $0.page === page }) { return }
      updateTab(page)
      previewTab(page)
      page.park()
    }
    guard let id, let index = webTabs.firstIndex(where: { $0.id == id }) else {
      browser = nil
      return
    }
    var tab = webTabs.remove(at: index)
    let page = tab.page ?? BrowserPage(initial: tab.url)
    page.restoredHistory = tab.history
    tab.history = nil
    tab.page = page
    webTabs.insert(tab, at: 0)
    browser = page
    for i in webTabs.indices.dropFirst(3) {
      if let old = webTabs[i].page {
        webTabs[i].history = old.web.interactionState
        old.releaseWebView()
        webTabs[i].page = nil
      }
    }
    saveTabs()
  }

  // Pausing WKWebView can leave the live playlist polling and buffering.
  // Restore navigation history on return, but release the old media loader.
  func relinquishLivePage(_ source: URL) {
    guard let page = browser, webCaptionSource.isEmpty, webLive || page.activeVideo == source,
          let index = webTabs.firstIndex(where: { $0.page === page }) else { return }
    updateTab(page)
    let replacement = BrowserPage(initial: page.current)
    replacement.restoredHistory = page.web.interactionState
    page.releaseWebView()
    webTabs[index].page = replacement
    browser = replacement
  }

  func closeTabs(_ ids: Set<UUID>) {
    let closing = webTabs.filter { ids.contains($0.id) }
    let active = closing.contains { $0.page != nil && $0.page === browser }
    if active { browser?.park(); browser = nil }
    for tab in closing { tab.page?.releaseWebView() }
    webTabs.removeAll { ids.contains($0.id) }
    saveTabs()
    if active { selectTab(webTabs.first?.id) }
  }
}

private struct TabCard: View {
  let tab: WebTab
  let open: () -> Void
  var body: some View {
    Button(action: open) {
      VStack(spacing: 0) {
        HStack(spacing: 8) {
          SiteTile(url: tab.url, name: tab.name, size: 24)
          Text(verbatim: tab.name).font(.caption.weight(.semibold)).lineLimit(1)
          Spacer(minLength: 32)
        }.padding(.leading, 10).frame(height: 46)
        Color.clear.aspectRatio(1.3, contentMode: .fit)
          .overlay {
            if let image = tab.preview { Image(uiImage: image).resizable().scaledToFill() }
            else { Palette.accent.opacity(0.08).overlay { SiteTile(url: tab.url, name: tab.name, size: 56) } }
          }.clipped()
      }.background(Palette.surface).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }.buttonStyle(PressStyle(scale: 0.97))
  }
}

struct TabSwitcher: View {
  @EnvironmentObject private var store: LibraryStore
  @Environment(\.dismiss) private var dismiss
  @State private var selecting = false
  @State private var selection: Set<UUID> = []
  @State private var confirm = false
  private func toggle(_ id: UUID) {
    if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
  }
  var body: some View {
    NavigationStack {
      ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 144), spacing: 12)], spacing: 12) {
          ForEach(store.webTabs) { tab in
            TabCard(tab: tab) {
              if selecting { toggle(tab.id) } else { dismiss(); store.selectTab(tab.id) }
            }
            .overlay {
              if tab.page != nil && tab.page === store.browser {
                RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.accentColor, lineWidth: 2).allowsHitTesting(false)
              }
            }
            .overlay(alignment: .topTrailing) {
              Button {
                if selecting { toggle(tab.id) }
                else { store.closeTabs([tab.id]); if store.webTabs.isEmpty { dismiss() } }
              } label: {
                Image(systemName: selecting ? (selection.contains(tab.id) ? "checkmark.circle.fill" : "circle") : "xmark")
                  .frame(width: 44, height: 44)
              }.accessibilityLabel(selecting ? Text("Select tabs") : Text("Close tab"))
            }
          }
        }.padding()
      }.background(Palette.background)
        .navigationTitle("Tabs").navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button { selecting.toggle(); selection.removeAll() } label: {
              if selecting { Text("Cancel") } else { Text("Select tabs") }
            }
          }
          ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
          ToolbarItemGroup(placement: .bottomBar) {
            if selecting {
              Button("Close selected tabs") { store.closeTabs(selection); dismiss() }.disabled(selection.isEmpty)
            } else {
              Button("Close all tabs") { confirm = true }
            }
            Spacer()
            Button { dismiss(); store.selectTab(nil) } label: { Label("New tab", systemImage: "plus") }
          }
        }
        .alert("Close all tabs?", isPresented: $confirm) {
          Button("Close", role: .destructive) { store.closeTabs(Set(store.webTabs.map(\.id))); dismiss() }
          Button("Cancel", role: .cancel) {}
        }
    }
  }
}
