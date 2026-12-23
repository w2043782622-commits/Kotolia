import SwiftUI

/// Shared URL entry for Explore, the folded sidebar and the floating browser bar.
struct AddressField: View {
  @Binding var input: String
  var focusOnAppear = false
  var allowsSearch = false
  let open: (URL) -> Void
  @FocusState private var editing: Bool
  @State private var invalid = false

  private var query: String { input.trimmingCharacters(in: .whitespacesAndNewlines) }
  @AppStorage("searchEngine") private var engine = SearchEngine.Bing
  @State private var temporary: SearchEngine?

  private func submit() {
    do {
      let address = try (temporary ?? engine).destination(query)
      temporary = nil
      editing = false
      invalid = false
      open(address)
    } catch {
      invalid = true
      editing = true
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Menu {
          EngineList(selected: Binding(get: { temporary ?? engine }, set: { temporary = $0 }))
        } label: { (temporary ?? engine).logo.frame(width: 36, height: 44) }
        .accessibilityLabel((temporary ?? engine).name)
        TextField(allowsSearch ? AppLanguage.text("Search or enter a URL") : AppLanguage.text("Enter a URL or video link"), text: $input)
          .accessibilityIdentifier("browser.address")
          .focused($editing).keyboardType(allowsSearch ? .default : .URL).autocorrectionDisabled()
          .textInputAutocapitalization(.never)
          .submitLabel(.go).onSubmit(submit)
          .frame(minHeight: 44)
          .onChange(of: input) { _ in invalid = false }
        if editing && !input.isEmpty {
          Button { input = "" } label: {
            Label("Clear", systemImage: "xmark.circle.fill")
              .foregroundStyle(.secondary).frame(width: 44, height: 44)
          }
        }
        if !query.isEmpty {
          Button(action: submit) {
            Label("Go", systemImage: "arrow.right.circle.fill")
              .font(.title2).frame(width: 44, height: 44)
          }.accessibilityIdentifier("browser.go").transition(.scale(scale: 0.5).combined(with: .opacity))
        }
      }
      .labelStyle(.iconOnly).buttonStyle(.borderless)
      if invalid {
        Text("Enter a valid URL").font(.footnote).foregroundStyle(.red)
      }
    }
    .onAppear { if focusOnAppear { editing = true } }
    .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { event in
      // Typing replaces an address that was opened for editing.
      if focusOnAppear, editing, let field = event.object as? UITextField { DispatchQueue.main.async { field.selectAll(nil) } }
    }
  }
}

/// The current address is selected for replacing, with matching pages below it.
struct EditAddressSheet: View {
  let address: String
  let open: (URL) -> Void
  @EnvironmentObject private var store: LibraryStore
  @Environment(\.dismiss) private var dismiss
  @State private var input: String

  init(address: String, open: @escaping (URL) -> Void) {
    self.address = address
    self.open = open
    _input = State(initialValue: address)
  }

  private func visit(_ link: URL) {
    dismiss()
    open(link)
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 0) {
          AddressField(input: $input, focusOnAppear: true, allowsSearch: true, open: visit)
            .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 4)
            .background(Palette.field, in: RoundedRectangle(cornerRadius: 28, style: .continuous)).padding(.bottom, 12)
          ForEach(store.suggestions(input == address ? "" : input, limit: 20), id: \.urlKey) { SuggestionRow(row: $0, open: visit) }
        }.padding(.horizontal, 18).padding(.top, 8)
      }
      .background(Palette.background.ignoresSafeArea())
      .navigationTitle("Edit address").navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      }
    }
  }
}
