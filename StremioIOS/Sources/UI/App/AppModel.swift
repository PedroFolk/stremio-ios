import Combine
import Foundation

struct HomeHero: Identifiable {
    let item: CatalogItem
    let progress: WatchProgress?

    var id: String {
        item.id
    }
}

@MainActor
final class AppModel: ObservableObject {
    let isUITesting: Bool
    let settings: SettingsStore
    let continueWatching: ContinueWatchingStore
    let library: LibraryStore
    let lock: AppLock
    let account: StremioAccountManager
    let librarySync: StremioLibrarySyncer

    @Published private(set) var trending: [CatalogItem] = []
    @Published private(set) var activeProgress: [WatchProgress] = []
    @Published private(set) var recentlyWatched: [WatchProgress] = []
    @Published private(set) var libraryItems: [CatalogItem] = []
    @Published private(set) var isLoadingHome = false
    @Published private(set) var isUsingSampleCatalog = false
    @Published var playerRequest: PlayerRequest?

    @Published var searchQuery = ""
    @Published private(set) var searchResults: [CatalogItem] = []
    @Published private(set) var isSearching = false

    @Published var exploreFilter = ExploreFilter()

    private var searchTask: Task<Void, Never>?
    private var cachedClient: (privacy: PrivacySettings, client: StremioAddonClient)?
    private var cancellables = Set<AnyCancellable>()
    private var hasLoadedHome = false

    init(environment: LaunchEnvironment) {
        isUITesting = environment.isUITesting
        settings = SettingsStore(defaults: environment.defaults, secureStore: environment.secureStore)
        continueWatching = ContinueWatchingStore(directory: environment.storageDirectory)
        library = LibraryStore(directory: environment.storageDirectory)
        let faceIDLock = settings.privacySettings.faceIDLock && !environment.isUITesting
        lock = AppLock(locked: faceIDLock)
        let accountSettings = settings
        account = StremioAccountManager(
            store: StremioAccountStore(secureStore: environment.secureStore),
            settings: accountSettings,
            makeClient: { StremioAuthClient(privacy: accountSettings.privacySettings) }
        )
        librarySync = StremioLibrarySyncer(account: account, continueWatching: continueWatching, library: library)

        if environment.isUITesting {
            continueWatching.removeAll()
            SampleCatalog.seedProgress(now: Date()).forEach(continueWatching.upsert)
        }
        seedDefaultAddonIfNeeded(defaults: environment.defaults)

        activeProgress = continueWatching.active()
        recentlyWatched = continueWatching.all()
        libraryItems = library.all()

        settings.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        account.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        settings.$addons
            .dropFirst()
            .removeDuplicates()
            .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                Task { await self.reloadHome() }
            }
            .store(in: &cancellables)

        librarySync.onStoresChanged = { [weak self] in
            self?.refreshProgress()
            self?.refreshLibrary()
        }

        $searchQuery
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] query in self?.scheduleSearch(query) }
            .store(in: &cancellables)
    }

    static func preview() -> AppModel {
        AppModel(environment: .uiTesting())
    }

    var client: StremioAddonClient {
        let privacy = settings.privacySettings
        if let cachedClient, cachedClient.privacy == privacy {
            return cachedClient.client
        }
        let client = StremioAddonClient(privacy: privacy)
        cachedClient = (privacy, client)
        return client
    }

    var hero: HomeHero? {
        if let progress = activeProgress.first {
            return HomeHero(item: catalogItem(for: progress), progress: progress)
        }
        if let first = trending.first {
            return HomeHero(item: first, progress: nil)
        }
        return nil
    }

    var upNext: [WatchProgress] {
        continueWatching.upNext(excludingHero: hero?.id)
    }

    func catalogItem(for progress: WatchProgress) -> CatalogItem {
        if var known = trending.first(where: { $0.id == progress.id }) ?? SampleCatalog.item(id: progress.id) {
            known.poster = known.poster ?? progress.poster
            known.background = known.background ?? progress.background
            return known
        }
        return CatalogItem(
            id: progress.id,
            type: progress.type,
            name: progress.name,
            poster: progress.poster,
            background: progress.background
        )
    }

    func progress(for id: String) -> WatchProgress? {
        continueWatching.progress(for: id)
    }

    func refreshProgress() {
        activeProgress = continueWatching.active()
        recentlyWatched = continueWatching.all()
    }

    var profileStats: ProfileStats {
        ProfileStats.compute(progress: recentlyWatched, libraryCount: libraryItems.count)
    }

    var profileIdentity: ProfileIdentity {
        ProfileIdentity.make(email: account.email, isSignedIn: account.isSignedIn)
    }

    /// Pulls and merges the Stremio cloud library; published state is refreshed through
    /// `librarySync.onStoresChanged`. No-op while UI testing or signed out; concurrent calls share one sync.
    func syncStremioLibrary() async {
        guard !isUITesting, account.isSignedIn else { return }
        await librarySync.sync()
    }

    /// Forwards a playback progress save to the cloud (throttled unless `forcePush`).
    func progressSaved(_ progress: WatchProgress, forcePush: Bool) {
        guard !isUITesting else { return }
        librarySync.progressSaved(progress, force: forcePush)
    }

    func clearWatchHistory() {
        continueWatching.removeAll()
        refreshProgress()
    }

    func loadHomeIfNeeded() async {
        guard !hasLoadedHome else { return }
        hasLoadedHome = true
        await reloadHome()
    }

    func reloadHome() async {
        refreshProgress()
        if isUITesting {
            trending = SampleCatalog.trending
            isUsingSampleCatalog = true
            return
        }
        isLoadingHome = true
        defer { isLoadingHome = false }
        let librarySyncTask = Task { await self.syncStremioLibrary() }
        let addons = settings.enabledAddons
        let addonClient = self.client
        async let movies = addonClient.catalogs(addons: addons, type: "movie")
        async let series = addonClient.catalogs(addons: addons, type: "series")
        let movieItems = await movies
        let seriesItems = await series
        let merged = Self.interleave(movieItems, seriesItems)
        if merged.isEmpty {
            trending = SampleCatalog.trending
            isUsingSampleCatalog = true
        } else {
            trending = merged
            isUsingSampleCatalog = false
        }
        await librarySyncTask.value
    }

    var usesSampleContent: Bool {
        isUITesting || isUsingSampleCatalog
    }

    func meta(for item: CatalogItem) async -> MetaDetail {
        if isUITesting {
            return SampleCatalog.meta(for: item)
        }
        if let live = try? await client.meta(addons: settings.enabledAddons, type: item.type, id: item.id) {
            return live
        }
        if SampleCatalog.contains(id: item.id) {
            return SampleCatalog.meta(for: item)
        }
        return MetaDetail(item: item)
    }

    func streams(for item: CatalogItem, videoID: String) async -> [StreamSource] {
        if isUITesting {
            return SampleCatalog.streams(for: videoID)
        }
        let live = await client.streams(addons: settings.enabledAddons, type: item.type, videoId: videoID)
        if live.isEmpty, isUsingSampleCatalog, SampleCatalog.contains(id: item.id) {
            return SampleCatalog.streams(for: videoID)
        }
        return live
    }

    func rank(_ streams: [StreamSource], livePeers: [String: Int] = [:]) -> SmartPlayResult {
        SmartPlayEngine.rank(streams, rules: settings.smartPlayRules, privacy: settings.privacySettings, livePeers: livePeers)
    }

    func play(item: CatalogItem, stream: StreamSource, episode: Episode?) {
        let videoID = episode?.id ?? item.id
        playerRequest = PlayerRequest(
            metaId: item.id,
            type: item.type,
            name: item.name,
            poster: item.poster,
            background: item.background,
            videoId: videoID,
            season: episode?.season,
            episode: episode?.episode,
            stream: stream
        )
    }

    func quickPlay(_ hero: HomeHero) async -> Bool {
        let item = hero.item
        var episode: Episode?
        if item.isSeries {
            if let progress = hero.progress, let videoID = progress.videoId, !progress.isFinished {
                episode = Episode(id: videoID, season: progress.season, episode: progress.episode)
            } else {
                let detail = await self.meta(for: item)
                episode = Self.defaultEpisode(in: detail, progress: hero.progress)
            }
            guard episode != nil else { return false }
        }
        let found = await self.streams(for: item, videoID: episode?.id ?? item.id)
        guard let best = rank(found).best else { return false }
        play(item: item, stream: best, episode: episode)
        return true
    }

    static func defaultEpisode(in meta: MetaDetail, progress: WatchProgress?) -> Episode? {
        if let videoID = progress?.videoId, let match = meta.videos.first(where: { $0.id == videoID }) {
            return match
        }
        let season = meta.seasons.first { $0 > 0 } ?? meta.seasons.first
        guard let season else { return nil }
        return meta.episodes(inSeason: season).first
    }

    func isInLibrary(_ id: String) -> Bool {
        libraryItems.contains { $0.id == id }
    }

    func toggleLibrary(_ item: CatalogItem) {
        let isSaved = library.toggle(item)
        libraryItems = library.all()
        if !isUITesting {
            librarySync.libraryChanged(item, isSaved: isSaved)
        }
    }

    func refreshLibrary() {
        libraryItems = library.all()
    }

    func addAddon(rawURL: String) async throws {
        let config: AddonConfig
        if isUITesting {
            let url = try client.manifestURL(from: rawURL)
            config = AddonConfig(manifestURL: url.absoluteString, isEnabled: true, name: url.host)
        } else {
            config = try await client.addon(from: rawURL)
        }
        try settings.addAddon(config)
    }

    @discardableResult
    func signInToStremio(email: String, password: String) async -> Bool {
        let before = settings.addons
        let signedIn = await account.signIn(email: email, password: password)
        if signedIn {
            if settings.addons == before {
                await reloadHome()
            } else {
                await syncStremioLibrary()
            }
        }
        return signedIn
    }

    func syncStremioAddons() async {
        let before = settings.addons
        if await account.syncAddons(), settings.addons == before {
            await reloadHome()
        } else {
            await syncStremioLibrary()
        }
    }

    func signOutOfStremio() {
        account.signOut()
        librarySync.reset()
    }

    private func scheduleSearch(_ query: String) {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            isSearching = false
            return
        }
        isSearching = true
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self else { return }
            let results = await self.search(trimmed)
            guard !Task.isCancelled else { return }
            self.searchResults = results
            self.isSearching = false
        }
    }

    private func search(_ query: String) async -> [CatalogItem] {
        if isUITesting {
            return SampleCatalog.search(query)
        }
        let live = await client.search(query, addons: settings.enabledAddons)
        guard isUsingSampleCatalog else { return live }
        return StremioAddonClient.dedupedItems([live, SampleCatalog.search(query)])
    }

    private func seedDefaultAddonIfNeeded(defaults: UserDefaults) {
        guard !defaults.bool(forKey: LaunchEnvironment.seededDefaultAddonKey) else { return }
        if settings.addons.isEmpty {
            try? settings.addAddon(StremioAddonClient.defaultAddon)
        }
        defaults.set(true, forKey: LaunchEnvironment.seededDefaultAddonKey)
    }

    static func interleave(_ first: [CatalogItem], _ second: [CatalogItem]) -> [CatalogItem] {
        var result: [CatalogItem] = []
        var seen = Set<String>()
        for index in 0..<max(first.count, second.count) {
            for list in [first, second] where index < list.count {
                if seen.insert(list[index].id).inserted {
                    result.append(list[index])
                }
            }
        }
        return result
    }
}
