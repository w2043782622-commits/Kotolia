import SwiftUI

/// What one server knows about a query.
struct ServerMatches: Identifiable {
  let server: MediaServer
  var items = [Record]()
  var searching = true
  /// The server holds more than could be looked through in a moment.
  var partial = false
  var error = ""
  var id: String { server.id }
}

/// Every server is asked at once and answers in its own time.
@MainActor
final class ServerSearch: ObservableObject {
  @Published private(set) var found = [ServerMatches]()
  private var term = ""

  func look(for term: String, on servers: [MediaServer]) async {
    guard term != self.term || found.contains(where: \.searching) else { return }
    self.term = term
    // Titles found for the previous letters stay until the new ones arrive.
    found = term.isEmpty ? [] : servers.map { server in
      var old = found.first { $0.id == server.id } ?? ServerMatches(server: server)
      old.searching = true
      return old
    }
    // Typing goes on. Only a pause is worth a question to every server.
    guard !term.isEmpty, (try? await Task.sleep(for: .milliseconds(350))) != nil else { return }
    await withTaskGroup(of: ServerMatches.self) { group in
      for server in servers {
        group.addTask {
          var answer = ServerMatches(server: server, searching: false)
          do {
            let reply = try await RemoteMedia.search(server, term)
            answer.items = reply.list("items")
            answer.partial = reply.n("partial") == 1
          } catch { answer.error = ((error as? ServerFailure) ?? ServerFailure()).label }
          return answer
        }
      }
      for await answer in group {
        guard !Task.isCancelled, term == self.term, let index = found.firstIndex(where: { $0.id == answer.id }) else { continue }
        withAnimation(.easeOut(duration: 0.25)) { found[index] = answer }
      }
    }
  }
}

struct SearchHeading: View {
  let title: String
  let symbol: String
  var searching = false

  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(.tint).frame(width: 22)
      Text(title).font(.title3.bold()).lineLimit(1)
      if searching { ProgressView().controlSize(.small) }
    }
    .padding(.top, 12).frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
  }
}

/// One server's part of the search page.
struct ServerResults: View {
  let matches: ServerMatches
  let open: (Record) -> Void
  @State private var whole = false
  private static let glance = 6

  var body: some View {
    Group {
      SearchHeading(title: matches.server.name, symbol: matches.server.symbol, searching: matches.searching)
      if !matches.error.isEmpty { note(matches.error) }
      else if matches.items.isEmpty && !matches.searching { note(AppLanguage.text("Nothing by that name here")) }
      ForEach(whole ? matches.items : Array(matches.items.prefix(Self.glance)), id: \.remoteID) { item in
        Button { open(item) } label: { ServerMatch(server: matches.server, item: item) }
          .buttonStyle(.plain).accessibilityIdentifier("library.serverMatch")
      }
      if matches.items.count > Self.glance && !whole {
        Button(String(format: AppLanguage.text("Show all %d"), matches.items.count)) { withAnimation { whole = true } }
          .buttonStyle(.borderless).frame(minHeight: 44)
      }
      if matches.partial && !matches.searching { note(AppLanguage.text("This server holds more than could be searched. Add another word to narrow it down.")) }
    }.listRowBackground(Color.clear).listRowSeparator(.hidden)
  }

  private func note(_ text: String) -> some View { Text(text).font(.subheadline).foregroundStyle(.secondary) }
}

private struct ServerMatch: View {
  let server: MediaServer
  let item: Record

  var body: some View {
    let file = server.isCatalog ? nil : item.fileTitle
    // Films say their year and length. Anything else says where it belongs.
    let detail = server.isCatalog && item.s("Type") != "episode" || item.s("Detail").isEmpty ? item.titleDetail : item.s("Detail")
    HStack(spacing: 14) {
      Color.clear.frame(width: server.isCatalog ? 50 : 88, height: server.isCatalog ? 75 : 55)
        .overlay { ServerCover(server: server, item: item, plain: true) }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        Text(file?.name ?? item.s("Title")).font(.body.weight(.medium)).lineLimit(2)
        if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head) }
      }
      Spacer(minLength: 0)
      if item.isFolder { Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) }
    }.frame(minHeight: 48).contentShape(Rectangle())
  }
}
