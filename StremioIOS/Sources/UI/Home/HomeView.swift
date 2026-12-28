import SwiftUI

struct HomeView: View {
    @Binding var path: [AppRoute]

    @EnvironmentObject var model: AppModel
    @State var isStartingPlayback = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                if let hero = model.hero {
                    HomeHeroView(
                        hero: hero,
                        metadata: metadataLine(for: hero),
                        isStarting: isStartingPlayback,
                        onPlay: { play(hero) },
                        onDetails: { open(hero.item) }
                    )
                } else {
                    HomeHeroPlaceholder(isLoading: model.isLoadingHome)
                }

                let upNext = model.upNext
                if !upNext.isEmpty {
                    UpNextRail(items: upNext) { progress in
                        open(model.catalogItem(for: progress))
                    }
                }

                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "Trending")
                    PosterGrid(items: model.trending, identifierPrefix: "trending.item") { item in
                        open(item)
                    }
                    .padding(.horizontal, Theme.horizontalPadding)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("trending.grid")
                }
            }
            .padding(.bottom, Theme.dockClearance)
        }
        .scrollIndicators(.hidden)
        .ignoresSafeArea(edges: .top)
        .background(Theme.canvas)
        .overlay(alignment: .topTrailing) {
            RulesShieldPill(privacy: model.settings.privacySettings) {
                path.append(.rules)
            }
            .padding(.trailing, 16)
            .padding(.top, 6)
        }
        .refreshable {
            await model.reloadHome()
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            model.refreshProgress()
        }
    }

    private func open(_ item: CatalogItem) {
        path.append(.title(item))
    }

    private func play(_ hero: HomeHero) {
        guard !isStartingPlayback else { return }
        isStartingPlayback = true
        Task {
            let started = await model.quickPlay(hero)
            isStartingPlayback = false
            if !started {
                open(hero.item)
            }
        }
    }

    private func metadataLine(for hero: HomeHero) -> String {
        var parts: [String] = []
        if let label = hero.progress?.episodeLabel {
            parts.append(label)
        } else if let year = hero.item.year {
            parts.append(String(year))
        }
        if let genre = hero.item.genres?.first {
            parts.append(genre)
        }
        if let rating = hero.item.imdbRating, !rating.isEmpty {
            parts.append("IMDb \(rating)")
        }
        if let progress = hero.progress, progress.remainingSeconds > 0 {
            parts.append("\(Int((progress.remainingSeconds / 60).rounded())) min left")
        }
        return parts.joined(separator: " · ")
    }
}

struct SectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.title3.bold())
            .foregroundStyle(.white)
            .padding(.horizontal, Theme.horizontalPadding)
            .accessibilityAddTraits(.isHeader)
    }
}

#Preview {
    let model = AppModel.preview()
    return NavigationStack {
        HomeView(path: .constant([]))
    }
    .environmentObject(model)
    .task { await model.reloadHome() }
}
