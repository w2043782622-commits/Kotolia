import SwiftUI

/// Manage saved connections: see which respond, edit them or remove them. Titles are browsed in the library.
struct ServerList: View {
  let open: (String) -> Void
  @EnvironmentObject private var store: LibraryStore
  @EnvironmentObject private var remote: RemoteShelves
  @State private var adding = false
  @State private var edit: MediaServer?
  @State private var removing: MediaServer?

  var body: some View {
    PageList {
      if !remote.shelves.isEmpty {
        Section { ForEach(remote.shelves) { row($0) } }
      }
      Section {
        Button { adding = true } label: { Label("Connect a server", systemImage: "plus") }
          .accessibilityIdentifier("servers.add")
      }
    }
    .navigationTitle("My servers").navigationBarTitleDisplayMode(.inline)
    .onAppear { remote.refresh() }
    .sheet(isPresented: $adding) { AddServer(open: open) }
    .sheet(item: $edit) { server in
      ServerEditor(server: server, existing: true) { _ in remote.refresh() }
    }
    .alert("Remove server", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { server in
      Button("Remove server", role: .destructive) {
        Task {
          do {
            _ = try await MediaAccounts.shared.update(server, remove: true)
            remote.refresh()
          } catch { store.note = ServerFailure().label }
        }
      }
      Button("Cancel", role: .cancel) {}
    } message: { server in
      Text(server.name + "\n" + AppLanguage.text("Files on the server will stay intact. Local progress and subtitles are kept."))
    }
  }

  private func row(_ shelf: RemoteShelf) -> some View {
    let server = shelf.server
    let kind = ServerKind(rawValue: server.kind)
    return HStack(spacing: 12) {
      Button { open(server.scope) } label: {
        HStack(spacing: 12) {
          ServerIcon(symbol: server.symbol)
          VStack(alignment: .leading, spacing: 3) {
            Text(server.name).font(.headline).foregroundStyle(Palette.ink).lineLimit(1)
            if !shelf.error.isEmpty { Text(shelf.error).font(.footnote).foregroundStyle(.red) }
            else {
              Text(verbatim: kind?.title == server.name ? server.address : (kind?.title ?? server.kind) + "   " + server.address)
                .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
          }
          Spacer(minLength: 0)
          if shelf.loading && shelf.items.isEmpty { ProgressView() }
        }.contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityIdentifier("servers.open")
      Menu {
        if !shelf.error.isEmpty { Button("Try again") { remote.refresh(retry: shelf.id) } }
        Button("Edit server") { edit = server }
        Button("Remove server", role: .destructive) { removing = server }
      } label: {
        Label("More", systemImage: "ellipsis").labelStyle(.iconOnly).frame(width: 44, height: 44).contentShape(Rectangle())
      }.buttonStyle(.borderless).accessibilityIdentifier("servers.options")
    }
  }
}
