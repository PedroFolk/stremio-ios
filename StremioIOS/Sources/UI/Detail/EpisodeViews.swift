import SwiftUI

struct SeasonSelector: View {
    let seasons: [Int]
    let selected: Int?
    let onSelect: (Int) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(seasons, id: \.self) { season in
                    let isSelected = season == selected
                    Button {
                        onSelect(season)
                    } label: {
                        Text(season == 0 ? "Specials" : "Season \(season)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(isSelected ? Theme.onPrimary : .white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background {
                                if isSelected {
                                    Capsule().fill(Theme.primary)
                                } else {
                                    Capsule().fill(Theme.surfaceRaised)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("detail.season.\(season)")
                }
            }
            .padding(.horizontal, Theme.horizontalPadding)
        }
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("detail.seasons")
    }
}

struct EpisodeList: View {
    let episodes: [Episode]
    let selectedID: String?
    let seed: String
    let progress: (Episode) -> Double?
    let onSelect: (Episode) -> Void

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            if episodes.isEmpty {
                Text("No episodes available yet.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
            ForEach(episodes) { episode in
                Button {
                    onSelect(episode)
                } label: {
                    EpisodeRow(
                        episode: episode,
                        seed: seed,
                        isSelected: episode.id == selectedID,
                        progress: progress(episode)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("detail.episode.\(episode.id)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("detail.episodes")
    }
}

struct EpisodeRow: View {
    let episode: Episode
    let seed: String
    let isSelected: Bool
    let progress: Double?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ArtworkView(url: episode.thumbnailURL, seed: seed + episode.id)
                .aspectRatio(Theme.cardAspect, contentMode: .fit)
                .frame(width: 132)
                .overlay(alignment: .bottom) {
                    if let progress {
                        ProgressBar(fraction: progress)
                    }
                }
                .overlay {
                    if isSelected {
                        Image(systemName: "play.fill")
                            .font(.title3)
                            .foregroundStyle(.white)
                            .shadow(radius: 4)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius - 2, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.cardRadius - 2, style: .continuous)
                        .stroke(isSelected ? Color.white.opacity(0.7) : Theme.hairline, lineWidth: 1)
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                if let overview = episode.overview, !overview.isEmpty {
                    Text(overview)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private var title: String {
        if let number = episode.episode {
            return "\(number). \(episode.displayTitle)"
        }
        return episode.displayTitle
    }
}

#Preview {
    let meta = SampleCatalog.meta(for: SampleCatalog.severance)
    return ScrollView {
        VStack(alignment: .leading) {
            SeasonSelector(seasons: meta.seasons, selected: 2) { _ in }
            EpisodeList(
                episodes: meta.episodes(inSeason: 2),
                selectedID: "tt11280740:2:4",
                seed: meta.id,
                progress: { $0.id == "tt11280740:2:4" ? 0.4 : nil },
                onSelect: { _ in }
            )
            .padding()
        }
    }
    .scrollIndicators(.hidden)
    .background(Theme.canvas)
}
