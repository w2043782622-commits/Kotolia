import SwiftUI
import UniformTypeIdentifiers

struct UserScript: Codable, Identifiable {
  var id = UUID()
  var code = ""
  var enabled = false

  var title: String? {
    guard code.utf8.count <= 1_048_576 else { return nil }
    var header = false, site = false
    var name: String?
    for line in code.split(whereSeparator: \.isNewline) {
      let value = line.trimmingCharacters(in: .whitespaces)
      guard value.hasPrefix("//") else { continue }
      let part = value.dropFirst(2).trimmingCharacters(in: .whitespaces)
      if part == "==UserScript==" { header = true; continue }
      guard header else { continue }
      if part == "==/UserScript==" { return site ? name : nil }
      let pair = part.split(maxSplits:1,whereSeparator: \.isWhitespace)
      if pair.count == 2 {
        if pair[0] == "@name" { name = String(pair[1]) }
        if pair[0] == "@match" || pair[0] == "@include" { site = true }
      }
    }
    return nil
  }

  private static var directory: URL { URL.applicationSupportDirectory.appending(path: "UserScripts") }

  static func installed() -> [UserScript] {
    let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys:nil)) ?? []
    return files.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { file in
      guard file.pathExtension == "json", let data = try? Data(contentsOf:file) else { return nil }
      return try? JSONDecoder().decode(UserScript.self, from:data)
    }
  }

  func persist(remove: Bool = false) throws {
    try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories:true)
    let file = Self.directory.appending(path:id.uuidString + ".json")
    if remove { try FileManager.default.removeItem(at:file) }
    else { try JSONEncoder().encode(self).write(to:file, options:.atomic) }
  }

  static func loader() -> String? {
    let sources = installed().filter(\.enabled).map(\.code)
    guard !sources.isEmpty, let data = try? JSONEncoder().encode(sources),
          let url = Bundle.main.url(forResource:"userscripts", withExtension:"js"),
          let runtime = try? String(contentsOf:url, encoding:.utf8) else { return nil }
    return runtime + "(" + String(decoding:data, as:UTF8.self) + ")"
  }
}

struct UserScripts: View {
  @EnvironmentObject private var store: LibraryStore
  @State private var scripts = [UserScript]()
  @State private var draft: UserScript?
  @State private var trust: UserScript?
  @State private var picking = false

  private func save(_ script: UserScript, remove: Bool = false) {
    Task {
      do {
        scripts = try await Task.detached {
          try script.persist(remove:remove)
          return UserScript.installed()
        }.value
      } catch { store.note = AppLanguage.text("Unable to read data") }
    }
  }

  var body: some View {
    PageList {
      Section {
        Button("Import JS") { picking = true }
        Button("New script") { draft = UserScript() }
      } footer: {
        Text("Import a .user.js file or paste its contents. Only enable scripts you trust.")
      }
      Section {
        ForEach(scripts) { script in
          HStack {
            Button(script.title ?? "") { draft = script }.buttonStyle(.borderless)
            Spacer()
            Toggle(script.title ?? "", isOn: Binding(get: { script.enabled }, set: { value in
              if value { trust = script }
              else { var copy = script; copy.enabled = false; save(copy) }
            })).labelsHidden()
          }
        }.onDelete { indexes in
          for index in indexes { save(scripts[index], remove:true) }
        }
      } footer: {
        Text("Scripts run on matching pages and may access signed-in content. Reload the page after changes. Some GM APIs are unavailable.")
      }
    }
    .navigationTitle("Userscripts")
    .task { scripts = await Task.detached { UserScript.installed() }.value }
    .alert(trust?.title ?? "", isPresented: Binding(get:{ trust != nil },set:{ if !$0 { trust = nil } }), presenting:trust) { script in
      Button("Trust and enable") { var copy = script; copy.enabled = true; save(copy) }
      Button("Cancel", role:.cancel) {}
    } message: { _ in
      Text("Scripts can read and change pages, access signed-in content and send network requests. Only enable scripts you’ve reviewed and trust.")
    }
    .fileImporter(isPresented:$picking, allowedContentTypes:[.data]) { result in
      guard let url = try? result.get() else { return }
      Task {
        do {
          let code = try await Task.detached {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let file = try FileHandle(forReadingFrom:url)
            defer { try? file.close() }
            guard let data = try file.read(upToCount:1_048_577), data.count <= 1_048_576,
                  let code = String(data:data, encoding:.utf8) else { throw URLError(.cannotDecodeContentData) }
            return code.trimmingCharacters(in:CharacterSet(charactersIn:"\u{feff}"))
          }.value
          draft = UserScript(code:code)
        } catch { store.note = AppLanguage.text("Check the userscript header, name, site rules and size (1 MiB maximum).") }
      }
    }
    .sheet(item:$draft) { item in
      UserScriptEditor(script:item) { script in save(script); draft = nil }
    }
  }
}

private struct UserScriptEditor: View {
  @State var script: UserScript
  let save: (UserScript) -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      VStack {
        TextEditor(text:$script.code).font(.system(.footnote,design:.monospaced))
          .autocorrectionDisabled().textInputAutocapitalization(.never)
          .accessibilityLabel("JavaScript code")
        if script.title == nil {
          Text("Check the userscript header, name, site rules and size (1 MiB maximum).").font(.footnote)
        }
      }.padding().navigationTitle("Edit script").navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } }
          ToolbarItem(placement:.confirmationAction) {
            Button("Save without enabling") { script.enabled = false; save(script) }.disabled(script.title == nil)
          }
        }
    }
  }
}
