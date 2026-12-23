import SwiftUI

/// The poster lights the sheet. Play sits next to it, above the synopsis.
struct MovieInformation: View {
  @EnvironmentObject private var store: LibraryStore
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var poster: UIImage?
  let title: RemoteTitle

  private var item: Record { title.item }

  var body: some View {
    let existing = store.media.first { $0.s("url") == item.s("Source") }
      ?? store.playableMedia.first { $0.s("url") == item.s("Source") }
    let position = existing?.n("position") ?? 0
    let duration = existing?.n("duration") ?? 0
    let resumes = position > 0 && position < duration
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
          : AnyLayout(HStackLayout(alignment: .bottom, spacing: 18))
        layout {
          Color.clear.frame(width: 150, height: 225)
            .overlay {
              if let poster {
                Image(uiImage: poster).resizable().scaledToFill()
                  .accessibilityLabel(Text(item.s("Title"))).accessibilityIdentifier("server.poster")
              } else { TitleCover(title: item.s("Title")) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.3), radius: 16, y: 8)
          VStack(alignment: .leading, spacing: 6) {
            Text(item.s("Title")).font(.title.bold()).accessibilityAddTraits(.isHeader)
            if !item.titleDetail.isEmpty { Text(item.titleDetail).font(.subheadline).foregroundStyle(.secondary) }
            Label(title.server.name, systemImage: title.server.symbol).font(.footnote).foregroundStyle(.secondary)
          }
        }
        if resumes {
          VStack(alignment: .leading, spacing: 6) {
            ProgressView(value: Double(position), total: Double(duration)).tint(Palette.coral)
            Text(String(format: AppLanguage.text("%@ left"), timeLabel(duration - position)))
              .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
          }
        }
        HStack(spacing: 12) {
          Button { dismiss(); store.openRemote(item, poster: poster) } label: {
            Label(resumes ? "stage_resume" : "Play", systemImage: "play.fill").font(.headline)
              .frame(maxWidth: .infinity, minHeight: 34)
          }.buttonStyle(.borderedProminent)
          if existing?.s("kind") != "downloaded" {
            Button { dismiss(); store.openRemote(item, poster: poster, download: true) } label: {
              Label("Download", systemImage: "arrow.down.to.line").labelStyle(.iconOnly).font(.headline)
                .frame(minWidth: 28, minHeight: 34)
            }.buttonStyle(.bordered)
          }
        }.controlSize(.large).buttonBorderShape(.capsule)
        if !item.s("Overview").isEmpty { Text(item.s("Overview")).font(.body).lineSpacing(5) }
      }
      .padding(.horizontal, 22).padding(.top, 84).padding(.bottom, 28).frame(maxWidth: 650)
      .frame(maxWidth: .infinity)
    }
    .background(alignment: .top) {
      if let poster {
        Color.clear.frame(height: 340).overlay { Image(uiImage: poster).resizable().scaledToFill().blur(radius: 36) }
          .clipped().opacity(0.6)
          .mask(LinearGradient(colors: [.black, .black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom))
          .allowsHitTesting(false).transition(.opacity).accessibilityHidden(true)
      }
    }
    .background(Palette.background.ignoresSafeArea())
    .presentationDetents([.fraction(0.72), .large]).presentationDragIndicator(.visible)
    .task(id: item.s("Poster")) {
      let image = await PosterCache.image(title.server, item.s("Poster"))
      withAnimation(.easeOut(duration: 0.3)) { poster = image }
    }
  }
}
