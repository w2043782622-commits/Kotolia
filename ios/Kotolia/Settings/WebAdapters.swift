import SwiftUI
import UniformTypeIdentifiers

private struct ScriptDraft: Identifiable {
  enum Source { case template, file, installed }
  static let header = "// @kotolia-host "
  let id = UUID()
  let source: Source
  let host: String
  let body: String

  static func valid(_ host: String) -> Bool {
    host.count <= 253 && host.range(
      of: #"^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}\z"#,
      options: .regularExpression) != nil
  }

  init(_ code: String, source: Source) throws {
    let line = code.prefix { !$0.isNewline }
    let name = line.dropFirst(Self.header.count).trimmingCharacters(in: .whitespaces).lowercased()
    guard line.hasPrefix(Self.header), Self.valid(name) else {
      throw Problem(AppLanguage.text("Start with // @kotolia-host followed by the full domain."))
    }
    self.source = source
    host = source == .template ? "" : name
    body = String(code.dropFirst(line.count + 1))
  }
}

struct WebAdapters: View {
  @EnvironmentObject var store: LibraryStore
  @State private var picking = false
  @State private var draft: ScriptDraft?
  @State private var hosts = AdapterScripts.installed()
  private func load(_ url: URL) throws {
    let grant = url.startAccessingSecurityScopedResource()
    defer { if grant { url.stopAccessingSecurityScopedResource() } }
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    guard let data = try file.read(upToCount: 65537), data.count <= 65536,
          var text = String(data: data, encoding: .utf8) else { throw Problem(AppLanguage.text("Choose a UTF-8 script up to 64 KiB.")) }
    if text.first == "\u{feff}" { text.removeFirst() }
    draft = try ScriptDraft(text, source: .file)
  }

  var body: some View {
    PageList {
      Section {
        Button {
          do {
            guard let url = Bundle.main.url(forResource: "example", withExtension: "js")
            else { throw Problem(AppLanguage.text("Script template not found")) }
            draft = try ScriptDraft(String(contentsOf: url, encoding: .utf8), source: .template)
          } catch { store.note = failureMessage(error) }
        } label: { Label("New script", systemImage: "square.and.pencil") }
        Button { picking = true } label: { Label("Import JS", systemImage: "square.and.arrow.down") }
      } footer: {
        Text("New scripts include an annotated example. Save one script per domain. Only exact HTTPS host matches are allowed.")
      }
      ForEach(hosts, id: \.self) { host in
        HStack {
          Button {
            do {
              draft = try ScriptDraft(AdapterScripts.prefs.string(forKey: AdapterScripts.prefix + host) ?? "", source: .installed)
            } catch { store.note = failureMessage(error) }
          } label: {
            HStack {
              Text(host).foregroundStyle(.primary).multilineTextAlignment(.leading)
              Spacer()
              Image(systemName: "pencil")
            }.contentShape(Rectangle())
          }.buttonStyle(.borderless).accessibilityLabel(AppLanguage.text("Edit ") + host)
          ScriptSwitch(host: host, key: AdapterScripts.enabled + host)
        }
      }.onDelete { offsets in
        for index in offsets {
          AdapterScripts.prefs.removeObject(forKey: AdapterScripts.enabled + hosts[index])
          AdapterScripts.prefs.removeObject(forKey: AdapterScripts.prefix + hosts[index])
        }
        hosts = AdapterScripts.installed()
      }
    }
    .navigationTitle("Web video scripts")
    .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
      do { try load(result.get()) } catch { store.note = failureMessage(error) }
    }
    .sheet(item: $draft) { item in
      ScriptEditor(draft: item, hosts: hosts) { host, code in
        AdapterScripts.prefs.set(false, forKey: AdapterScripts.enabled + host)
        AdapterScripts.prefs.set(code, forKey: AdapterScripts.prefix + host)
        hosts = AdapterScripts.installed()
        draft = nil
      }
    }
  }
}

private struct ScriptSwitch: View {
  let host: String
  @AppStorage private var enabled: Bool
  @State private var confirming = false

  init(host: String, key: String) {
    self.host = host
    _enabled = AppStorage(wrappedValue: false, key)
  }

  var body: some View {
    Toggle(host, isOn: Binding(
      get: { enabled },
      set: { if $0 { confirming = true } else { enabled = false } }
    )).labelsHidden()
    .alert(host, isPresented: $confirming) {
      Button("Trust and enable") { enabled = true }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("Scripts can read and change pages, access signed-in content and send network requests. Only enable scripts you’ve reviewed and trust.")
    }
  }
}

private struct ScriptEditor: View {
  let draft: ScriptDraft
  let hosts: [String]
  let save: (String, String) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var name: String
  @State private var code: String
  @State private var discard = false
  @State private var replace = false

  init(draft: ScriptDraft, hosts: [String], save: @escaping (String, String) -> Void) {
    self.draft = draft
    self.hosts = hosts
    self.save = save
    _name = State(initialValue: draft.host)
    _code = State(initialValue: draft.body)
  }

  private var host: String { name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
  private var script: String { ScriptDraft.header + host + "\n" + code }
  private var dirty: Bool { name != draft.host || code != draft.body }
  private var issue: String? {
    if !ScriptDraft.valid(host) { return AppLanguage.text("Enter the full domain without protocol or path.") }
    if script.utf8.count > 65536 { return AppLanguage.text("The script including its domain must not exceed 64 KiB.") }
    if code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return AppLanguage.text("Enter JavaScript code") }
    return nil
  }

  var body: some View {
    NavigationStack {
      VStack(alignment: .leading, spacing: 10) {
        if draft.source == .installed {
          Text(host).lineLimit(1).truncationMode(.middle)
        } else {
          TextField("Domain, e.g. video.example.com", text: $name)
            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            .textFieldStyle(.roundedBorder).accessibilityLabel("Domain")
        }
        Text(issue ?? AppLanguage.text("Disabled after saving. Review the code before enabling it."))
          .font(.footnote).foregroundStyle(issue != nil && !name.isEmpty ? Color.red : Color.secondary)
        ScriptTextView(code: $code)
          .clipShape(RoundedRectangle(cornerRadius: 14))
      }
      .padding(.horizontal).padding(.vertical, 8)
      .background(Palette.background)
      .navigationTitle(draft.source == .template ? AppLanguage.text("New script") : draft.source == .file ? AppLanguage.text("Import script") : AppLanguage.text("Edit script"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { if dirty { discard = true } else { dismiss() } }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            if draft.source != .installed && hosts.contains(host) { replace = true }
            else { save(host, script) }
          }.disabled(issue != nil || (draft.source == .installed && !dirty))
        }
      }
      .alert("Discard unsaved changes?", isPresented: $discard) {
        Button("Discard", role: .destructive) { dismiss() }
        Button("Keep editing", role: .cancel) {}
      }
      .alert(String(format: AppLanguage.text("Replace the script for %@?"), host), isPresented: $replace) {
        Button("Replace", role: .destructive) { save(host, script) }
        Button("Cancel", role: .cancel) {}
      } message: { Text("The old script will be overwritten. Enable the new script again after reviewing it.") }
    }.interactiveDismissDisabled(dirty)
  }
}

// Keep JavaScript punctuation literal, including paired quotes and double hyphens.
private struct ScriptTextView: UIViewRepresentable {
  @Binding var code: String
  class Coordinator: NSObject, UITextViewDelegate {
    let code: Binding<String>
    init(_ code: Binding<String>) { self.code = code }
    func textViewDidChange(_ textView: UITextView) { code.wrappedValue = textView.text }
  }
  func makeCoordinator() -> Coordinator { Coordinator($code) }
  func makeUIView(context: Context) -> UITextView {
    let view = UITextView()
    view.delegate = context.coordinator
    view.accessibilityLabel = AppLanguage.text("JavaScript code")
    view.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
    view.backgroundColor = .secondarySystemGroupedBackground
    view.textContainerInset = UIEdgeInsets(top: 12, left: 8, bottom: 12, right: 8)
    view.autocapitalizationType = .none
    view.autocorrectionType = .no
    view.smartQuotesType = .no
    view.smartDashesType = .no
    view.smartInsertDeleteType = .no
    view.spellCheckingType = .no
    view.keyboardDismissMode = .interactive
    let bar = UIToolbar()
    bar.items = ["()", "[]", "{}", "\"\"", "=>", ";"].map { symbol in
      UIBarButtonItem(primaryAction: UIAction(title: symbol) { [weak view] _ in
        guard let view else { return }
        view.insertText(symbol)
        if symbol.count == 2 && symbol != "=>" { view.selectedRange.location -= 1 }
      })
    } + [.flexibleSpace(), UIBarButtonItem(primaryAction: UIAction(title: AppLanguage.text("Done")) { [weak view] _ in
      view?.resignFirstResponder()
    })]
    bar.sizeToFit()
    view.inputAccessoryView = bar
    return view
  }
  func updateUIView(_ view: UITextView, context: Context) {
    if view.text != code { view.text = code }
  }
}
