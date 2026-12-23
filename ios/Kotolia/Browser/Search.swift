import SwiftUI

enum SearchEngine: String, CaseIterable {
  case Bing, Google, Baidu, Yandex, DuckDuckGo

  var prefix: String {
    switch self {
    case .Bing: "https://www.bing.com/search?q="
    case .Google: "https://www.google.com/search?q="
    case .Baidu: "https://www.baidu.com/s?wd="
    case .Yandex: "https://yandex.com/search/?text="
    case .DuckDuckGo: "https://duckduckgo.com/?q="
    }
  }

  var name: String {
    switch self {
    case .Bing: AppLanguage.text("Bing")
    case .Baidu: AppLanguage.text("Baidu")
    default: rawValue
    }
  }

  var logoResource: ImageResource {
    switch self {
    case .Bing: .searchBing
    case .Google: .searchGoogle
    case .Baidu: .searchBaidu
    case .Yandex: .searchYandex
    case .DuckDuckGo: .searchDuckduckgo
    }
  }

  var logo: some View {
    Image(logoResource).renderingMode(.original)
      .resizable().scaledToFit().frame(width: 24, height: 24)
  }

  func destination(_ text: String) throws -> URL {
    let host = text.prefix { !"/?#:".contains($0) }
    let address = text.contains("://") || text.contains("@") || host.isEmpty ||
      host.lowercased() == "localhost" || host.hasPrefix("[") ||
      (host.contains(".") && !host.contains(where: \.isWhitespace)) ||
      (!text.contains(where: \.isWhitespace) && text.contains("/")) ||
      text.range(of: "^[a-zA-Z][a-zA-Z0-9+.-]*:", options: .regularExpression) != nil
    guard !text.isEmpty, !text.contains(where: \.isNewline), !text.contains("\\") else {
      throw Problem(AppLanguage.text("Enter a valid URL"))
    }
    if address {
      guard !text.contains(where: \.isWhitespace) else { throw Problem(AppLanguage.text("Enter a valid URL")) }
      return try BrowserAddress.parse(text)
    }
    let encoded = text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
    return try webURL(prefix + encoded)
  }
}

struct EngineList: View {
  @Binding var selected: SearchEngine
  var body: some View {
    ForEach(SearchEngine.allCases, id: \.self) { engine in
      Button { selected = engine } label: {
        HStack {
          engine.logo
          Text(verbatim: engine.name).foregroundStyle(.primary)
          Spacer()
          if engine == selected { Image(systemName: "checkmark").foregroundStyle(.tint) }
        }
      }
    }
  }
}

struct EngineSetting: View {
  @AppStorage("searchEngine") private var engine = SearchEngine.Bing
  @State private var showing = false
  var body: some View {
    Button { showing = true } label: {
      HStack {
        Text("Default search engine")
        Spacer()
        engine.logo
        Text(verbatim: engine.name).foregroundStyle(.secondary)
      }.contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityIdentifier("settings.engine")
    .sheet(isPresented: $showing) {
      NavigationStack {
        PageList {
          EngineList(selected: Binding(get: { engine }, set: { engine = $0; showing = false }))
        }
        .navigationTitle("Default search engine").navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showing = false } }
        }
      }.presentationDetents([.height(385), .large])
    }
  }
}
