import XCTest
@testable import StremioIOS

final class MockTorrentStreamService: TorrentStreamServicing, @unchecked Sendable {
    enum Behavior {
        case succeed(URL)
        case fail(Error)
        case suspend
    }

    let started = XCTestExpectation(description: "torrent start called")

    private let lock = NSLock()
    private let behavior: Behavior
    private var recordedRequests: [TorrentStreamRequest] = []
    private var stops = 0
    private var continuation: CheckedContinuation<URL, Error>?

    init(behavior: Behavior) {
        self.behavior = behavior
    }

    var requests: [TorrentStreamRequest] {
        lock.withLock { recordedRequests }
    }

    var stopCount: Int {
        lock.withLock { stops }
    }

    func start(_ request: TorrentStreamRequest) async throws -> URL {
        lock.withLock { recordedRequests.append(request) }
        switch behavior {
        case .succeed(let url):
            started.fulfill()
            return url
        case .fail(let error):
            started.fulfill()
            throw error
        case .suspend:
            return try await withCheckedThrowingContinuation { continuation in
                lock.withLock { self.continuation = continuation }
                started.fulfill()
            }
        }
    }

    func resume(with result: Result<URL, Error>) {
        let pending: CheckedContinuation<URL, Error>? = lock.withLock {
            let value = continuation
            continuation = nil
            return value
        }
        pending?.resume(with: result)
    }

    func stop() {
        lock.withLock { stops += 1 }
    }
}

final class PlayerEngineSelectorTests: XCTestCase {
    private func url(_ string: String) -> URL {
        URL(string: string)!
    }

    func testNativeContainersUseAVPlayer() {
        for path in ["master.m3u8", "a.mp4", "a.M4V", "clip.mov", "A.MP4"] {
            let resolved = url("https://cdn.example.com/\(path)")
            XCTAssertEqual(PlayerEngineSelector.engine(for: resolved, filename: nil, isTorrent: false), .avPlayer, path)
            XCTAssertEqual(PlayerEngineSelector.engine(for: resolved, filename: nil, isTorrent: true), .avPlayer, path)
        }
    }

    func testNonNativeContainersUseVLC() {
        for path in ["a.mkv", "a.MKV", "a.avi", "a.webm", "a.wmv", "a.flv", "a.ts"] {
            let resolved = url("https://cdn.example.com/\(path)")
            XCTAssertEqual(PlayerEngineSelector.engine(for: resolved, filename: nil, isTorrent: false), .vlcKit, path)
            XCTAssertEqual(PlayerEngineSelector.engine(for: resolved, filename: nil, isTorrent: true), .vlcKit, path)
        }
    }

    func testUnknownExtensionDependsOnStreamKind() {
        let extensionless = url("https://cdn.example.com/play?id=1")
        XCTAssertEqual(PlayerEngineSelector.engine(for: extensionless, filename: nil, isTorrent: false), .avPlayer)
        XCTAssertEqual(PlayerEngineSelector.engine(for: extensionless, filename: nil, isTorrent: true), .vlcKit)

        let unknown = url("https://cdn.example.com/stream.php")
        XCTAssertEqual(PlayerEngineSelector.engine(for: unknown, filename: nil, isTorrent: false), .avPlayer)
        XCTAssertEqual(PlayerEngineSelector.engine(for: unknown, filename: nil, isTorrent: true), .vlcKit)

        XCTAssertEqual(PlayerEngineSelector.engine(for: nil, filename: nil, isTorrent: false), .avPlayer)
        XCTAssertEqual(PlayerEngineSelector.engine(for: nil, filename: nil, isTorrent: true), .vlcKit)
    }

    func testFallsBackToBehaviorHintsFilename() {
        XCTAssertEqual(
            PlayerEngineSelector.engine(for: url("https://cdn.example.com/play?id=1"), filename: "Movie.2024.1080p.mkv", isTorrent: false),
            .vlcKit
        )
        XCTAssertEqual(
            PlayerEngineSelector.engine(for: url("https://cdn.example.com/stream.php"), filename: "Movie.mkv", isTorrent: false),
            .vlcKit
        )
        XCTAssertEqual(PlayerEngineSelector.engine(for: nil, filename: "Movie.mp4", isTorrent: true), .avPlayer)
        // A recognized URL extension wins over the filename hint.
        XCTAssertEqual(
            PlayerEngineSelector.engine(for: url("https://cdn.example.com/a.mp4"), filename: "Movie.mkv", isTorrent: false),
            .avPlayer
        )
    }

    func testTorrentLoopbackURLUsesItsFilenameExtension() {
        let mkv = url("http://127.0.0.1:52100/s/0123456789abcdef0123456789abcdef/Movie%20Name%202024.MKV")
        XCTAssertEqual(PlayerEngineSelector.engine(for: mkv, filename: nil, isTorrent: true), .vlcKit)
        let mp4 = url("http://127.0.0.1:52100/s/0123456789abcdef0123456789abcdef/Movie.mp4")
        XCTAssertEqual(PlayerEngineSelector.engine(for: mp4, filename: nil, isTorrent: true), .avPlayer)
    }

    func testStreamOverloadReadsFilenameHint() {
        let stream = StreamSource(url: "https://cdn.example.com/play?id=9", behaviorHints: StreamBehaviorHints(filename: "Show.S01E01.webm"))
        XCTAssertEqual(PlayerEngineSelector.engine(for: stream, resolvedURL: stream.playbackURL, isTorrent: false), .vlcKit)
        let plain = StreamSource(url: "https://cdn.example.com/play?id=9")
        XCTAssertEqual(PlayerEngineSelector.engine(for: plain, resolvedURL: plain.playbackURL, isTorrent: false), .avPlayer)
    }

    func testContainerExtension() {
        XCTAssertEqual(PlayerEngineSelector.containerExtension(url: url("https://x.example.com/a.MKV"), filename: nil), "mkv")
        XCTAssertEqual(PlayerEngineSelector.containerExtension(url: url("https://x.example.com/a.php"), filename: "b.avi"), "avi")
        XCTAssertEqual(PlayerEngineSelector.containerExtension(url: url("https://x.example.com/a.php"), filename: "b.xyz"), "php")
        XCTAssertEqual(PlayerEngineSelector.containerExtension(url: url("https://x.example.com/a"), filename: "b.xyz"), "xyz")
        XCTAssertNil(PlayerEngineSelector.containerExtension(url: url("https://x.example.com/a"), filename: nil))
        XCTAssertNil(PlayerEngineSelector.containerExtension(url: nil, filename: ""))
    }

    func testTimeFormatting() {
        XCTAssertEqual(PlaybackTimeFormatter.string(from: 0), "0:00")
        XCTAssertEqual(PlaybackTimeFormatter.string(from: .nan), "0:00")
        XCTAssertEqual(PlaybackTimeFormatter.string(from: 65.9), "1:05")
        XCTAssertEqual(PlaybackTimeFormatter.string(from: 3_723), "1:02:03")
        XCTAssertEqual(PlaybackTimeFormatter.remainingString(position: 60, duration: 3_600), "-59:00")
        XCTAssertEqual(PlaybackTimeFormatter.remainingString(position: 4_000, duration: 3_600), "-0:00")
        XCTAssertEqual(PlaybackTimeFormatter.remainingString(position: 10, duration: 0), "--:--")
    }

    func testVLCMediaOptions() {
        XCTAssertEqual(VLCPlaybackSupport.mediaOptions(headers: [:], startAt: nil), [":network-caching=1500"])
        XCTAssertEqual(VLCPlaybackSupport.mediaOptions(headers: [:], startAt: 0), [":network-caching=1500"])
        XCTAssertEqual(
            VLCPlaybackSupport.mediaOptions(
                headers: ["User-Agent": "Stremio", "Referer": "https://web.example.com/", "X-Other": "1", "user-agent ": "bad\nvalue"],
                startAt: 754.5
            ),
            [
                ":network-caching=1500",
                ":start-time=754.500",
                ":http-referrer=https://web.example.com/",
                ":http-user-agent=Stremio",
            ]
        )
    }

    func testVLCTrackMapping() {
        let tracks = VLCPlaybackSupport.tracks(
            names: ["Disable", "English - [English]", "", 42],
            indexes: [NSNumber(value: -1), NSNumber(value: 2), NSNumber(value: 3), "nope"]
        )
        XCTAssertEqual(tracks, [
            VLCTrack(id: -1, name: "Disable"),
            VLCTrack(id: 2, name: "English - [English]"),
            VLCTrack(id: 3, name: "Track 3"),
        ])
        XCTAssertTrue(VLCPlaybackSupport.tracks(names: ["a"], indexes: []).isEmpty)
    }

    func testTorrentSourceValidatesLoopbackURL() throws {
        let loopback = url("http://127.0.0.1:52100/s/0123456789abcdef0123456789abcdef/Movie.mkv")
        let source = try PlaybackPreflight.torrentSource(for: loopback, privacy: .default)
        XCTAssertEqual(source.url, loopback)
        XCTAssertTrue(source.headers.isEmpty)
        XCTAssertThrowsError(try PlaybackPreflight.torrentSource(for: url("http://cdn.example.com/a.mkv"), privacy: .default)) { error in
            XCTAssertEqual(error as? PrivacyError, .insecureScheme)
        }
    }
}

@MainActor
final class TorrentPlaybackLifecycleTests: XCTestCase {
    private let infoHash = "0123456789abcdef0123456789abcdef01234567"
    private let loopbackMKV = URL(string: "http://127.0.0.1:52100/s/0123456789abcdef0123456789abcdef/Movie.mkv")!
    private let loopbackMP4 = URL(string: "http://127.0.0.1:52100/s/0123456789abcdef0123456789abcdef/Movie.mp4")!
    private var directories: [URL] = []

    override func tearDown() {
        for directory in directories {
            try? FileManager.default.removeItem(at: directory)
        }
        directories.removeAll()
        super.tearDown()
    }

    private var p2pAllowed: PrivacySettings {
        PrivacySettings(blockP2P: false)
    }

    private func torrentStream() -> StreamSource {
        StreamSource(infoHash: infoHash, fileIdx: 1, name: "Torrent", sources: ["tracker:udp://tracker.example.com:1337/announce"])
    }

    private func makeController(
        stream: StreamSource? = nil,
        privacy: PrivacySettings,
        credentials: ProxyCredentials? = nil,
        service: MockTorrentStreamService
    ) -> PlaybackController {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        directories.append(directory)
        let request = PlayerRequest(
            metaId: "tt0111161",
            type: "movie",
            name: "The Movie",
            poster: nil,
            background: nil,
            videoId: nil,
            season: nil,
            episode: nil,
            stream: stream ?? torrentStream()
        )
        return PlaybackController(
            request: request,
            store: ContinueWatchingStore(directory: directory),
            rules: SmartPlayRules(),
            privacy: privacy,
            credentials: credentials,
            torrentService: service
        )
    }

    func testBlockedP2PFailsWithoutStartingEngine() {
        let service = MockTorrentStreamService(behavior: .succeed(loopbackMKV))
        let controller = makeController(privacy: .default, service: service)
        XCTAssertTrue(controller.isTorrent)
        XCTAssertNil(controller.engine)
        controller.start()
        XCTAssertEqual(controller.state, .failed(message: PrivacyError.p2pNotAllowed.errorDescription ?? "", externalURL: nil))
        XCTAssertNil(controller.startTask)
        controller.stop()
        XCTAssertTrue(service.requests.isEmpty)
        XCTAssertEqual(service.stopCount, 0)
    }

    func testConnectsThenPlaysMKVWithVLCAndStopsEngineOnClose() async throws {
        let service = MockTorrentStreamService(behavior: .succeed(loopbackMKV))
        let controller = makeController(privacy: p2pAllowed, service: service)
        controller.start()
        XCTAssertEqual(controller.state, .connecting)
        XCTAssertNil(controller.engine)

        let task = try XCTUnwrap(controller.startTask)
        await task.value

        XCTAssertEqual(service.requests.count, 1)
        XCTAssertEqual(service.requests.first?.infoHash, infoHash)
        XCTAssertEqual(service.requests.first?.fileIdx, 1)
        XCTAssertEqual(controller.engine, .vlcKit)
        XCTAssertEqual(controller.state, .loading)
        let session = try XCTUnwrap(controller.vlcSession)
        XCTAssertFalse(session.isClosed)
        XCTAssertEqual(service.stopCount, 0)

        controller.stop()
        XCTAssertTrue(session.isClosed)
        XCTAssertEqual(service.stopCount, 1)
        controller.stop()
        XCTAssertEqual(service.stopCount, 1)
    }

    func testNativeTorrentFileUsesAVPlayer() async throws {
        let service = MockTorrentStreamService(behavior: .succeed(loopbackMP4))
        let controller = makeController(privacy: p2pAllowed, service: service)
        controller.start()
        let task = try XCTUnwrap(controller.startTask)
        await task.value
        XCTAssertEqual(controller.engine, .avPlayer)
        XCTAssertNil(controller.vlcSession)
        controller.stop()
        XCTAssertEqual(service.stopCount, 1)
    }

    func testPassesProxyAndCredentialsToEngine() async throws {
        let service = MockTorrentStreamService(behavior: .succeed(loopbackMKV))
        let privacy = PrivacySettings(blockP2P: false, proxyEnabled: true, proxyHost: "10.0.0.2", proxyPort: 1080)
        let controller = makeController(
            privacy: privacy,
            credentials: ProxyCredentials(username: "user", password: "secret"),
            service: service
        )
        controller.start()
        let task = try XCTUnwrap(controller.startTask)
        await task.value
        let request = try XCTUnwrap(service.requests.first)
        XCTAssertEqual(request.proxyHost, "10.0.0.2")
        XCTAssertEqual(request.proxyPort, 1080)
        XCTAssertEqual(request.proxyUser, "user")
        XCTAssertEqual(request.proxyPass, "secret")
        controller.stop()
    }

    func testEngineErrorFailsAndStopsEngine() async throws {
        let offline = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)
        let service = MockTorrentStreamService(behavior: .fail(offline))
        let controller = makeController(privacy: p2pAllowed, service: service)
        controller.start()
        let task = try XCTUnwrap(controller.startTask)
        await task.value
        XCTAssertEqual(controller.state, .failed(message: PlaybackErrorMessage.network, externalURL: nil))
        XCTAssertNil(controller.engine)
        XCTAssertEqual(service.stopCount, 1)
        controller.stop()
        XCTAssertEqual(service.stopCount, 1)
    }

    func testRejectedEngineURLFailsAndStopsEngine() async throws {
        let service = MockTorrentStreamService(behavior: .succeed(URL(string: "http://cdn.example.com/Movie.mkv")!))
        let controller = makeController(privacy: p2pAllowed, service: service)
        controller.start()
        let task = try XCTUnwrap(controller.startTask)
        await task.value
        XCTAssertEqual(controller.state, .failed(message: PrivacyError.insecureScheme.errorDescription ?? "", externalURL: nil))
        XCTAssertNil(controller.engine)
        XCTAssertNil(controller.vlcSession)
        XCTAssertEqual(service.stopCount, 1)
    }

    func testClosingWhileConnectingCancelsAndIgnoresLateStream() async throws {
        let service = MockTorrentStreamService(behavior: .suspend)
        let controller = makeController(privacy: p2pAllowed, service: service)
        controller.start()
        XCTAssertEqual(controller.state, .connecting)
        await fulfillment(of: [service.started], timeout: 5)

        let task = try XCTUnwrap(controller.startTask)
        controller.stop()
        XCTAssertTrue(task.isCancelled)
        XCTAssertNil(controller.startTask)
        XCTAssertEqual(service.stopCount, 1)

        service.resume(with: .success(loopbackMKV))
        await task.value

        XCTAssertEqual(controller.state, .connecting)
        XCTAssertNil(controller.engine)
        XCTAssertNil(controller.vlcSession)
        // The late stream is torn down again so the engine never keeps serving it.
        XCTAssertEqual(service.stopCount, 2)
    }

    func testClosingWhileConnectingIgnoresCancellationError() async throws {
        let service = MockTorrentStreamService(behavior: .suspend)
        let controller = makeController(privacy: p2pAllowed, service: service)
        controller.start()
        await fulfillment(of: [service.started], timeout: 5)
        let task = try XCTUnwrap(controller.startTask)
        controller.stop()

        service.resume(with: .failure(CancellationError()))
        await task.value

        XCTAssertEqual(controller.state, .connecting)
        XCTAssertEqual(service.stopCount, 1)
    }

    func testDirectStreamsNeverTouchTorrentEngine() {
        let service = MockTorrentStreamService(behavior: .succeed(loopbackMKV))
        let mkv = makeController(stream: StreamSource(url: "https://cdn.example.com/a.mkv"), privacy: .default, service: service)
        XCTAssertFalse(mkv.isTorrent)
        XCTAssertEqual(mkv.engine, .vlcKit)
        let mp4 = makeController(stream: StreamSource(url: "https://cdn.example.com/a.mp4"), privacy: .default, service: service)
        XCTAssertEqual(mp4.engine, .avPlayer)
        mkv.stop()
        mp4.stop()
        XCTAssertTrue(service.requests.isEmpty)
        XCTAssertEqual(service.stopCount, 0)
    }
}
