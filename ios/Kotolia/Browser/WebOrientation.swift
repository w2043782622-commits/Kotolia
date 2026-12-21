import SwiftUI

struct WebOrientation: View {
  @ObservedObject var page: BrowserPage
  @StateObject private var orientation = PlaybackOrientation()
  @EnvironmentObject private var store: LibraryStore

  private var size: CGSize {
    CGSize(width: page.info.n("videoWidth"), height: page.info.n("videoHeight"))
  }

  private func rejected() { store.note = AppLanguage.text("Rotation is managed by the system in this window.") }

  private var choice: ScreenDirection {
    ScreenDirection(rawValue: page.rotation?.s("direction") ?? "") ?? .system
  }
  private var locked: Bool { page.rotation?.n("locked") == 1 }

  var body: some View {
    GeometryReader { geometry in
      Color.clear
        .task(id: geometry.activeDivision == nil) {
          page.rotationAvailable = geometry.activeDivision == nil
          if !page.rotationAvailable { orientation.leave(restore: false) }
          else if let window = page.web.window {
            orientation.attach(window)
            apply()
          }
        }
    }
    .allowsHitTesting(false)
    .background(PlaybackWindow(orientation: orientation))
    .onChange(of: choice) { _ in apply() }
    .onChange(of: locked) { _ in apply() }
    .onChange(of: size) { _ in
      if choice == .video && !locked { apply() }
    }
    .onDisappear {
      page.rotationAvailable = true
      orientation.leave(restore: true)
    }
  }

  private func apply() {
    guard page.rotationAvailable else { return }
    if orientation.locked != locked && !orientation.toggleLock() { rejected() }
    if !orientation.locked { orientation.choose(choice, video: size, rejected: rejected) }
  }
}
