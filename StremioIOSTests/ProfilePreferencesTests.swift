import XCTest
@testable import StremioIOS

final class ProfilePreferencesTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var directory: URL!

    override func setUpWithError() throws {
        suiteName = "profile-tests-\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("profile-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: directory)
    }

    private func progress(_ id: String, position: Double, duration: Double = 1000, at seconds: TimeInterval) -> WatchProgress {
        WatchProgress(
            id: id,
            type: "movie",
            name: id,
            positionSeconds: position,
            durationSeconds: duration,
            updatedAt: Date(timeIntervalSince1970: seconds)
        )
    }

    func testStatsCountFinishedInProgressAndSaved() {
        let items = [
            progress("a", position: 950, at: 100),
            progress("b", position: 100, at: 200),
            progress("c", position: 1000, at: 300),
            progress("d", position: 400, at: 400)
        ]
        let stats = ProfileStats.compute(progress: items, libraryCount: 5)
        XCTAssertEqual(stats, ProfileStats(watched: 2, inProgress: 2, saved: 5))
    }

    func testStatsEmpty() {
        XCTAssertEqual(ProfileStats.compute(progress: [], libraryCount: 0), ProfileStats(watched: 0, inProgress: 0, saved: 0))
    }

    func testStatsMatchContinueWatchingStore() {
        let store = ContinueWatchingStore(directory: directory)
        store.upsert(progress("a", position: 990, at: 100))
        store.upsert(progress("b", position: 10, at: 200))
        store.upsert(progress("c", position: 300, at: 300))
        let stats = ProfileStats.compute(progress: store.all(), libraryCount: 1)
        XCTAssertEqual(stats.watched, store.all().filter(\.isFinished).count)
        XCTAssertEqual(stats.inProgress, store.active().count)
        XCTAssertEqual(stats.watched, 1)
        XCTAssertEqual(stats.inProgress, 2)
        XCTAssertEqual(stats.saved, 1)
    }

    func testPreferenceDefaultsWhenNothingSaved() {
        let store = SettingsStore(defaults: defaults, secureStore: InMemorySecureStore())
        XCTAssertEqual(store.defaultSubtitles, .ptBR)
        XCTAssertEqual(store.playerEngine, .avPlayer)
    }

    func testPreferencesPersistAcrossInstances() {
        let secure = InMemorySecureStore()
        let store = SettingsStore(defaults: defaults, secureStore: secure)
        store.defaultSubtitles = .off
        store.playerEngine = .vlcKit

        XCTAssertEqual(defaults.string(forKey: SettingsStore.defaultSubtitlesKey), "Off")
        XCTAssertEqual(defaults.string(forKey: SettingsStore.playerEngineKey), "VLCKit")

        let reloaded = SettingsStore(defaults: defaults, secureStore: secure)
        XCTAssertEqual(reloaded.defaultSubtitles, .off)
        XCTAssertEqual(reloaded.playerEngine, .vlcKit)

        reloaded.defaultSubtitles = .english
        let again = SettingsStore(defaults: defaults, secureStore: secure)
        XCTAssertEqual(again.defaultSubtitles, .english)
        XCTAssertEqual(again.smartPlayRules, SmartPlayRules())
        XCTAssertEqual(again.privacySettings, PrivacySettings())
    }

    func testUnknownRawValuesFallBackToDefaults() {
        defaults.set("Klingon", forKey: SettingsStore.defaultSubtitlesKey)
        defaults.set("mpv", forKey: SettingsStore.playerEngineKey)
        let store = SettingsStore(defaults: defaults, secureStore: InMemorySecureStore())
        XCTAssertEqual(store.defaultSubtitles, .ptBR)
        XCTAssertEqual(store.playerEngine, .avPlayer)
    }

    func testSubtitlePreferenceLanguages() {
        XCTAssertEqual(SubtitlePreference.ptBR.languages, ["pt-BR"])
        XCTAssertEqual(SubtitlePreference.english.languages, ["en"])
        XCTAssertTrue(SubtitlePreference.off.languages.isEmpty)
        XCTAssertNil(MediaTrackSelector.subtitleLanguage(audioLanguage: "en", preferred: SubtitlePreference.off.languages))
        XCTAssertEqual(MediaTrackSelector.subtitleLanguage(audioLanguage: "en", preferred: SubtitlePreference.ptBR.languages), "pt-BR")
        XCTAssertNil(MediaTrackSelector.subtitleLanguage(audioLanguage: "pt-BR", preferred: SubtitlePreference.ptBR.languages))
        XCTAssertTrue(PlayerEngine.avPlayer.isBundled)
        XCTAssertFalse(PlayerEngine.vlcKit.isBundled)
    }

    func testIdentityForLocalAndSignedInProfiles() {
        let local = ProfileIdentity.make(email: nil, isSignedIn: false)
        XCTAssertEqual(local.name, "Local Profile")
        XCTAssertEqual(local.subtitle, "Local Profile · No Account")
        XCTAssertEqual(local.initials, "LP")

        let signedIn = ProfileIdentity.make(email: "jane.doe@example.com", isSignedIn: true)
        XCTAssertEqual(signedIn.name, "jane.doe@example.com")
        XCTAssertEqual(signedIn.subtitle, "Stremio Account · Add-ons & Library synced")
        XCTAssertEqual(signedIn.initials, "JD")

        XCTAssertEqual(ProfileIdentity.initials(from: "viewer"), "VI")
        XCTAssertEqual(ProfileIdentity.initials(from: ""), "?")
    }

    func testClearingWatchHistoryRemovesPersistedProgress() {
        let store = ContinueWatchingStore(directory: directory)
        store.upsert(progress("a", position: 990, at: 100))
        store.upsert(progress("b", position: 10, at: 200))
        XCTAssertEqual(store.all().count, 2)

        store.removeAll()
        XCTAssertTrue(store.all().isEmpty)
        XCTAssertTrue(ContinueWatchingStore(directory: directory).all().isEmpty)
    }

    @MainActor
    func testAppModelClearWatchHistoryRefreshesState() {
        let model = AppModel(environment: .uiTesting())
        XCTAssertFalse(model.recentlyWatched.isEmpty)
        XCTAssertEqual(model.recentlyWatched.map(\.id), model.continueWatching.all().map(\.id))
        XCTAssertEqual(model.profileStats.inProgress, model.activeProgress.count)

        model.clearWatchHistory()
        XCTAssertTrue(model.recentlyWatched.isEmpty)
        XCTAssertTrue(model.activeProgress.isEmpty)
        XCTAssertTrue(model.continueWatching.all().isEmpty)
        XCTAssertEqual(model.profileStats, ProfileStats(watched: 0, inProgress: 0, saved: 0))
    }
}
