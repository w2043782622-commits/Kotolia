import SwiftUI

struct FolderOptions: View {
  let rename: () -> Void
  let remove: () -> Void

  var body: some View {
    Menu {
      Button(action: rename) { Label("Rename", systemImage: "pencil") }
      Button(role: .destructive, action: remove) { Label("Delete folder", systemImage: "trash") }
    } label: {
      Label("Folder options", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
        .frame(width: 44, height: 44)
    }.buttonStyle(.borderless)
  }
}
