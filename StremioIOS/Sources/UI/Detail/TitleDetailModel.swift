import Combine
import Foundation

@MainActor
final class TitleDetailModel: ObservableObject {
    enum StreamPhase: Equatable {
        case idle
        case loading
        case loaded
    }

    let item: CatalogItem

    @Published private(set) var meta: MetaDetail?
    @Published private(set) var selectedSeason: Int?
    @Published private(set) var selectedEpisode: Episode?
    @Published private(set) var streams: [StreamSource] = []
    @Published private(set) var result: SmartPlayResult = .empty
    @Published private(set) var phase: StreamPhase = .idle

    private let app: AppModel
    private var streamTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    init(item: CatalogItem, app: AppModel) {
        self.item = item
        self.app = app
        app.settings.$smartPlayRules
            .combineLatest(app.settings.$privacySettings)
            .sink { [weak self] rules, privacy in
                guard let self else { return }
                self.result = SmartPlayEngine.rank(self.streams, rules: rules, privacy: privacy)
            }
            .store(in: &cancellables)
    }

    var isSeries: Bool {
        meta?.isSeries ?? item.isSeries
    }

    var displayItem: CatalogItem {
        meta?.catalogItem ?? item
    }

    var seasons: [Int] {
        guard let meta else { return [] }
        let regular = meta.seasons.filter { $0 > 0 }
        return regular.isEmpty ? meta.seasons : regular
    }

    var episodes: [Episode] {
        guard let meta, let selectedSeason else { return [] }
        return meta.episodes(inSeason: selectedSeason)
    }

    /// Explains an empty Smart Play result for the current streams and privacy rules.
    var noSourceReason: NoSourceReason {
        NoSourceReason.evaluate(streams: streams, privacy: app.settings.privacySettings)
    }

    var progress: WatchProgress? {
        app.progress(for: item.id)
    }

    func load() async {
        guard meta == nil else { return }
        let detail = await app.meta(for: item)
        meta = detail
        guard isSeries else {
            await loadStreams(videoID: item.id)
            return
        }
        let saved = self.progress
        let initialSeason: Int?
        if let season = saved?.season, seasons.contains(season) {
            initialSeason = season
        } else {
            initialSeason = seasons.first
        }
        selectedSeason = initialSeason
        let episode = AppModel.defaultEpisode(in: detail, progress: saved).flatMap { candidate in
            candidate.season == initialSeason ? candidate : nil
        } ?? episodes.first
        if let episode {
            select(episode)
        } else {
            streams = []
            rerank()
            phase = .loaded
        }
    }

    func selectSeason(_ season: Int) {
        guard season != selectedSeason else { return }
        selectedSeason = season
        if let first = episodes.first {
            select(first)
        }
    }

    func select(_ episode: Episode) {
        selectedEpisode = episode
        streamTask?.cancel()
        streamTask = Task { [weak self] in
            await self?.loadStreams(videoID: episode.id)
        }
    }

    func reloadStreams() {
        if let selectedEpisode {
            select(selectedEpisode)
        } else if !isSeries {
            streamTask?.cancel()
            streamTask = Task { [weak self] in
                guard let self else { return }
                await self.loadStreams(videoID: self.item.id)
            }
        }
    }

    func episodeProgress(_ episode: Episode) -> Double? {
        guard let progress, progress.videoId == episode.id, progress.fraction > 0 else { return nil }
        return progress.fraction
    }

    var playLabel: String {
        if isSeries {
            if let episode = selectedEpisode, let season = episode.season, let number = episode.episode {
                return "Play S\(season) · E\(number)"
            }
            return "Play"
        }
        if let progress, !progress.isFinished, progress.positionSeconds > 0 {
            return "Resume"
        }
        return "Play"
    }

    func play(_ stream: StreamSource) {
        app.play(item: displayItem, stream: stream, episode: isSeries ? selectedEpisode : nil)
    }

    private func loadStreams(videoID: String) async {
        phase = .loading
        streams = []
        rerank()
        let found = await app.streams(for: item, videoID: videoID)
        guard !Task.isCancelled else { return }
        streams = found
        rerank()
        phase = .loaded
    }

    private func rerank() {
        result = app.rank(streams)
    }
}
