import XCTest
@testable import StremioIOS

final class StremioLibrarySyncTests: XCTestCase {
    private let getURL = "https://api.strem.io/api/datastoreGet"
    private let putURL = "https://api.strem.io/api/datastorePut"

    private var directory: URL!

    override func setUpWithError() throws {
        StubURLProtocol.reset()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("library-sync-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        StubURLProtocol.reset()
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - Helpers

    private func makeClient() -> StremioAuthClient {
        StremioAuthClient(session: StubURLProtocol.makeSession(), validator: PrivacyURLValidator(settings: PrivacySettings()))
    }

    private func date(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSince1970: seconds)
    }

    private func jsonObject(_ data: Data?) throws -> [String: Any] {
        let data = try XCTUnwrap(data)
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func local(_ id: String, position: Double = 100, duration: Double = 1000, at seconds: TimeInterval, type: String = "movie") -> WatchProgress {
        WatchProgress(id: id, type: type, name: id, positionSeconds: position, durationSeconds: duration, updatedAt: date(seconds))
    }

    private func remote(
        _ id: String,
        offsetMs: Int64 = 0,
        durationMs: Int64 = 0,
        lastWatched: TimeInterval? = nil,
        mtime: TimeInterval? = nil,
        removed: Bool = false,
        temp: Bool = false,
        flaggedWatched: Int = 0,
        videoId: String? = nil,
        type: String = "movie"
    ) -> StremioLibraryItem {
        StremioLibraryItem(
            id: id,
            name: "Remote \(id)",
            type: type,
            poster: "https://img.test/\(id).jpg",
            removed: removed,
            temp: temp,
            mtime: mtime.map(date),
            state: StremioLibraryItemState(
                lastWatched: lastWatched.map(date),
                timeOffset: offsetMs,
                duration: durationMs,
                videoId: videoId,
                flaggedWatched: flaggedWatched
            )
        )
    }

    private var realisticResponse: String {
        """
        {"result": [
          {"_id": "tt0111161", "name": "The Shawshank Redemption", "type": "movie", "poster": "https://img.test/shawshank.jpg",
           "posterShape": "poster", "removed": false, "temp": false,
           "_ctime": "2026-01-01T10:00:00.000Z", "_mtime": "2026-02-01T10:00:00Z",
           "state": {"lastWatched": "2026-02-01T09:59:00.250Z", "timeOffset": "3600000", "duration": 8520000,
                     "video_id": "tt0111161", "flaggedWatched": 0, "timesWatched": 0, "timeWatched": 3600000,
                     "overallTimeWatched": "3600000", "watched": null, "noNotif": 0, "lastVidReleased": "x"},
           "behaviorHints": {"defaultVideoId": "tt0111161", "hasScheduledVideos": false}},
          {"_id": "tt0944947", "name": "Game of Thrones", "type": "series", "removed": 1, "temp": 1,
           "_mtime": 1767261600000,
           "state": {"lastWatched": "2026-01-02T08:00:00Z", "timeOffset": 1200500, "duration": 3600000,
                     "video_id": "tt0944947:2:5", "noNotif": "true", "flaggedWatched": true}},
          {"_id": "tt1375666", "name": "Inception", "type": "movie", "removed": false, "temp": false,
           "_mtime": "2026-01-03T00:00:00Z"},
          {"_id": "", "name": "Empty id"},
          {"name": "Missing id"},
          "garbage",
          {"_id": "tt7", "name": null, "type": "movie", "state": "oops", "removed": "no", "_mtime": 1767225600}
        ]}
        """
    }

    // MARK: - API

    func testDatastoreGetSendsBodyAndDecodesLeniently() async throws {
        StubURLProtocol.stub(getURL, json: realisticResponse)

        let items = try await makeClient().libraryItems(authKey: "auth-123")

        let request = try XCTUnwrap(StubURLProtocol.recordedRequests.last)
        XCTAssertEqual(request.url, getURL)
        XCTAssertEqual(request.method, "POST")
        let body = try jsonObject(request.body)
        XCTAssertEqual(body["authKey"] as? String, "auth-123")
        XCTAssertEqual(body["collection"] as? String, "libraryItem")
        XCTAssertEqual((body["ids"] as? [Any])?.count, 0)
        XCTAssertEqual(body["all"] as? Bool, true)

        XCTAssertEqual(items.map(\.id), ["tt0111161", "tt0944947", "tt1375666", "tt7"])

        let shawshank = items[0]
        XCTAssertTrue(shawshank.isInLibrary)
        XCTAssertEqual(shawshank.ctime, date(1_767_261_600))
        XCTAssertEqual(shawshank.mtime, date(1_769_940_000))
        XCTAssertEqual(try XCTUnwrap(shawshank.state.lastWatched).timeIntervalSince1970, 1_769_939_940.25, accuracy: 0.001)
        XCTAssertEqual(shawshank.state.timeOffset, 3_600_000)
        XCTAssertEqual(shawshank.state.overallTimeWatched, 3_600_000)
        XCTAssertFalse(shawshank.state.noNotif)
        XCTAssertNil(shawshank.state.watched)
        XCTAssertEqual(shawshank.state.extra["lastVidReleased"], .string("x"))
        XCTAssertNotNil(shawshank.extra["behaviorHints"])

        let thrones = items[1]
        XCTAssertTrue(thrones.removed)
        XCTAssertTrue(thrones.temp)
        XCTAssertFalse(thrones.isRemoved)
        XCTAssertFalse(thrones.isInLibrary)
        XCTAssertEqual(thrones.mtime, date(1_767_261_600))
        XCTAssertTrue(thrones.state.noNotif)
        XCTAssertEqual(thrones.state.flaggedWatched, 1)

        XCTAssertFalse(items[2].state.hasWatchActivity)
        XCTAssertEqual(items[3].name, "")
        XCTAssertFalse(items[3].removed)
        XCTAssertEqual(items[3].state, StremioLibraryItemState())
        XCTAssertEqual(items[3].mtime, date(1_767_225_600))

        let movie = try XCTUnwrap(StremioLibrarySync.progress(from: shawshank))
        XCTAssertEqual(movie.positionSeconds, 3600)
        XCTAssertEqual(movie.durationSeconds, 8520)
        XCTAssertEqual(movie.videoId, "tt0111161")
        XCTAssertEqual(movie.poster, "https://img.test/shawshank.jpg")

        let episode = try XCTUnwrap(StremioLibrarySync.progress(from: thrones))
        XCTAssertEqual(episode.positionSeconds, 1200.5)
        XCTAssertEqual(episode.durationSeconds, 3600)
        XCTAssertEqual(episode.season, 2)
        XCTAssertEqual(episode.episode, 5)
        XCTAssertEqual(episode.updatedAt, date(1_767_340_800))

        XCTAssertNil(StremioLibrarySync.progress(from: items[2]), "Saved but never watched")
    }

    func testDatastoreGetSurfacesErrors() async {
        StubURLProtocol.stub(getURL, json: #"{"error": {"message": "Session does not exist"}}"#)
        do {
            _ = try await makeClient().libraryItems(authKey: "expired")
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? StremioAuthError, .api("Session does not exist"))
        }
        do {
            _ = try await makeClient().libraryItems(authKey: "")
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? StremioAuthError, .notSignedIn)
        }
    }

    func testDatastorePutEncodesChangesAndAcceptsAnyResult() async throws {
        let now = date(1_767_398_400)
        let progress = WatchProgress(
            id: "tt0944947",
            type: "series",
            name: "Game of Thrones",
            videoId: "tt0944947:2:5",
            season: 2,
            episode: 5,
            positionSeconds: 1200.5,
            durationSeconds: 3600,
            updatedAt: date(1_767_340_800)
        )
        let changes = StremioLibrarySync.changes(progress: [progress], known: [:], now: now)
        StubURLProtocol.stub(putURL, json: #"{"result": {"success": true}}"#)

        try await makeClient().putLibraryItems(changes, authKey: "auth-123")

        let request = try XCTUnwrap(StubURLProtocol.recordedRequests.last)
        XCTAssertEqual(request.url, putURL)
        let body = try jsonObject(request.body)
        XCTAssertEqual(body["authKey"] as? String, "auth-123")
        XCTAssertEqual(body["collection"] as? String, "libraryItem")
        let sent = try XCTUnwrap((body["changes"] as? [[String: Any]])?.first)
        XCTAssertEqual(sent["_id"] as? String, "tt0944947")
        XCTAssertEqual(sent["type"] as? String, "series")
        XCTAssertEqual(sent["removed"] as? Bool, true, "Unknown items are pushed as watched-only")
        XCTAssertEqual(sent["temp"] as? Bool, true)
        XCTAssertEqual(sent["_mtime"] as? String, "2026-01-03T00:00:00.000Z")
        XCTAssertEqual(sent["_ctime"] as? String, "2026-01-03T00:00:00.000Z")
        XCTAssertNotNil(sent["behaviorHints"] as? [String: Any])
        let state = try XCTUnwrap(sent["state"] as? [String: Any])
        XCTAssertEqual(state["timeOffset"] as? Int, 1_200_500)
        XCTAssertEqual(state["duration"] as? Int, 3_600_000)
        XCTAssertEqual(state["video_id"] as? String, "tt0944947:2:5")
        XCTAssertEqual(state["lastWatched"] as? String, "2026-01-02T08:00:00.000Z")
        XCTAssertEqual(state["season"] as? Int, 2)
        XCTAssertEqual(state["episode"] as? Int, 5)

        for result in [#"{"result": true}"#, #"{"result": {}}"#, #"{}"#] {
            StubURLProtocol.stub(putURL, json: result)
            try await makeClient().putLibraryItems(changes, authKey: "auth-123")
        }

        StubURLProtocol.stub(putURL, json: #"{"error": {"message": "Session does not exist"}}"#)
        do {
            try await makeClient().putLibraryItems(changes, authKey: "auth-123")
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? StremioAuthError, .api("Session does not exist"))
        }
        StubURLProtocol.stub(putURL, status: 500, json: "oops")
        do {
            try await makeClient().putLibraryItems(changes, authKey: "auth-123")
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? StremioAuthError, .badStatus(500))
        }
    }

    func testRoundTripPreservesUnknownFields() throws {
        let data = Data(#"{"_id": "tt1", "name": "One", "type": "movie", "behaviorHints": {"defaultVideoId": "tt1"}, "state": {"timeOffset": 5, "lastVidReleased": "2026-01-01T00:00:00.000Z"}}"#.utf8)
        let item = try JSONDecoder().decode(StremioLibraryItem.self, from: data)
        let encoded = try jsonObject(try JSONEncoder().encode(item))
        XCTAssertEqual((encoded["behaviorHints"] as? [String: Any])?["defaultVideoId"] as? String, "tt1")
        let state = try XCTUnwrap(encoded["state"] as? [String: Any])
        XCTAssertEqual(state["lastVidReleased"] as? String, "2026-01-01T00:00:00.000Z")
        XCTAssertEqual(state["timeOffset"] as? Int, 5)
        XCTAssertEqual(try JSONDecoder().decode(StremioLibraryItem.self, from: try JSONEncoder().encode(item)), item)
    }

    // MARK: - Mapping

    func testMappingWatchedFinishedAndSeriesParsing() throws {
        XCTAssertNil(StremioLibrarySync.progress(from: remote("saved", mtime: 100)), "Never watched")
        XCTAssertNil(StremioLibrarySync.progress(from: remote("gone", offsetMs: 5000, durationMs: 9000, lastWatched: 100, removed: true)))
        XCTAssertNotNil(StremioLibrarySync.progress(from: remote("temp", offsetMs: 5000, durationMs: 9000, removed: true, temp: true)))

        let flagged = try XCTUnwrap(StremioLibrarySync.progress(from: remote("flagged", durationMs: 7_200_000, mtime: 50, flaggedWatched: 1)))
        XCTAssertTrue(flagged.isFinished)
        XCTAssertEqual(flagged.positionSeconds, 7200)
        XCTAssertEqual(flagged.updatedAt, date(50), "Falls back to _mtime")

        let flaggedNoDuration = try XCTUnwrap(StremioLibrarySync.progress(from: remote("flagged-0", flaggedWatched: 1)))
        XCTAssertTrue(flaggedNoDuration.isFinished)
        XCTAssertEqual(flaggedNoDuration.updatedAt, .distantPast)

        let overrun = try XCTUnwrap(StremioLibrarySync.progress(from: remote("overrun", offsetMs: 9000, durationMs: 5000, lastWatched: 10)))
        XCTAssertEqual(overrun.positionSeconds, 5)

        var withState = remote("tt9:1:1", offsetMs: 1000, durationMs: 2000, lastWatched: 10, videoId: "tt9:3:4", type: "series")
        withState.state.season = 7
        let explicit = try XCTUnwrap(StremioLibrarySync.progress(from: withState))
        XCTAssertEqual(explicit.season, 7)
        XCTAssertEqual(explicit.episode, 4)

        let parsed = StremioLibrarySync.episodeNumbers(fromVideoId: "tt0944947:10:2")
        XCTAssertEqual(parsed?.season, 10)
        XCTAssertEqual(parsed?.episode, 2)
        XCTAssertNil(StremioLibrarySync.episodeNumbers(fromVideoId: "tt0944947"))
        XCTAssertNil(StremioLibrarySync.episodeNumbers(fromVideoId: "tt1:x:2"))
        XCTAssertNil(StremioLibrarySync.episodeNumbers(fromVideoId: nil))
    }

    // MARK: - Merge

    func testMergeNewestWins() {
        let localItems = [
            local("remote-newer", position: 100, at: 1000),
            local("local-newer", position: 600, at: 5000),
            local("tie", position: 300, at: 2000),
            local("local-only", at: 3000)
        ]
        let remoteItems = [
            remote("remote-newer", offsetMs: 400_000, durationMs: 1_000_000, lastWatched: 4000, mtime: 4000),
            remote("local-newer", offsetMs: 200_000, durationMs: 1_000_000, lastWatched: 1000, mtime: 9000),
            remote("tie", offsetMs: 900_000, durationMs: 1_000_000, lastWatched: 2000.4),
            remote("remote-only", offsetMs: 50_000, durationMs: 1_000_000, lastWatched: 6000)
        ]

        let result = StremioLibrarySync.mergeProgress(local: localItems, remote: remoteItems)

        XCTAssertEqual(result.progress.map(\.id), ["remote-only", "local-newer", "remote-newer", "local-only", "tie"])
        let byID = Dictionary(uniqueKeysWithValues: result.progress.map { ($0.id, $0) })
        XCTAssertEqual(byID["remote-newer"]?.positionSeconds, 400)
        XCTAssertEqual(byID["remote-newer"]?.name, "Remote remote-newer")
        XCTAssertEqual(byID["local-newer"]?.positionSeconds, 600, "lastWatched wins over a newer _mtime")
        XCTAssertEqual(byID["tie"]?.positionSeconds, 300, "Ties keep local")
        XCTAssertEqual(byID["remote-only"]?.positionSeconds, 50)
        XCTAssertEqual(result.pushes.map(\.id), ["local-newer", "local-only"])
    }

    func testMergeRemovedAndNeverWatched() {
        let localItems = [
            local("removed-later", at: 1000),
            local("removed-earlier", at: 5000),
            local("saved-only-remote", at: 2000)
        ]
        let remoteItems = [
            remote("removed-later", offsetMs: 10_000, durationMs: 100_000, lastWatched: 500, mtime: 3000, removed: true),
            remote("removed-earlier", mtime: 3000, removed: true),
            remote("removed-unknown", offsetMs: 10_000, durationMs: 100_000, lastWatched: 500, mtime: 3000, removed: true),
            remote("saved-only-remote", mtime: 9000),
            remote("library-only", mtime: 9000)
        ]

        let result = StremioLibrarySync.mergeProgress(local: localItems, remote: remoteItems)

        XCTAssertEqual(Set(result.progress.map(\.id)), ["removed-earlier", "saved-only-remote"])
        XCTAssertEqual(Set(result.pushes.map(\.id)), ["removed-earlier", "saved-only-remote"])
    }

    func testMergeLibrary() {
        let localItems = [
            CatalogItem(id: "kept", type: "movie", name: "Kept"),
            CatalogItem(id: "removed-remotely", type: "movie", name: "Removed"),
            CatalogItem(id: "watched-only-remotely", type: "series", name: "Temp")
        ]
        let remoteItems = [
            remote("kept", mtime: 1),
            remote("removed-remotely", mtime: 2, removed: true),
            remote("watched-only-remotely", offsetMs: 1, lastWatched: 1, removed: true, temp: true),
            remote("added-old", mtime: 10),
            remote("added-new", mtime: 20),
            remote("temp-remote", offsetMs: 1, lastWatched: 5, removed: false, temp: true)
        ]

        let result = StremioLibrarySync.mergeLibrary(local: localItems, remote: remoteItems)

        XCTAssertEqual(result.items.map(\.id), ["kept", "watched-only-remotely", "added-new", "added-old"])
        XCTAssertEqual(result.items[2].name, "Remote added-new")
        XCTAssertEqual(result.items[2].poster, "https://img.test/added-new.jpg")
        XCTAssertEqual(result.pushes.map(\.id), ["watched-only-remotely"])
    }

    func testChangesPreserveMembershipAndFields() throws {
        let now = date(10_000)
        var saved = remote("saved", offsetMs: 1000, durationMs: 100_000, lastWatched: 50, mtime: 60)
        saved.ctime = date(1)
        saved.state.watched = "bitfield"
        saved.extra = ["behaviorHints": .object(["defaultVideoId": .string("saved")])]
        let dismissed = remote("dismissed", offsetMs: 1000, durationMs: 100_000, lastWatched: 50, mtime: 60, removed: true)
        let known = ["saved": saved, "dismissed": dismissed]

        let changes = StremioLibrarySync.changes(
            progress: [local("saved", position: 950, at: 9000), local("dismissed", at: 9000)],
            known: known,
            now: now
        )

        XCTAssertEqual(changes.map(\.id), ["dismissed", "saved"])
        let savedChange = changes[1]
        XCTAssertFalse(savedChange.removed)
        XCTAssertFalse(savedChange.temp)
        XCTAssertEqual(savedChange.ctime, date(1))
        XCTAssertEqual(savedChange.mtime, now)
        XCTAssertEqual(savedChange.state.watched, "bitfield")
        XCTAssertEqual(savedChange.extra, saved.extra)
        XCTAssertEqual(savedChange.state.timeOffset, 950_000)
        XCTAssertEqual(savedChange.state.duration, 1_000_000)
        XCTAssertEqual(savedChange.state.lastWatched, date(9000))
        XCTAssertEqual(savedChange.state.flaggedWatched, 1, "Finished locally")
        XCTAssertTrue(changes[0].removed)
        XCTAssertTrue(changes[0].temp, "Removed title played again becomes watched-only")

        let unsave = StremioLibrarySync.changes(unsaved: [CatalogItem(id: "saved", type: "movie", name: "x")], known: known, now: now)
        XCTAssertTrue(unsave[0].removed)
        XCTAssertTrue(unsave[0].temp, "Watched titles stay in Continue Watching")
        let unsaveUnknown = StremioLibrarySync.changes(unsaved: [CatalogItem(id: "new", type: "movie", name: "New")], known: known, now: now)
        XCTAssertTrue(unsaveUnknown[0].isRemoved)
        let save = StremioLibrarySync.changes(saved: [CatalogItem(id: "dismissed", type: "movie", name: "x")], known: known, now: now)
        XCTAssertTrue(save[0].isInLibrary)
        XCTAssertEqual(save[0].state.timeOffset, 1000)
    }

    func testFreshnessTolerance() {
        XCTAssertEqual(StremioLibrarySync.compare(remote: date(100.5), local: date(100)), .same)
        XCTAssertEqual(StremioLibrarySync.compare(remote: date(102), local: date(100)), .remoteNewer)
        XCTAssertEqual(StremioLibrarySync.compare(remote: date(100), local: date(102)), .localNewer)
    }

    func testActiveExcludesZeroPositionHistory() {
        let store = ContinueWatchingStore(directory: directory)
        store.upsert(local("rewound", position: 0, at: 200))
        store.upsert(local("watching", position: 10, at: 100))
        XCTAssertEqual(store.all().count, 2)
        XCTAssertEqual(store.active().map(\.id), ["watching"])
    }

    // MARK: - Syncer

    @MainActor
    private func makeSyncer(signedIn: Bool, now: @escaping () -> Date = { Date() }) throws -> (StremioLibrarySyncer, ContinueWatchingStore, LibraryStore) {
        let secure = InMemorySecureStore()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "library-sync-\(UUID().uuidString)"))
        let settings = SettingsStore(defaults: defaults, secureStore: secure)
        let accountStore = StremioAccountStore(secureStore: secure)
        if signedIn {
            try accountStore.save(StremioAccountCredentials(authKey: "auth-123", email: "viewer@example.com"))
        }
        let account = StremioAccountManager(store: accountStore, settings: settings, makeClient: { [unowned self] in self.makeClient() })
        let continueWatching = ContinueWatchingStore(directory: directory)
        let library = LibraryStore(directory: directory)
        let syncer = StremioLibrarySyncer(account: account, continueWatching: continueWatching, library: library, now: now)
        return (syncer, continueWatching, library)
    }

    /// Fire-and-forget pushes from other tests may still land, so match on body content too.
    private func waitForRequest(_ url: String, containing text: String) async throws -> StubURLProtocol.RecordedRequest? {
        for _ in 0..<300 {
            let match = StubURLProtocol.recordedRequests.first { request in
                request.url == url && request.body.map { String(decoding: $0, as: UTF8.self).contains(text) } == true
            }
            if let request = match {
                return request
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        return nil
    }

    @MainActor
    func testSyncMergesStoresAndPushesLocalChanges() async throws {
        let (syncer, continueWatching, library) = try makeSyncer(signedIn: true)
        continueWatching.upsert(local("tt0111161", position: 60, duration: 8520, at: 1_767_225_600))
        continueWatching.upsert(local("local-only", at: 1_767_225_600))
        library.add(CatalogItem(id: "local-saved", type: "movie", name: "Local"))
        library.add(CatalogItem(id: "tt-removed", type: "movie", name: "Removed"))
        StubURLProtocol.stub(getURL, json: """
        {"result": [
          {"_id": "tt0111161", "name": "The Shawshank Redemption", "type": "movie", "removed": false, "temp": false,
           "_mtime": "2026-02-01T10:00:00Z", "state": {"lastWatched": "2026-02-01T09:59:00Z", "timeOffset": 3600000, "duration": 8520000}},
          {"_id": "tt1375666", "name": "Inception", "type": "movie", "removed": false, "temp": false, "_mtime": "2026-01-03T00:00:00Z"},
          {"_id": "tt-removed", "name": "Removed", "type": "movie", "removed": true, "temp": false, "_mtime": "2026-01-03T00:00:00Z"}
        ]}
        """)
        StubURLProtocol.stub(putURL, json: #"{"result": {"success": true}}"#)

        let changed = await syncer.sync()

        XCTAssertTrue(changed)
        XCTAssertEqual(continueWatching.progress(for: "tt0111161")?.positionSeconds, 3600)
        XCTAssertNotNil(continueWatching.progress(for: "local-only"))
        XCTAssertNil(continueWatching.progress(for: "tt1375666"), "Library-only titles are not Continue Watching")
        XCTAssertEqual(library.all().map(\.id), ["local-saved", "tt0111161", "tt1375666"])
        XCTAssertEqual(syncer.remoteItems["tt1375666"]?.name, "Inception")

        let recorded = try await waitForRequest(putURL, containing: "local-saved")
        let put = try XCTUnwrap(recorded, "Expected a datastorePut")
        let body = try jsonObject(put.body)
        let changes = try XCTUnwrap(body["changes"] as? [[String: Any]])
        XCTAssertEqual(changes.compactMap { $0["_id"] as? String }, ["local-only", "local-saved"])
        XCTAssertEqual(changes[0]["temp"] as? Bool, true)
        XCTAssertEqual(changes[1]["removed"] as? Bool, false)
        XCTAssertEqual(changes[1]["temp"] as? Bool, false)

        StubURLProtocol.reset()
        StubURLProtocol.stub(getURL, json: #"{"result": []}"#)
        _ = await syncer.sync()
        XCTAssertEqual(continueWatching.all().count, 2, "Failed pushes never drop local data")
    }

    @MainActor
    func testSyncIsSingleFlightAndSkippedWhenSignedOut() async throws {
        let (signedOut, _, _) = try makeSyncer(signedIn: false)
        let skipped = await signedOut.sync()
        XCTAssertFalse(skipped)
        XCTAssertFalse(StubURLProtocol.recordedRequests.contains { $0.url == getURL })
        signedOut.progressSaved(local("a", at: 1), force: true)
        XCTAssertTrue(signedOut.remoteItems.isEmpty)

        let (syncer, _, _) = try makeSyncer(signedIn: true)
        StubURLProtocol.stub(getURL, json: #"{"result": []}"#)
        async let first = syncer.sync()
        async let second = syncer.sync()
        _ = await (first, second)
        XCTAssertEqual(StubURLProtocol.recordedRequests.filter { $0.url == getURL }.count, 1)
    }

    @MainActor
    func testProgressPushesAreThrottledUnlessForced() async throws {
        var clock = date(1000)
        let (throttled, _, _) = try makeSyncer(signedIn: true, now: { clock })
        StubURLProtocol.stub(getURL, json: #"{"result": []}"#)
        await throttled.sync()
        XCTAssertTrue(throttled.hasPulled)

        throttled.progressSaved(local("m", position: 10, at: 1000), force: false)
        XCTAssertEqual(throttled.remoteItems["m"]?.state.timeOffset, 10_000)

        clock = date(1010)
        throttled.progressSaved(local("m", position: 20, at: 1010), force: false)
        XCTAssertEqual(throttled.remoteItems["m"]?.state.timeOffset, 10_000, "Within 30 s")

        throttled.progressSaved(local("m", position: 25, at: 1012), force: true)
        XCTAssertEqual(throttled.remoteItems["m"]?.state.timeOffset, 25_000, "Stop always pushes")

        clock = date(1050)
        throttled.progressSaved(local("m", position: 60, at: 1050), force: false)
        XCTAssertEqual(throttled.remoteItems["m"]?.state.timeOffset, 60_000)

        throttled.reset()
        XCTAssertTrue(throttled.remoteItems.isEmpty)
        XCTAssertFalse(throttled.hasPulled)
    }

    private var savedItemResponse: String {
        """
        {"result": [
          {"_id": "tt-queued-saved", "name": "Saved", "type": "movie", "removed": false, "temp": false,
           "_ctime": "2026-01-01T00:00:00.000Z", "_mtime": "2026-01-02T00:00:00.000Z",
           "state": {"lastWatched": "2026-01-02T00:00:00.000Z", "timeOffset": 1000, "duration": 1000000,
                     "watched": "bitfield", "timesWatched": 2},
           "behaviorHints": {"defaultVideoId": "tt-queued-saved"}},
          {"_id": "tt-queued-stale", "name": "Stale", "type": "movie", "removed": true, "temp": true,
           "_mtime": "2026-01-05T00:00:00.000Z",
           "state": {"lastWatched": "2026-01-05T00:00:00.000Z", "timeOffset": 500000, "duration": 1000000}}
        ]}
        """
    }

    private func putRequests(containing text: String) -> [StubURLProtocol.RecordedRequest] {
        StubURLProtocol.recordedRequests.filter { request in
            request.url == putURL && request.body.map { String(decoding: $0, as: UTF8.self).contains(text) } == true
        }
    }

    @MainActor
    func testProgressBeforeFirstPullIsQueuedAndDoesNotClobberSavedItem() async throws {
        let (syncer, continueWatching, _) = try makeSyncer(signedIn: true)
        // 2026-01-03: newer than the cloud's lastWatched for the saved title.
        syncer.progressSaved(local("tt-queued-saved", position: 600, at: 1_767_398_400), force: true)
        // 2026-01-01: older than the cloud entry, so the cloud must win.
        syncer.progressSaved(local("tt-queued-stale", position: 50, at: 1_767_225_600), force: true)
        syncer.progressSaved(local("tt-queued-saved", position: 300, at: 1_767_312_000), force: true)

        // Offline: no stub for datastoreGet, so the pull fails and nothing may be pushed.
        let pulled = await syncer.sync()
        XCTAssertFalse(pulled)
        XCTAssertFalse(syncer.hasPulled)
        XCTAssertTrue(syncer.remoteItems.isEmpty)
        XCTAssertEqual(Set(syncer.pendingProgress.keys), ["tt-queued-saved", "tt-queued-stale"])
        XCTAssertEqual(syncer.pendingProgress["tt-queued-saved"]?.positionSeconds, 600, "Keeps the latest progress per title")
        XCTAssertTrue(putRequests(containing: "tt-queued").isEmpty, "Never push without a known cloud state")

        StubURLProtocol.stub(getURL, json: savedItemResponse)
        StubURLProtocol.stub(putURL, json: #"{"result": {"success": true}}"#)
        await syncer.sync()

        XCTAssertTrue(syncer.hasPulled)
        XCTAssertTrue(syncer.pendingProgress.isEmpty)
        XCTAssertEqual(continueWatching.progress(for: "tt-queued-saved")?.positionSeconds, 600)
        XCTAssertEqual(continueWatching.progress(for: "tt-queued-stale")?.positionSeconds, 500, "Newer cloud progress wins")

        let recorded = try await waitForRequest(putURL, containing: "tt-queued-saved")
        let put = try XCTUnwrap(recorded, "Queued progress is flushed after the pull")
        let changes = try XCTUnwrap(try jsonObject(put.body)["changes"] as? [[String: Any]])
        XCTAssertEqual(changes.compactMap { $0["_id"] as? String }, ["tt-queued-saved"], "Stale queued progress is not pushed")
        let sent = changes[0]
        XCTAssertEqual(sent["removed"] as? Bool, false, "Still saved in the library")
        XCTAssertEqual(sent["temp"] as? Bool, false)
        XCTAssertEqual(sent["_ctime"] as? String, "2026-01-01T00:00:00.000Z")
        XCTAssertEqual((sent["behaviorHints"] as? [String: Any])?["defaultVideoId"] as? String, "tt-queued-saved")
        let state = try XCTUnwrap(sent["state"] as? [String: Any])
        XCTAssertEqual(state["watched"] as? String, "bitfield")
        XCTAssertEqual(state["timesWatched"] as? Int, 2)
        XCTAssertEqual(state["timeOffset"] as? Int, 600_000)
    }

    @MainActor
    func testQueuedLibraryChangesApplyOnTopOfPulledItems() async throws {
        let (syncer, _, library) = try makeSyncer(signedIn: true)
        let saved = CatalogItem(id: "tt-lib-save", type: "movie", name: "Save")
        let unsaved = CatalogItem(id: "tt-lib-unsave", type: "movie", name: "Saved")
        // Local stores already reflect the toggles; the cloud still has the opposite state.
        library.add(saved)
        syncer.libraryChanged(saved, isSaved: true)
        syncer.libraryChanged(unsaved, isSaved: false)
        XCTAssertEqual(syncer.pendingLibrary.count, 2)
        XCTAssertTrue(putRequests(containing: "tt-lib-save").isEmpty)

        StubURLProtocol.stub(getURL, json: """
        {"result": [
          {"_id": "tt-lib-save", "name": "Save", "type": "movie", "removed": true, "temp": false,
           "_mtime": "2026-01-02T00:00:00.000Z", "state": {"watched": "keep"}},
          {"_id": "tt-lib-unsave", "name": "Saved", "type": "movie", "removed": false, "temp": false,
           "_mtime": "2026-01-02T00:00:00.000Z", "state": {"lastWatched": "2026-01-02T00:00:00.000Z", "timeOffset": 1000}}
        ]}
        """)
        StubURLProtocol.stub(putURL, json: #"{"result": {"success": true}}"#)
        await syncer.sync()

        XCTAssertTrue(syncer.pendingLibrary.isEmpty)
        XCTAssertEqual(library.all().map(\.id), ["tt-lib-save"], "Queued toggles win over the pulled state")

        let recorded = try await waitForRequest(putURL, containing: "tt-lib-save\"")
        let put = try XCTUnwrap(recorded)
        let changes = try XCTUnwrap(try jsonObject(put.body)["changes"] as? [[String: Any]])
        let byID = Dictionary(uniqueKeysWithValues: changes.compactMap { change in
            (change["_id"] as? String).map { ($0, change) }
        })
        XCTAssertEqual(byID["tt-lib-save"]?["removed"] as? Bool, false)
        XCTAssertEqual(byID["tt-lib-save"]?["temp"] as? Bool, false)
        XCTAssertEqual((byID["tt-lib-save"]?["state"] as? [String: Any])?["watched"] as? String, "keep")
        XCTAssertEqual(byID["tt-lib-unsave"]?["removed"] as? Bool, true)
        XCTAssertEqual(byID["tt-lib-unsave"]?["temp"] as? Bool, true, "Watched titles stay in Continue Watching")
    }

    @MainActor
    func testResetDropsQueuedPushesAndStaleSyncResults() async throws {
        let (syncer, _, library) = try makeSyncer(signedIn: true)
        StubURLProtocol.stub(getURL, json: #"{"result": []}"#)
        StubURLProtocol.stub(putURL, json: #"{"result": {"success": true}}"#)
        await syncer.sync()

        // Queued behind the push task; reset before it runs, as on sign-out / account switch.
        syncer.progressSaved(local("tt-reset-dropped", at: 1_767_225_600), force: true)
        syncer.reset()
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertTrue(putRequests(containing: "tt-reset-dropped").isEmpty)

        StubURLProtocol.stub(getURL, json: """
        {"result": [{"_id": "tt-reset-stale", "name": "Stale", "type": "movie", "removed": false, "temp": false}]}
        """)
        let inFlight = Task { await syncer.sync() }
        var attempts = 0
        while !syncer.isSyncing, attempts < 1000 {
            attempts += 1
            await Task.yield()
        }
        XCTAssertTrue(syncer.isSyncing)
        syncer.reset()
        XCTAssertFalse(syncer.isSyncing)
        let changed = await inFlight.value
        XCTAssertFalse(changed)
        XCTAssertFalse(syncer.hasPulled)
        XCTAssertTrue(syncer.remoteItems.isEmpty)
        XCTAssertTrue(library.all().isEmpty, "Results of a sync started before the reset are discarded")
    }
}
