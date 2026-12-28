import SwiftUI

struct UpNextCard: View {
    let progress: WatchProgress

    var body: some View {
        ArtworkView(url: progress.backgroundURL ?? progress.posterURL, seed: progress.id)
            .aspectRatio(Theme.cardAspect, contentMode: .fit)
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.35),
                        .init(color: .black.opacity(0.55), location: 0.7),
                        .init(color: .black.opacity(0.85), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(progress.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let label = progress.episodeLabel {
                        Text(label)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
            .overlay(alignment: .bottom) {
                ProgressBar(fraction: progress.fraction)
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 1)
            }
            .contentShape(Rectangle())
    }
}

extension WatchProgress {
    var episodeLabel: String? {
        guard let season, let episode else { return nil }
        return "S\(season) · E\(episode)"
    }
}

#Preview {
    VStack {
        ForEach(SampleCatalog.seedProgress(now: Date())) { progress in
            UpNextCard(progress: progress)
                .frame(width: 260)
        }
    }
    .padding()
    .background(Theme.canvas)
}
