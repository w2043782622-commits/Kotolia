import SwiftUI

enum ServerKind: String, Identifiable, CaseIterable {
  case smb, webdav, sftp, nfs, jellyfin, emby, plex, dlna
  var id: String { rawValue }
  var title: String {
    switch self {
    case .smb: return "SMB 2/3"
    case .webdav: return "WebDAV"
    case .sftp: return "SFTP"
    case .nfs: return "NFS"
    case .jellyfin: return "Jellyfin"
    case .emby: return "Emby"
    case .plex: return "Plex"
    case .dlna: return "DLNA / UPnP"
    }
  }
  var symbol: String {
    switch self {
    case .smb: return "externaldrive.connected.to.line.below"
    case .webdav: return "cloud"
    case .sftp: return "lock.shield"
    case .nfs: return "server.rack"
    case .jellyfin: return "play.circle"
    case .emby: return "play.square.stack"
    case .plex: return "chevron.right.circle"
    case .dlna: return "tv"
    }
  }
  var example: String {
    switch self {
    case .smb: return "smb://192.168.1.10/Movies"
    case .webdav: return "https://nas.example.org/dav/"
    case .sftp: return "sftp://nas.local:22/Movies"
    case .nfs: return "nfs://192.168.1.10/volume1/video"
    case .dlna: return "http://192.168.1.10:8200/rootDesc.xml"
    case .jellyfin: return "http://192.168.1.10:8096"
    case .emby: return "http://192.168.1.10:8096/emby"
    case .plex: return "http://192.168.1.10:32400"
    }
  }
}

extension MediaServer {
  var symbol: String { ServerKind(rawValue: kind)?.symbol ?? "server.rack" }
}

/// One badge per kind of server, the same wherever it is added or listed.
struct ServerIcon: View {
  let symbol: String
  var body: some View {
    Image(systemName: symbol).foregroundStyle(Palette.accent)
      .frame(width: 40, height: 40).background(Palette.accent.opacity(0.1), in: Circle()).accessibilityHidden(true)
  }
}

/// Choose a kind of server and sign in. Existing connections are managed in `ServerList`.
struct AddServer: View {
  let open: (String) -> Void
  @EnvironmentObject private var store: LibraryStore
  @EnvironmentObject private var remote: RemoteShelves
  @Environment(\.dismiss) private var dismiss
  @State private var edit: MediaServer?
  @State private var provider = false
  @State private var finding = false
  @State private var devices = [Record]()
  @State private var status = ""

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          Text("Connect a server to browse movies and shows on your network.").foregroundStyle(.secondary)
          section("File shares", [.smb, .webdav, .sftp, .nfs])
          section("Media libraries", [.jellyfin, .emby, .plex, .dlna])
          VStack(alignment: .leading, spacing: 14) {
            Button { discover() } label: {
              HStack { Label("Find DLNA devices", systemImage: "dot.radiowaves.left.and.right"); if finding { ProgressView() } }
            }.disabled(finding)
            ForEach(devices.indices, id: \.self) { n in
              let device = devices[n]
              Button(device.s("Title")) { edit = MediaServer(kind: "dlna", name: device.s("Title"), address: device.s("ID")) }
            }
            if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(.secondary) }
            Divider()
            Button { provider = true } label: { Label("Choose network folder", systemImage: "folder") }
          }.padding().frame(maxWidth: .infinity, alignment: .leading).background(Palette.surface, in: RoundedRectangle(cornerRadius: 16))
        }.padding()
      }
      .background(Palette.background)
      .navigationTitle("Connect a server").navigationBarTitleDisplayMode(.inline)
      .toolbar { Button("Close") { dismiss() } }
      .sheet(item: $edit) { server in
        ServerEditor(server: server, existing: false) { _ in
          remote.refresh()
          // A new connection leads straight to what is on it.
          dismiss()
          open(server.scope)
        }
      }
      .sheet(isPresented: $provider) { ProviderFolder() }
      .onChange(of: store.id) { if !$0.isEmpty { dismiss() } }
    }
  }

  private func section(_ title: LocalizedStringKey, _ kinds: [ServerKind]) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(title).font(.headline)
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 12)], spacing: 12) {
        ForEach(kinds) { kind in
          Button { edit = MediaServer(kind: kind.rawValue) } label: {
            HStack {
              ServerIcon(symbol: kind.symbol)
              Text(kind.title).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
              Spacer(minLength: 0)
            }.padding(.horizontal, 12).padding(.vertical, 10).frame(minHeight: 60).background(Palette.surface, in: RoundedRectangle(cornerRadius: 16))
          }.buttonStyle(.plain).accessibilityIdentifier("server.\(kind.rawValue)")
        }
      }
    }
  }

  private func discover() {
    finding = true
    status = ""
    Task {
      defer { finding = false }
      do { devices = try await RemoteMedia.call(["Op":"discover"]).0.list("items") }
      catch { devices = [] }
      if devices.isEmpty { status = AppLanguage.text("No servers found. You can enter a DLNA device description URL manually.") }
    }
  }
}
