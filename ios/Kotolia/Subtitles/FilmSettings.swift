import SwiftUI

struct StopCaptions: View {
  @EnvironmentObject private var store: LibraryStore
  @State private var prompt = false
  var title: LocalizedStringKey = "Stop"

  var body: some View {
    Button(title) {
      if store.generating && store.captionActive { prompt = true }
      else { store.cancel() }
    }
    .alert("Stop generating subtitles?", isPresented: $prompt) {
      Button("Stop", role: .destructive) { store.cancel() }
      Button("Cancel", role: .cancel) {}
    }
    .onChange(of: store.id) { _ in prompt = false }
    .onChange(of: store.generating) { _ in prompt = false }
  }
}
