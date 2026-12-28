import AVFoundation
import XCTest
@testable import StremioIOS

final class PlayerLogicTests: XCTestCase {
    private func request(videoId: String? = "tt11280740:2:4", stream: StreamSource = StreamSource(url: "https://cdn.example.com/a.mp4")) -> PlayerRequest {
        PlayerRequest(
            metaId: "tt11280740",
            type: "series",
            name: "Severance",
            poster: "https://img.example.com/p.jpg",
            background: "https://img.example.com/b.jpg",
            videoId: videoId,
            season: 2,
            episode: 4,
            stream: stream
        )
    }

    private func progress(position: Double, duration: Double = 3_000, videoId: String? = "tt11280740:2:4") -> WatchProgress {
        WatchProgress(id: "tt11280740", type: "series", name: "Severance", videoId: videoId, positionSeconds: position, durationSeconds: duration)
    }

    func testResumeSkipsMissingShortAndFinishedProgress() {
        XCTAssertNil(ResumePolicy.resumePosition(for: nil, videoId: "x"))
        XCTAssertNil(ResumePolicy.resumePosition(for: progress(position: 8), videoId: "tt11280740:2:4"))
        XCTAssertNil(ResumePolicy.resumePosition(for: progress(position: 10), videoId: "tt11280740:2:4"))
        XCTAssertNil(ResumePolicy.resumePosition(for: progress(position: 2_900), videoId: "tt11280740:2:4"))
        XCTAssertNil(ResumePolicy.resumePosition(for: progress(position: .nan), videoId: "tt11280740:2:4"))
    }

    func testResumeReturnsSavedPositionForSameVideo() {
        XCTAssertEqual(ResumePolicy.resumePosition(for: progress(position: 1_260), videoId: "tt11280740:2:4"), 1_260)
        XCTAssertEqual(ResumePolicy.resumePosition(for: progress(position: 1_260, videoId: nil), videoId: "tt11280740:2:4"), 1_260)
    }

    func testResumeIgnoresProgressFromAnotherEpisode() {
        XCTAssertNil(ResumePolicy.resumePosition(for: progress(position: 1_260), videoId: "tt11280740:2:5"))
    }

    func testWatchProgressMappingCopiesRequestFields() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let mapped = try XCTUnwrap(request().watchProgress(positionSeconds: 600, durationSeconds: 3_000, now: now))
        XCTAssertEqual(mapped.id, "tt11280740")
        XCTAssertEqual(mapped.type, "series")
        XCTAssertEqual(mapped.name, "Severance")
        XCTAssertEqual(mapped.poster, "https://img.example.com/p.jpg")
        XCTAssertEqual(mapped.background, "https://img.example.com/b.jpg")
        XCTAssertEqual(mapped.videoId, "tt11280740:2:4")
        XCTAssertEqual(mapped.season, 2)
        XCTAssertEqual(mapped.episode, 4)
        XCTAssertEqual(mapped.positionSeconds, 600)
        XCTAssertEqual(mapped.durationSeconds, 3_000)
        XCTAssertEqual(mapped.updatedAt, now)
    }

    func testWatchProgressMappingRejectsInvalidTimes() {
        XCTAssertNil(request().watchProgress(positionSeconds: 10, durationSeconds: .nan))
        XCTAssertNil(request().watchProgress(positionSeconds: 10, durationSeconds: .infinity))
        XCTAssertNil(request().watchProgress(positionSeconds: 10, durationSeconds: 0))
        XCTAssertNil(request().watchProgress(positionSeconds: 0, durationSeconds: 100))
        XCTAssertNil(request().watchProgress(positionSeconds: .nan, durationSeconds: 100))
    }

    func testWatchProgressMappingClampsToDuration() throws {
        let mapped = try XCTUnwrap(request().watchProgress(positionSeconds: 120, durationSeconds: 100))
        XCTAssertEqual(mapped.positionSeconds, 100)
        XCTAssertTrue(mapped.isFinished)
    }

    func testSavedProgressRoundTripsThroughStore() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ContinueWatchingStore(directory: directory)
        let mapped = try XCTUnwrap(request().watchProgress(positionSeconds: 900, durationSeconds: 3_000))
        store.upsert(mapped)
        let reloaded = ContinueWatchingStore(directory: directory)
        XCTAssertEqual(ResumePolicy.resumePosition(for: reloaded.progress(for: "tt11280740"), videoId: "tt11280740:2:4"), 900)
    }

    func testLaterProgressReplacesEarlierForSameTitle() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ContinueWatchingStore(directory: directory)
        store.upsert(try XCTUnwrap(request().watchProgress(positionSeconds: 300, durationSeconds: 3_000)))
        store.upsert(try XCTUnwrap(request().watchProgress(positionSeconds: 1_200, durationSeconds: 3_000)))
        let reloaded = ContinueWatchingStore(directory: directory)
        XCTAssertEqual(reloaded.progress(for: "tt11280740")?.positionSeconds, 1_200)
    }

    @MainActor
    func testStopWithoutPreparedItemDoesNotOverwriteSavedProgress() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ContinueWatchingStore(directory: directory)
        let saved = try XCTUnwrap(request().watchProgress(positionSeconds: 900, durationSeconds: 3_000))
        store.upsert(saved)

        let controller = PlaybackController(request: request(), store: store, rules: SmartPlayRules(), privacy: .default)
        controller.saveProgress()
        controller.stop()
        controller.stop()
        XCTAssertEqual(store.progress(for: "tt11280740"), saved)
    }

    @MainActor
    func testRejectedStreamFailsWithoutSavingProgress() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ContinueWatchingStore(directory: directory)
        let controller = PlaybackController(
            request: request(stream: StreamSource(url: "http://cdn.example.com/a.mp4")),
            store: store,
            rules: SmartPlayRules(),
            privacy: .default
        )
        controller.start()
        guard case .failed(let message, _) = controller.state else {
            return XCTFail("Expected failed state, got \(controller.state)")
        }
        XCTAssertEqual(message, PrivacyError.insecureScheme.errorDescription)
        controller.stop()
        XCTAssertNil(store.progress(for: "tt11280740"))
    }

    func testLanguageMatchingByPrefix() {
        XCTAssertTrue(MediaTrackSelector.matches("pt", preferred: "pt-BR"))
        XCTAssertTrue(MediaTrackSelector.matches("pt_BR", preferred: "pt-BR"))
        XCTAssertTrue(MediaTrackSelector.matches("en-US", preferred: "en"))
        XCTAssertFalse(MediaTrackSelector.matches("es", preferred: "pt-BR"))
        XCTAssertFalse(MediaTrackSelector.matches(nil, preferred: "en"))
        XCTAssertFalse(MediaTrackSelector.matches("und", preferred: "en"))
    }

    func testPreferredIndexFollowsPreferenceOrderAndExactness() {
        let languages: [String?] = ["en", "pt-PT", "pt-BR", nil]
        XCTAssertEqual(MediaTrackSelector.preferredIndex(languages: languages, preferred: ["pt-BR", "en"]), 2)
        XCTAssertEqual(MediaTrackSelector.preferredIndex(languages: ["en", "pt"], preferred: ["pt-BR", "en"]), 1)
        XCTAssertEqual(MediaTrackSelector.preferredIndex(languages: ["ja", "en"], preferred: ["pt-BR", "en"]), 1)
        XCTAssertNil(MediaTrackSelector.preferredIndex(languages: ["ja", "ko"], preferred: ["pt-BR", "en"]))
        XCTAssertNil(MediaTrackSelector.preferredIndex(languages: [], preferred: ["pt-BR"]))
    }

    func testSubtitlesOnlyWhenAudioIsNotFirstPreferredLanguage() {
        XCTAssertNil(MediaTrackSelector.subtitleLanguage(audioLanguage: "pt", preferred: ["pt-BR", "en"]))
        XCTAssertEqual(MediaTrackSelector.subtitleLanguage(audioLanguage: "en", preferred: ["pt-BR", "en"]), "pt-BR")
        XCTAssertEqual(MediaTrackSelector.subtitleLanguage(audioLanguage: nil, preferred: ["pt-BR", "en"]), "pt-BR")
        XCTAssertNil(MediaTrackSelector.subtitleLanguage(audioLanguage: "en", preferred: []))
    }

    func testPreflightRefusesP2PAndInsecureWhenEnforced() {
        let p2p = StreamSource(infoHash: "0123456789abcdef0123456789abcdef01234567", fileIdx: 0)
        XCTAssertThrowsError(try PlaybackPreflight.source(for: p2p, privacy: .default)) { error in
            XCTAssertEqual(error as? PrivacyError, .p2pNotAllowed)
        }
        XCTAssertThrowsError(try PlaybackPreflight.source(for: p2p, privacy: PrivacySettings(blockP2P: false))) { error in
            XCTAssertEqual(error as? PrivacyError, .p2pNotAllowed)
        }
        let http = StreamSource(url: "http://cdn.example.com/a.mp4")
        XCTAssertThrowsError(try PlaybackPreflight.source(for: http, privacy: .default)) { error in
            XCTAssertEqual(error as? PrivacyError, .insecureScheme)
        }
        XCTAssertNoThrow(try PlaybackPreflight.source(for: http, privacy: PrivacySettings(enforceHTTPS: false)))
        XCTAssertThrowsError(try PlaybackPreflight.source(for: StreamSource(name: "empty"), privacy: .default))
    }

    func testPreflightPassesProxyRequestHeaders() throws {
        let stream = StreamSource(
            url: "https://cdn.example.com/a.mp4",
            behaviorHints: StreamBehaviorHints(proxyHeaders: StreamProxyHeaders(request: ["User-Agent": "Stremio", " ": "x"]))
        )
        let source = try PlaybackPreflight.source(for: stream, privacy: .default)
        XCTAssertEqual(source.url.absoluteString, "https://cdn.example.com/a.mp4")
        XCTAssertEqual(source.headers, ["User-Agent": "Stremio"])
        XCTAssertEqual(source.assetOptions[PlaybackSource.httpHeadersOptionKey] as? [String: String], ["User-Agent": "Stremio"])

        let plain = try PlaybackPreflight.source(for: StreamSource(url: "https://cdn.example.com/b.mp4"), privacy: .default)
        XCTAssertTrue(plain.assetOptions.isEmpty)
    }

    func testErrorMessagesAreReadable() {
        XCTAssertEqual(PlaybackErrorMessage.message(for: nil), PlaybackErrorMessage.generic)
        XCTAssertEqual(PlaybackErrorMessage.message(for: PrivacyError.p2pNotAllowed), PrivacyError.p2pNotAllowed.errorDescription)
        let offline = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        XCTAssertEqual(PlaybackErrorMessage.message(for: offline), PlaybackErrorMessage.network)
        let ats = NSError(domain: NSURLErrorDomain, code: NSURLErrorAppTransportSecurityRequiresSecureConnection)
        XCTAssertEqual(PlaybackErrorMessage.message(for: ats), PlaybackErrorMessage.insecure)
        let format = NSError(domain: AVFoundationErrorDomain, code: AVError.Code.fileFormatNotRecognized.rawValue)
        XCTAssertEqual(PlaybackErrorMessage.message(for: format), PlaybackErrorMessage.unsupportedFormat)
        XCTAssertTrue(PlaybackErrorMessage.isFormatProblem(format))
        let wrapped = NSError(domain: AVFoundationErrorDomain, code: AVError.Code.unknown.rawValue, userInfo: [NSUnderlyingErrorKey: offline])
        XCTAssertEqual(PlaybackErrorMessage.message(for: wrapped), PlaybackErrorMessage.network)
        XCTAssertEqual(PlaybackErrorMessage.message(for: NSError(domain: "other", code: 1)), PlaybackErrorMessage.generic)
    }

    func testExternalPlayerLinks() throws {
        let url = try XCTUnwrap(URL(string: "https://cdn.example.com/movie.mkv?token=a&b=c"))
        let vlc = try XCTUnwrap(ExternalPlayer.vlc.link(for: url))
        XCTAssertEqual(vlc.scheme, "vlc-x-callback")
        let components = try XCTUnwrap(URLComponents(url: vlc, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.queryItems?.first { $0.name == "url" }?.value, url.absoluteString)
        let outplayer = try XCTUnwrap(ExternalPlayer.outplayer.link(for: url))
        XCTAssertEqual(outplayer.scheme, "outplayer")
        XCTAssertTrue(outplayer.absoluteString.contains("cdn.example.com/movie.mkv"))
        XCTAssertNil(ExternalPlayer.vlc.link(for: try XCTUnwrap(URL(string: "magnet:?xt=urn:btih:abc"))))
    }

    func testDetectsFormatsAVPlayerCannotPlay() {
        XCTAssertTrue(ExternalPlayer.isLikelyUnsupportedByAVPlayer(StreamSource(url: "https://cdn.example.com/a.MKV")))
        XCTAssertTrue(ExternalPlayer.isLikelyUnsupportedByAVPlayer(StreamSource(url: "https://cdn.example.com/play?id=1", behaviorHints: StreamBehaviorHints(filename: "Movie.2024.mkv"))))
        XCTAssertFalse(ExternalPlayer.isLikelyUnsupportedByAVPlayer(StreamSource(url: "https://cdn.example.com/a.mp4")))
        XCTAssertFalse(ExternalPlayer.isLikelyUnsupportedByAVPlayer(StreamSource(url: "https://cdn.example.com/master.m3u8")))
    }
}
