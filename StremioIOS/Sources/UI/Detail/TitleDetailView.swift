import SwiftUI

struct TitleDetailView: View {
    @ObservedObject private var app: AppModel
    @StateObject private var detail: TitleDetailModel

    @Environment(\.dismiss) var dismiss
    @State var showsSources = false
    @State var pendingStream: StreamSource?

    static let backdropHeight: CGFloat = 440

    init(item: CatalogItem, app: AppModel) {
        _app = ObservedObject(wrappedValue: app)
        _detail = StateObject(wrappedValue: TitleDetailModel(item: item, app: app))
    }

    private var item: CatalogItem {
        detail.displayItem
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                backdrop
                VStack(alignment: .leading, spacing: 18) {
                    header
                    SmartPlaySection(
                        phase: detail.phase,
                        result: detail.result,
                        label: detail.playLabel,
                        noSourceReason: detail.noSourceReason,
                        onPlay: { stream in detail.play(stream) },
                        onSwitch: { showsSources = true },
                        onRetry: { detail.reloadStreams() }
                    )
                    if let synopsis = item.description, !synopsis.isEmpty {
                        Text(synopsis)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.82))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if detail.isSeries {
                        seriesSection
                    }
                }
                .padding(.horizontal, Theme.horizontalPadding)
                .padding(.top, -64)
                .padding(.bottom, 40)
            }
        }
        .scrollIndicators(.hidden)
        .ignoresSafeArea(edges: .top)
        .background(Theme.canvas)
        .overlay(alignment: .top) {
            topPills
        }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showsSources, onDismiss: playPendingStream) {
            SourceSheet(
                ranked: detail.result.ranked,
                bestID: detail.result.bestRanked?.id,
                onSelect: { stream in
                    pendingStream = stream
                    showsSources = false
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .glassSheetBackground()
        }
        .task {
            await detail.load()
        }
        .onDisappear {
            detail.cancelPeerScrape()
        }
    }

    private var backdrop: some View {
        ArtworkView(url: item.backgroundURL ?? item.posterURL, seed: item.id)
            .frame(maxWidth: .infinity)
            .frame(height: Self.backdropHeight)
            .overlay { HeroFade() }
            .accessibilityHidden(true)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.name)
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(3)
                .minimumScaleFactor(0.7)
            let metadata = metadataLine
            if !metadata.isEmpty {
                Text(metadata)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }

    private var metadataLine: String {
        var parts: [String] = []
        if let release = item.releaseInfo, !release.isEmpty {
            parts.append(release)
        } else if let year = item.year {
            parts.append(String(year))
        }
        if let runtime = detail.meta?.runtime, !runtime.isEmpty {
            parts.append(runtime)
        }
        if let genres = item.genres, !genres.isEmpty {
            parts.append(genres.prefix(2).joined(separator: ", "))
        }
        if let rating = item.imdbRating, !rating.isEmpty {
            parts.append("IMDb \(rating)")
        }
        return parts.joined(separator: " · ")
    }

    private var topPills: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text("Back")
                }
            }
            .buttonStyle(.glassPill)
            .accessibilityIdentifier("detail.back")

            Spacer()

            let saved = app.isInLibrary(item.id)
            Button {
                app.toggleLibrary(item)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: saved ? "checkmark" : "plus")
                    Text("Library")
                }
            }
            .buttonStyle(.glassPill)
            .accessibilityLabel(saved ? "In Library" : "Add to Library")
            .accessibilityIdentifier("detail.library")
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private var seriesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !detail.seasons.isEmpty {
                SeasonSelector(
                    seasons: detail.seasons,
                    selected: detail.selectedSeason,
                    onSelect: detail.selectSeason
                )
                .padding(.horizontal, -Theme.horizontalPadding)
            }
            EpisodeList(
                episodes: detail.episodes,
                selectedID: detail.selectedEpisode?.id,
                seed: item.id,
                progress: detail.episodeProgress,
                onSelect: detail.select
            )
        }
        .padding(.top, 6)
    }

    private func playPendingStream() {
        guard let stream = pendingStream else { return }
        pendingStream = nil
        detail.play(stream)
    }
}

#Preview {
    let model = AppModel.preview()
    return NavigationStack {
        TitleDetailView(item: SampleCatalog.severance, app: model)
    }
    .environmentObject(model)
}
