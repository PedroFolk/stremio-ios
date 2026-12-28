import XCTest
@testable import StremioIOS

final class TorrentBridgeTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    private let sampleHash = "0123456789abcdef0123456789abcdef01234567"

    override func setUpWithError() throws {
        suiteName = "torrent-bridge-tests-\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func url(_ string: String) -> URL {
        URL(string: string)!
    }

    // MARK: - Credentials

    func testCredentialsSaveLoadAndDelete() throws {
        let secure = InMemorySecureStore()
        let store = SettingsStore(defaults: defaults, secureStore: secure)
        XCTAssertNil(store.proxyCredentials)

        let credentials = ProxyCredentials(username: "alice", password: "s3cret-pa55")
        try store.setProxyCredentials(credentials)
        XCTAssertEqual(store.proxyCredentials, credentials)
        XCTAssertEqual(secure.keys, [SettingsStore.proxyCredentialsAccount])
        XCTAssertEqual(try secure.codable(ProxyCredentials.self, for: SettingsStore.proxyCredentialsAccount), credentials)

        let reloaded = SettingsStore(defaults: defaults, secureStore: secure)
        XCTAssertEqual(reloaded.proxyCredentials, credentials)

        try reloaded.setProxyCredentials(nil)
        XCTAssertNil(reloaded.proxyCredentials)
        XCTAssertNil(try secure.data(for: SettingsStore.proxyCredentialsAccount))
        XCTAssertNil(SettingsStore(defaults: defaults, secureStore: secure).proxyCredentials)
    }

    func testEmptyCredentialsDeleteEntry() throws {
        let secure = InMemorySecureStore()
        let store = SettingsStore(defaults: defaults, secureStore: secure)
        try store.setProxyCredentials(ProxyCredentials(username: "bob", password: "pw"))
        XCTAssertNotNil(try secure.data(for: SettingsStore.proxyCredentialsAccount))

        try store.setProxyCredentials(ProxyCredentials(username: "", password: ""))
        XCTAssertNil(store.proxyCredentials)
        XCTAssertNil(try secure.data(for: SettingsStore.proxyCredentialsAccount))
    }

    func testCredentialsNeverWrittenToUserDefaults() throws {
        let secure = InMemorySecureStore()
        let store = SettingsStore(defaults: defaults, secureStore: secure)
        store.privacySettings.proxyEnabled = true
        store.privacySettings.proxyHost = "100.64.0.1"
        store.privacySettings.proxyPort = 1080
        try store.setProxyCredentials(ProxyCredentials(username: "user-7c1f", password: "pass-9d2e"))

        let persisted = try XCTUnwrap(defaults.persistentDomain(forName: suiteName))
        XCTAssertNil(persisted[SettingsStore.proxyCredentialsAccount])
        for (key, value) in persisted {
            let text: String
            if let data = value as? Data {
                text = String(decoding: data, as: UTF8.self)
            } else {
                text = "\(value)"
            }
            XCTAssertFalse(text.contains("user-7c1f"), key)
            XCTAssertFalse(text.contains("pass-9d2e"), key)
        }
    }

    func testCredentialsDescriptionsAreRedacted() {
        let credentials = ProxyCredentials(username: "user-7c1f", password: "pass-9d2e")
        for text in [credentials.description, credentials.debugDescription, "\(credentials)", String(reflecting: credentials)] {
            XCTAssertFalse(text.contains("user-7c1f"), text)
            XCTAssertFalse(text.contains("pass-9d2e"), text)
        }
    }

    // MARK: - SmartPlay

    func testSmartPlayAllowsInfoHashWhenP2PAllowed() {
        let torrent = StreamSource(infoHash: sampleHash, fileIdx: 1, name: "Torrentio\n1080p")
        for enforceHTTPS in [true, false] {
            let privacy = PrivacySettings(enforceHTTPS: enforceHTTPS, blockP2P: false)
            XCTAssertTrue(SmartPlayEngine.isAllowed(torrent, privacy: privacy))
            XCTAssertEqual(SmartPlayEngine.rank([torrent], rules: .default, privacy: privacy).best, torrent)
        }
    }

    func testSmartPlayBlocksInfoHashWhenZeroP2P() {
        let torrent = StreamSource(infoHash: sampleHash, name: "Torrentio\n1080p")
        let hybrid = StreamSource(url: "https://cdn.example/a.mkv", infoHash: sampleHash, name: "1080p")
        for enforceHTTPS in [true, false] {
            let privacy = PrivacySettings(enforceHTTPS: enforceHTTPS, blockP2P: true)
            XCTAssertFalse(SmartPlayEngine.isAllowed(torrent, privacy: privacy))
            XCTAssertFalse(SmartPlayEngine.isAllowed(hybrid, privacy: privacy))
            XCTAssertNil(SmartPlayEngine.rank([torrent, hybrid], rules: .default, privacy: privacy).best)
        }
    }

    func testBareMagnetWithoutInfoHashStaysRejected() {
        let magnet = StreamSource(url: "magnet:?xt=urn:btih:\(sampleHash)", name: "720p")
        XCTAssertFalse(magnet.needsTorrentEngine)
        XCTAssertFalse(SmartPlayEngine.isAllowed(magnet, privacy: PrivacySettings(enforceHTTPS: false, blockP2P: false)))
    }

    func testNeedsTorrentEngine() {
        XCTAssertTrue(StreamSource(infoHash: sampleHash).needsTorrentEngine)
        XCTAssertFalse(StreamSource(infoHash: "  ").needsTorrentEngine)
        XCTAssertFalse(StreamSource(url: "https://cdn.example/a.mkv", infoHash: sampleHash).needsTorrentEngine)
        XCTAssertFalse(StreamSource(url: "http://cdn.example/a.mkv", infoHash: sampleHash).needsTorrentEngine)
        XCTAssertFalse(StreamSource(url: "https://cdn.example/a.mkv").needsTorrentEngine)
    }

    // MARK: - Empty-state reasons

    func testNoSourceReasons() {
        let strict = PrivacySettings(enforceHTTPS: true, blockP2P: true)
        let torrent = StreamSource(infoHash: sampleHash, name: "4k")
        let http = StreamSource(url: "http://cdn.example/a.mkv", name: "1080p")
        let external = StreamSource(externalUrl: "https://example.com/watch", name: "Open in app")
        let youtube = StreamSource(ytId: "abc", name: "Trailer")
        let ftp = StreamSource(url: "ftp://example.com/a.mkv", name: "1080p")

        XCTAssertEqual(NoSourceReason.evaluate(streams: [], privacy: strict), .noStreams)
        XCTAssertEqual(NoSourceReason.evaluate(streams: [torrent, external], privacy: strict), .p2pBlocked)
        XCTAssertEqual(NoSourceReason.evaluate(streams: [torrent, http], privacy: strict), .p2pBlocked)
        XCTAssertEqual(NoSourceReason.evaluate(streams: [http, external], privacy: strict), .httpBlocked)
        XCTAssertEqual(NoSourceReason.evaluate(streams: [http], privacy: PrivacySettings(enforceHTTPS: true, blockP2P: false)), .httpBlocked)
        XCTAssertEqual(NoSourceReason.evaluate(streams: [external, youtube], privacy: strict), .externalOnly)
        XCTAssertEqual(NoSourceReason.evaluate(streams: [ftp], privacy: strict), .noPlayable)
        XCTAssertEqual(NoSourceReason.evaluate(streams: [ftp, external], privacy: strict), .noPlayable)
        XCTAssertEqual(NoSourceReason.evaluate(streams: [http], privacy: PrivacySettings(enforceHTTPS: false, blockP2P: true)), .noPlayable)
    }

    func testNoSourceReasonMessages() {
        XCTAssertTrue(NoSourceReason.p2pBlocked.message.contains("Turn off Zero-P2P in Rules to stream torrent sources"))
        XCTAssertTrue(NoSourceReason.httpBlocked.message.contains("HTTPS-Only"))
        XCTAssertTrue(NoSourceReason.externalOnly.message.contains("external app"))
        XCTAssertEqual(NoSourceReason.p2pBlocked.title, "No safe source found")
        XCTAssertEqual(NoSourceReason.noPlayable.title, "No playable source found")
    }

    // MARK: - Loopback URL validation

    func testLoopbackStreamURLAllowed() {
        let loopback = url("http://127.0.0.1:49152/s/0123456789abcdef0123456789abcdef/Dune%20Part%20Two.mkv")
        XCTAssertTrue(PrivacyURLValidator.isLoopbackStreamURL(loopback))
        for enforce in [true, false] {
            let validator = PrivacyURLValidator(settings: PrivacySettings(enforceHTTPS: enforce, blockP2P: true))
            XCTAssertNoThrow(try validator.validate(loopback))
        }
    }

    func testNonLoopbackURLsRejected() {
        let rejected = [
            "http://cdn.example:8080/s/token/file.mkv",
            "http://localhost:49152/s/token/file.mkv",
            "http://127.0.0.1:49152/file.mkv",
            "http://127.0.0.1:49152/x/token/file.mkv",
            "http://127.0.0.1:49152/s/token",
            "http://127.0.0.1:49152/s/token/",
            "http://127.0.0.1:49152/s/token/file.mkv/extra",
            "http://127.0.0.1/s/token/file.mkv",
            "http://user:pw@127.0.0.1:49152/s/token/file.mkv",
            "https://127.0.0.1:49152/s/token/file.mkv",
            "http://127.0.0.2:49152/s/token/file.mkv"
        ]
        let validator = PrivacyURLValidator(settings: PrivacySettings(enforceHTTPS: true))
        for string in rejected {
            let candidate = url(string)
            XCTAssertFalse(PrivacyURLValidator.isLoopbackStreamURL(candidate), string)
            if candidate.scheme == "http" {
                XCTAssertThrowsError(try validator.validate(candidate), string) { error in
                    XCTAssertEqual(error as? PrivacyError, .insecureScheme, string)
                }
            }
        }
    }

    func testStreamValidationStillRejectsInfoHash() {
        let validator = PrivacyURLValidator(settings: PrivacySettings(enforceHTTPS: true, blockP2P: false))
        XCTAssertThrowsError(try validator.validate(StreamSource(infoHash: sampleHash))) { error in
            XCTAssertEqual(error as? PrivacyError, .p2pNotAllowed)
        }
    }

    // MARK: - TorrentStreamRequest.make

    func testMakeRequestDirect() throws {
        let stream = StreamSource(
            infoHash: " \(sampleHash) ",
            fileIdx: 2,
            sources: ["tracker:udp://tracker.example.org:80", " ", "dht:\(sampleHash)", "tracker:udp://tracker.example.org:80"]
        )
        let request = try TorrentStreamRequest.make(
            stream: stream,
            privacy: PrivacySettings(blockP2P: false),
            credentials: ProxyCredentials(username: "alice", password: "pw")
        )
        XCTAssertEqual(request, TorrentStreamRequest(
            infoHash: sampleHash,
            fileIdx: 2,
            trackers: ["tracker:udp://tracker.example.org:80", "dht:\(sampleHash)"],
            proxyHost: "",
            proxyPort: 0,
            proxyUser: "",
            proxyPass: ""
        ))
        XCTAssertEqual(request.trackersCSV, "tracker:udp://tracker.example.org:80,dht:\(sampleHash)")
    }

    func testMakeRequestUnknownFileIdx() throws {
        let privacy = PrivacySettings(blockP2P: false)
        XCTAssertEqual(try TorrentStreamRequest.make(stream: StreamSource(infoHash: sampleHash), privacy: privacy, credentials: nil).fileIdx, -1)
        XCTAssertEqual(try TorrentStreamRequest.make(stream: StreamSource(infoHash: sampleHash, fileIdx: -5), privacy: privacy, credentials: nil).fileIdx, -1)
        XCTAssertEqual(try TorrentStreamRequest.make(stream: StreamSource(infoHash: sampleHash), privacy: privacy, credentials: nil).trackers, [])
    }

    func testMakeRequestWithProxyAndCredentials() throws {
        let privacy = PrivacySettings(blockP2P: false, proxyEnabled: true, proxyHost: " 100.64.0.1 ", proxyPort: 1080)
        let request = try TorrentStreamRequest.make(
            stream: StreamSource(infoHash: sampleHash),
            privacy: privacy,
            credentials: ProxyCredentials(username: "alice", password: "pw")
        )
        XCTAssertEqual(request.proxyHost, "100.64.0.1")
        XCTAssertEqual(request.proxyPort, 1080)
        XCTAssertEqual(request.proxyUser, "alice")
        XCTAssertEqual(request.proxyPass, "pw")
        XCTAssertFalse(request.description.contains("pw"))
        XCTAssertFalse(request.description.contains("alice"))

        let anonymous = try TorrentStreamRequest.make(stream: StreamSource(infoHash: sampleHash), privacy: privacy, credentials: nil)
        XCTAssertEqual(anonymous.proxyHost, "100.64.0.1")
        XCTAssertEqual(anonymous.proxyUser, "")
        XCTAssertEqual(anonymous.proxyPass, "")
    }

    func testMakeRequestFallsBackToDirectWhenProxyOffOrInvalid() throws {
        let direct = [
            PrivacySettings(blockP2P: false, proxyEnabled: false),
            PrivacySettings(blockP2P: false, proxyEnabled: false, proxyHost: "100.64.0.1", proxyPort: 1080),
            PrivacySettings(blockP2P: false, proxyEnabled: true, proxyHost: "", proxyPort: 1080),
            PrivacySettings(blockP2P: false, proxyEnabled: true, proxyHost: "", proxyPort: nil),
            PrivacySettings(blockP2P: false, proxyEnabled: true, proxyHost: "   ", proxyPort: 1080),
            PrivacySettings(blockP2P: false, proxyEnabled: true, proxyHost: "100.64.0.1", proxyPort: nil),
            PrivacySettings(blockP2P: false, proxyEnabled: true, proxyHost: "100.64.0.1", proxyPort: 0),
            PrivacySettings(blockP2P: false, proxyEnabled: true, proxyHost: "100.64.0.1", proxyPort: 70000)
        ]
        for privacy in direct {
            let request = try TorrentStreamRequest.make(
                stream: StreamSource(infoHash: sampleHash),
                privacy: privacy,
                credentials: ProxyCredentials(username: "alice", password: "pw")
            )
            XCTAssertEqual(request.infoHash, sampleHash)
            XCTAssertEqual(request.proxyHost, "")
            XCTAssertEqual(request.proxyPort, 0)
            XCTAssertEqual(request.proxyUser, "")
            XCTAssertEqual(request.proxyPass, "")
        }
    }

    func testSmartPlayAllowsInfoHashWithProxyOff() {
        let torrent = StreamSource(infoHash: sampleHash, name: "Torrentio\n1080p")
        let privacy = PrivacySettings(blockP2P: false, proxyEnabled: false)
        XCTAssertFalse(privacy.isProxyActive)
        XCTAssertTrue(SmartPlayEngine.isAllowed(torrent, privacy: privacy))
        XCTAssertNoThrow(try TorrentStreamRequest.make(stream: torrent, privacy: privacy, credentials: nil))
    }

    func testMakeRequestRejectsWhenZeroP2POrMissingHash() {
        XCTAssertThrowsError(try TorrentStreamRequest.make(stream: StreamSource(infoHash: sampleHash), privacy: PrivacySettings(blockP2P: true), credentials: nil)) { error in
            XCTAssertEqual(error as? PrivacyError, .p2pNotAllowed)
        }
        XCTAssertThrowsError(try TorrentStreamRequest.make(stream: StreamSource(url: "https://cdn.example/a.mkv"), privacy: PrivacySettings(blockP2P: false), credentials: nil)) { error in
            XCTAssertEqual(error as? TorrentStreamError, .missingInfoHash)
        }
        XCTAssertThrowsError(try TorrentStreamRequest.make(stream: StreamSource(infoHash: "  "), privacy: PrivacySettings(blockP2P: false), credentials: nil)) { error in
            XCTAssertEqual(error as? TorrentStreamError, .missingInfoHash)
        }
    }

    // MARK: - Errors

    func testErrorMessagesNeverContainCredentials() {
        let request = TorrentStreamRequest(
            infoHash: sampleHash,
            fileIdx: -1,
            trackers: [],
            proxyHost: "100.64.0.1",
            proxyPort: 1080,
            proxyUser: "user-7c1f",
            proxyPass: "pass-9d2e"
        )
        let sanitized = request.sanitized("dial socks5://user-7c1f:pass-9d2e@100.64.0.1:1080: auth failed for user-7c1f")
        XCTAssertFalse(sanitized.contains("user-7c1f"))
        XCTAssertFalse(sanitized.contains("pass-9d2e"))
        XCTAssertTrue(sanitized.contains("100.64.0.1"))

        let errors: [TorrentStreamError] = [.missingInfoHash, .engineUnavailable, .engineFailed(sanitized), .invalidStreamURL, .cancelled]
        for error in errors {
            let message = error.localizedDescription
            XCTAssertFalse(message.isEmpty)
            XCTAssertFalse(message.contains("user-7c1f"))
            XCTAssertFalse(message.contains("pass-9d2e"))
        }
    }

    func testServiceWithoutEngineThrowsDescriptiveError() async {
        guard !TorrentStreamService.isEngineAvailable else { return }
        let service = TorrentStreamService()
        do {
            _ = try await service.start(TorrentStreamRequest(infoHash: sampleHash, fileIdx: -1, trackers: [], proxyHost: "", proxyPort: 0, proxyUser: "", proxyPass: ""))
            XCTFail("Expected engineUnavailable")
        } catch {
            XCTAssertEqual(error as? TorrentStreamError, .engineUnavailable)
            XCTAssertFalse(error.localizedDescription.isEmpty)
        }
        service.stop()
    }

    // MARK: - Mock service

    func testMockServiceRecordsRequestsAndStops() async throws {
        let mock = RecordingTorrentStreamService()
        let servicing: TorrentStreamServicing = mock
        let request = try TorrentStreamRequest.make(
            stream: StreamSource(infoHash: sampleHash, fileIdx: 0, sources: ["tracker:udp://t.example:80"]),
            privacy: PrivacySettings(blockP2P: false),
            credentials: nil
        )
        let streamURL = try await servicing.start(request)
        XCTAssertTrue(PrivacyURLValidator.isLoopbackStreamURL(streamURL))
        XCTAssertNoThrow(try PrivacyURLValidator(settings: PrivacySettings()).validate(streamURL))
        XCTAssertEqual(mock.requests, [request])

        servicing.stop()
        XCTAssertEqual(mock.stopCount, 1)

        mock.failure = TorrentStreamError.engineFailed("no peers")
        do {
            _ = try await servicing.start(request)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? TorrentStreamError, .engineFailed("no peers"))
        }
        XCTAssertEqual(mock.requests.count, 2)
    }
}

final class RecordingTorrentStreamService: TorrentStreamServicing {
    var requests: [TorrentStreamRequest] = []
    var stopCount = 0
    var failure: Error?
    var streamURL = URL(string: "http://127.0.0.1:49152/s/0123456789abcdef0123456789abcdef/movie.mkv")!

    func start(_ request: TorrentStreamRequest) async throws -> URL {
        requests.append(request)
        if let failure {
            throw failure
        }
        return streamURL
    }

    func stop() {
        stopCount += 1
    }
}
