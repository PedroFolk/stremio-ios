import SwiftUI

struct ArtworkView: View {
    let url: URL?
    let seed: String
    var title: String?
    var titleFont: Font = .caption.weight(.semibold)

    var body: some View {
        Color.clear
            .overlay {
                if let url {
                    AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.25))) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFill()
                        default:
                            placeholder
                        }
                    }
                } else {
                    placeholder
                }
            }
            .clipped()
    }

    private var placeholder: some View {
        ArtPalette.forSeed(seed).gradient
            .overlay(alignment: .bottomLeading) {
                if let title, !title.isEmpty {
                    Text(title)
                        .font(titleFont)
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .padding(10)
                }
            }
    }
}

#Preview {
    HStack {
        ArtworkView(url: nil, seed: "tt15239678", title: "Dune: Part Two")
            .aspectRatio(Theme.posterAspect, contentMode: .fit)
        ArtworkView(url: nil, seed: "tt11280740", title: "Severance")
            .aspectRatio(Theme.posterAspect, contentMode: .fit)
    }
    .padding()
    .background(Theme.canvas)
}
