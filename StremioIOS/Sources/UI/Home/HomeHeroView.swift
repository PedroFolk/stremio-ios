import SwiftUI

struct HomeHeroView: View {
    let hero: HomeHero
    let metadata: String
    let isStarting: Bool
    let onPlay: () -> Void
    let onDetails: () -> Void

    static let height: CGFloat = 560

    var body: some View {
        ArtworkView(url: hero.item.backgroundURL ?? hero.item.posterURL, seed: hero.item.id)
            .frame(maxWidth: .infinity)
            .frame(height: Self.height)
            .overlay {
                HeroFade()
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(hero.item.name)
                        .font(.system(size: 38, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    if !metadata.isEmpty {
                        Text(metadata)
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                    }
                    HStack(spacing: 12) {
                        Button(action: onPlay) {
                            HStack(spacing: 8) {
                                if isStarting {
                                    ProgressView()
                                        .tint(Theme.onPrimary)
                                } else {
                                    Image(systemName: "play.fill")
                                }
                                Text(hero.progress == nil ? "Smart Play" : "Resume")
                            }
                        }
                        .buttonStyle(.primaryCTA)
                        .accessibilityIdentifier("home.smartPlay")

                        Button(action: onDetails) {
                            Label("Details", systemImage: "info.circle")
                        }
                        .buttonStyle(GlassPillButtonStyle(horizontalPadding: 18, verticalPadding: 14))
                        .accessibilityIdentifier("home.details")
                    }
                    .padding(.top, 6)
                }
                .padding(.horizontal, Theme.horizontalPadding)
                .padding(.bottom, 8)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("home.hero")
    }
}

struct HeroFade: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(0.35), location: 0),
                .init(color: .clear, location: 0.18),
                .init(color: .clear, location: 0.42),
                .init(color: .black.opacity(0.55), location: 0.66),
                .init(color: .black.opacity(0.88), location: 0.84),
                .init(color: .black, location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .allowsHitTesting(false)
    }
}

struct HomeHeroPlaceholder: View {
    let isLoading: Bool

    var body: some View {
        ArtPalette.slate.gradient
            .frame(height: HomeHeroView.height)
            .overlay { HeroFade() }
            .overlay {
                if isLoading {
                    ProgressView()
                        .tint(.white)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("home.hero")
    }
}

#Preview {
    HomeHeroView(
        hero: HomeHero(item: SampleCatalog.severance, progress: SampleCatalog.seedProgress(now: Date()).first),
        metadata: "S2 · E4 · Thriller · IMDb 8.7",
        isStarting: false,
        onPlay: {},
        onDetails: {}
    )
    .background(Theme.canvas)
}
