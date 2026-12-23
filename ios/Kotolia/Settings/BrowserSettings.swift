import SwiftUI

struct BrowserSettings: View {
  @EnvironmentObject var store: LibraryStore
  @AppStorage(.exploreTabs) private var exploreTabs: Bool
  @State private var confirming = false
  var body: some View {
    PageForm {
      EngineSetting()
      Toggle("Show tabs in the start page menu", isOn: $exploreTabs)
      NavigationLink("Userscripts") { UserScripts() }
      NavigationLink("Web video scripts") { WebAdapters() }
      Button("Clear browsing history", role: .destructive) { confirming = true }
        .disabled(store.state.history.isEmpty)
    }.navigationTitle("Browser").navigationBarTitleDisplayMode(.inline)
      .alert("Clear browsing history?", isPresented: $confirming) {
        Button("Clear", role: .destructive) { store.change(.clearVisits) }
        Button("Cancel", role: .cancel) {}
      }
  }
}
