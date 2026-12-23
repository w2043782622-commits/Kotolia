import SwiftUI

extension View {
  func newSeriesDialog(isPresented: Binding<Bool>, folder: String, video: Record? = nil,
                       created: @escaping (String) -> Void) -> some View {
    modifier(NewSeriesDialog(isPresented: isPresented, folder: folder, video: video, created: created))
  }

  func seriesPicker(video: Binding<Record?>) -> some View {
    modifier(SeriesPlacement(video: video))
  }
}

private struct SeriesPlacement: ViewModifier {
  @Binding var video: Record?
  @EnvironmentObject private var store: LibraryStore

  func body(content: Content) -> some View {
    let canChoose = !store.state.series.isEmpty
    let presented = Binding(get: { video != nil }, set: { if !$0 { video = nil } })
    content
      .sheet(isPresented: Binding(get: { canChoose && presented.wrappedValue },
                                  set: { presented.wrappedValue = $0 })) {
        if let video { SeriesPicker(video: video) }
      }
      .newSeriesDialog(isPresented: Binding(get: { !canChoose && presented.wrappedValue },
                                            set: { presented.wrappedValue = $0 }),
                       folder: video?.s("folder") ?? "", video: video) { _ in video = nil }
  }
}

private struct NewSeriesDialog: ViewModifier {
  @Binding var isPresented: Bool
  let folder: String
  let video: Record?
  let created: (String) -> Void
  @EnvironmentObject private var store: LibraryStore
  @State private var name = ""
  @State private var number = ""
  @StateObject private var write = SeriesWrite()

  func body(content: Content) -> some View {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let start = number.isEmpty ? "1" : number
    content
      .alert("New series", isPresented: $isPresented) {
        TextField("Series title", text: $name)
          .accessibilityIdentifier("series.title")
        if video != nil {
          TextField("Episode number (default 1)", text: $number)
            .keyboardType(.numberPad).accessibilityIdentifier("series.number")
        }
        Button("Cancel", role: .cancel) {}
        Button("Create") {
          // Alert actions may outlive the body that first enabled the button.
          let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
          guard !title.isEmpty else { return }
          let destination = ["all", "favorites"].contains(folder) ? "" : folder
          write.run(store, .createSeries(title: title, folder: destination, first: video?.identifier,
                                         episode: Int(number) ?? 1)) { result in
            created(result.identifier)
            if video != nil { store.note = AppLanguage.text("Added to series") }
          }
        }
        .disabled(trimmed.isEmpty || trimmed.utf8.count > 180 || !EpisodeNumbers.valid(start))
        .accessibilityIdentifier("series.save")
      }
      .onChange(of: isPresented) { active in
        if !active { name = ""; number = "" }
      }
      .seriesWriteStatus(write)
  }
}
