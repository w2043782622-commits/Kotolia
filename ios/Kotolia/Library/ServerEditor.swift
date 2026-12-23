import SwiftUI

/// The address comes first. A name is optional and defaults to the kind of server.
struct ServerEditor: View {
  @Environment(\.dismiss) private var dismiss
  @State var server: MediaServer
  let existing: Bool
  let saved: ([MediaServer]) -> Void
  @State private var busy = false
  @State private var errorText = ""
  @State private var fingerprint = ""

  private var kind: ServerKind { ServerKind(rawValue: server.kind) ?? .smb }
  /// Jellyfin and Emby have no guests, though an account may do without a password.
  private var complete: Bool { !server.address.isEmpty && (![.jellyfin, .emby].contains(kind) || !server.user.isEmpty) }

  var body: some View {
    NavigationStack {
      PageForm {
        Section {
          TextField("Server address", text: $server.address, prompt: Text(kind.example))
            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().disabled(existing)
            .accessibilityIdentifier("server.address")
        } footer: {
          if existing { Text("To change the server address, add a new connection.") }
          else if kind == .nfs { Text("Enter an NFSv3 export path with read access for this device.") }
          else if kind == .smb { Text("Enter a host or a share path. Leave the account blank for guest access.") }
        }
        if ![.nfs, .dlna].contains(kind) {
          Section {
            if kind != .plex {
              TextField("Username", text: $server.user).textContentType(.username)
                .autocorrectionDisabled().textInputAutocapitalization(.never)
            }
            SecureField(kind == .plex ? "Plex token" : "Password", text: $server.secret)
          } footer: {
            if server.address.lowercased().hasPrefix("http://") {
              Text("Use HTTPS. HTTP sends account details in plain text. Only use it on a trusted local network.")
            }
          }
        }
        Section { TextField("Display name", text: $server.name, prompt: Text(kind.title)) } header: { Text("Name (optional)") }
        Section {
          Button { connect() } label: {
            HStack(spacing: 10) { if busy { ProgressView() }; Text("Connect and save") }.font(.headline)
              .frame(maxWidth: .infinity, minHeight: 34)
          }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
            .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            .disabled(busy || !complete).accessibilityIdentifier("server.connect")
        } footer: {
          if !errorText.isEmpty { Text(errorText).foregroundStyle(.red).padding(.top, 6) }
        }
      }
      .disabled(busy).navigationTitle(kind.title).navigationBarTitleDisplayMode(.inline)
      .toolbar { Button("Cancel") { dismiss() }.disabled(busy) }
      .interactiveDismissDisabled(busy)
      .alert("SFTP", isPresented: Binding(get: { !fingerprint.isEmpty }, set: { if !$0 { fingerprint = "" } }),
             presenting: fingerprint) { pin in
        Button("Trust and connect") { server.pin = pin; connect() }
        Button("Cancel", role: .cancel) {}
      } message: { pin in Text(AppLanguage.text("Verify the SFTP server fingerprint with its administrator before trusting it.") + "\n" + pin) }
    }
  }

  private func connect() {
    server.address = server.address.trimmingCharacters(in: .whitespacesAndNewlines)
    if server.name.trimmingCharacters(in: .whitespaces).isEmpty { server.name = kind.title }
    busy = true
    errorText = ""
    Task {
      defer { busy = false }
      do {
        _ = try await RemoteMedia.list(server)
        saved(try await MediaAccounts.shared.update(server))
        dismiss()
      } catch let e as ServerFailure {
        if e.code == "hostKey" { fingerprint = e.pin } else { errorText = e.label }
      } catch { errorText = ServerFailure().label }
    }
  }
}
