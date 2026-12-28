import SwiftUI

struct PosterCard: View {
    let item: CatalogItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ArtworkView(url: item.posterURL, seed: item.id, title: item.posterURL == nil ? item.name : nil)
                .aspectRatio(Theme.posterAspect, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: Theme.posterRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.posterRadius, style: .continuous)
                        .stroke(Theme.hairline, lineWidth: 1)
                }
            Text(item.name)
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
    }
}

struct PosterGrid: View {
    let items: [CatalogItem]
    let identifierPrefix: String
    let onSelect: (CatalogItem) -> Void

    private let columns = [GridItem(.adaptive(minimum: 104, maximum: 180), spacing: 12, alignment: .top)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
            ForEach(items) { item in
                Button {
                    onSelect(item)
                } label: {
                    PosterCard(item: item)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("\(identifierPrefix).\(item.id)")
            }
        }
    }
}

struct ProgressBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.white.opacity(0.22))
                Rectangle()
                    .fill(Theme.primary)
                    .frame(width: proxy.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: Theme.progressHeight)
        .accessibilityHidden(true)
    }
}

#Preview {
    ScrollView {
        PosterGrid(items: SampleCatalog.trending, identifierPrefix: "preview") { _ in }
            .padding()
    }
    .scrollIndicators(.hidden)
    .background(Theme.canvas)
}
