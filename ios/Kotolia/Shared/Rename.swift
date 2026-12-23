import SwiftUI

struct DisplayNameEdit {
  let id: String
  var name: String
  init(_ item: Record) {
    id = item.identifier
    name = item.s("title")
  }
}

extension View {
  func renameDisplay(_ draft: Binding<DisplayNameEdit?>, store: LibraryStore, bookmark: Bool = false) -> some View {
    let name = Binding(get: { draft.wrappedValue?.name ?? "" }, set: { draft.wrappedValue?.name = $0 })
    return alert("Rename", isPresented: Binding(get: { draft.wrappedValue != nil }, set: { _ in })) {
      TextField("Rename", text: name)
      Button("Save") {
        if let item = draft.wrappedValue {
          let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
          store.change(bookmark ? .renameBookmark(item.id, name: name) : .renameMedia(item.id, name: name))
        }
        draft.wrappedValue = nil
      }.disabled(name.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.wrappedValue.utf8.count > 4096)
      Button("Cancel", role: .cancel) { draft.wrappedValue = nil }
    }
  }
}
