import SwiftUI

/// System lists and forms in the app's own colours. Rows can still set a background of their own.
struct PageList<Content: View>: View {
  @ViewBuilder let content: () -> Content
  var body: some View {
    List { Group(content: content).listRowBackground(Palette.surface) }.pageBackground()
  }
}

struct PageForm<Content: View>: View {
  @ViewBuilder let content: () -> Content
  var body: some View {
    Form { Group(content: content).listRowBackground(Palette.surface) }.pageBackground()
  }
}

private extension View {
  func pageBackground() -> some View {
    scrollContentBackground(.hidden).background(Palette.background.ignoresSafeArea())
  }
}

/// What an empty page is for and how to fill it.
struct EmptyState: View {
  let icon: String
  let title: LocalizedStringKey
  let hint: LocalizedStringKey

  var body: some View {
    VStack(spacing: 8) {
      Image(systemName: icon).font(.system(size: 34)).foregroundStyle(Palette.accent)
        .frame(width: 88, height: 88).background(Palette.accent.opacity(0.1), in: Circle()).padding(.bottom, 10)
        .accessibilityHidden(true)
      Text(title).font(.headline)
      Text(hint).font(.subheadline).foregroundStyle(.secondary)
    }.multilineTextAlignment(.center).padding(.horizontal, 12).padding(.vertical, 56).frame(maxWidth: .infinity)
      .listRowBackground(Color.clear)
  }
}
