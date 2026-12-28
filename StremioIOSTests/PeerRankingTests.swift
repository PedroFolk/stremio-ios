import XCTest
@testable import StremioIOS

final class PeerRankingTests: XCTestCase {
    private let p2p = PrivacySettings(enforceHTTPS: true, blockP2P: false)

    private func hash(_ seed: Character) -> String {
        String(repeating: String(seed), count: 40)
    }

    private func torrent(_ seed: Character, _ title: String, name: String = "Torrentio\n1080p") -> StreamSource {
        StreamSource(infoHash: hash(seed), name: name, title: title, sources: ["tracker:udp://tracker.example:80/announce"])
    }

    // MARK: - Tiers

    func testPeerHealthTiers() {
        XCTAssertEqual(PeerHealth(seeders: nil, requiresPeers: true), .unknown)
        XCTAssertEqual(PeerHealth(seeders: 0, requiresPeers: true), .noPeers)
        XCTAssertEqual(PeerHealth(seeders: 1, requiresPeers: true), .low)
        XCTAssertEqual(PeerHealth(seeders: PeerHealth.healthyThreshold - 1, requiresPeers: true), .low)
        XCTAssertEqual(PeerHealth(seeders: PeerHealth.healthyThreshold, requiresPeers: true), .healthy)
        XCTAssertEqual(PeerHealth(seeders: 0, requiresPeers: false), .notRequired)
        XCTAssertEqual(PeerHealth(seeders: nil, requiresPeers: false), .notRequired)
        XCTAssertFalse(PeerHealth.noPeers.isRecommendable)
        XCTAssertTrue(PeerHealth.unknown.isRecommendable)
        XCTAssertEqual(PeerHealth.notRequired.rankKey, PeerHealth.healthy.rankKey)
    }

    func testRankingOrdersByPeerHealthBeforePreset() {
        // 4K would win on quality, but peer health comes first for torrents.
        let dead4K = torrent("a", "👤 0", name: "Torrentio\n4k")
        let unknown4K = torrent("b", "no counts here", name: "Torrentio\n4k")
        let low1080 = torrent("c", "👤 2")
        let healthy720 = torrent("d", "👤 300", name: "Torrentio\n720p")
        let result = SmartPlayEngine.rank([dead4K, unknown4K, low1080, healthy720], rules: SmartPlayRules(preset: .maxQuality), privacy: p2p)
        XCTAssertEqual(result.ranked.map(\.stream), [healthy720, low1080, unknown4K, dead4K])
        XCTAssertEqual(result.ranked.map(\.peerHealth), [.healthy, .low, .unknown, .noPeers])
        XCTAssertEqual(result.best, healthy720)
    }

    func testSameHealthFallsBackToPreset() {
        let hd = torrent("a", "👤 50 💾 4 GB")
        let uhd = torrent("b", "👤 20 💾 12 GB", name: "Torrentio\n4k")
        let result = SmartPlayEngine.rank([hd, uhd], rules: SmartPlayRules(preset: .maxQuality), privacy: p2p)
        XCTAssertEqual(result.best, uhd)
    }

    func testDirectSourcesAreNotPenalisedForMissingSeeders() {
        let debrid = StreamSource(url: "https://debrid.example/1.mkv", infoHash: hash("a"), name: "[RD+] Torrentio\n1080p")
        let unknownTorrent = torrent("b", "no counts", name: "Torrentio\n4k")
        let result = SmartPlayEngine.rank([unknownTorrent, debrid], rules: SmartPlayRules(preset: .maxQuality), privacy: p2p)
        XCTAssertEqual(result.best, debrid)
        XCTAssertEqual(result.ranked.first?.peerHealth, .notRequired)
        XCTAssertNil(result.ranked.first?.peerLabel)
    }

    // MARK: - 0-peer exclusion

    func testZeroPeerTorrentIsNeverRecommended() {
        let dead = torrent("a", "👤 0", name: "Torrentio\n4k")
        let alive = torrent("b", "👤 3", name: "Torrentio\n480p")
        let result = SmartPlayEngine.rank([dead, alive], rules: SmartPlayRules(preset: .maxQuality), privacy: p2p)
        XCTAssertEqual(result.best, alive)
        XCTAssertEqual(result.bestRanked?.stream, alive)
        XCTAssertEqual(result.ranked.last?.peerLabel, "0 peers")
    }

    func testAllZeroPeersRecommendsNothingAndExplainsWhy() {
        let streams = [torrent("a", "👤 0"), torrent("b", "Seeders: 0")]
        let result = SmartPlayEngine.rank(streams, rules: .default, privacy: p2p)
        XCTAssertNil(result.best)
        XCTAssertNil(result.bestRanked)
        XCTAssertNil(result.bestBadge)
        XCTAssertEqual(result.ranked.count, 2, "0-peer sources stay listed so they can still be picked by hand")
        let reason = NoSourceReason.evaluate(streams: streams, privacy: p2p, ranked: result.ranked)
        XCTAssertEqual(reason, .noActivePeers)
        XCTAssertEqual(reason.title, "No sources with active peers")
        // Without the ranked list (or with nothing ranked) the older reasons still apply.
        XCTAssertEqual(NoSourceReason.evaluate(streams: streams, privacy: PrivacySettings(blockP2P: true)), .p2pBlocked)
    }

    // MARK: - Live counts

    func testLiveCountOverridesAddonCount() {
        let staleHealthy = torrent("a", "👤 500", name: "Torrentio\n4k")
        let staleDead = torrent("b", "👤 0")
        let live = [hash("a"): 0, hash("b"): 40]
        let result = SmartPlayEngine.rank([staleHealthy, staleDead], rules: SmartPlayRules(preset: .maxQuality), privacy: p2p, livePeers: live)
        XCTAssertEqual(result.best, staleDead)
        XCTAssertEqual(result.ranked.map(\.seeders), [40, 0])
        XCTAssertEqual(result.ranked.first?.peerLabel, "👤 40 peers")

        // Hashes without a live answer keep the add-on count.
        let partial = SmartPlayEngine.rank([staleHealthy, staleDead], rules: SmartPlayRules(preset: .maxQuality), privacy: p2p, livePeers: [hash("b"): 1])
        XCTAssertEqual(partial.ranked.map(\.seeders), [500, 1])
        XCTAssertEqual(partial.ranked.last?.peerLabel, "👤 1 peer")
    }

    func testLiveCountsIgnoredForDirectSources() {
        let debrid = StreamSource(url: "https://debrid.example/1.mkv", infoHash: hash("a"), name: "1080p", title: "👤 9")
        let traits = SmartPlayEngine.traits(for: debrid, livePeers: [hash("a"): 0])
        XCTAssertEqual(traits.seeders, 9)
        XCTAssertEqual(SmartPlayEngine.rank([debrid], rules: .default, privacy: p2p, livePeers: [hash("a"): 0]).best, debrid)
    }

    func testScrapeJSONDecoding() {
        let json = """
        {"\(hash("A"))":{"seeders":12,"leechers":3,"known":true},
         "\(hash("b"))":{"seeders":0,"leechers":0,"known":true},
         "\(hash("c"))":{"seeders":0,"leechers":0,"known":false},
         "\(hash("d"))":{"seeders":-1,"known":true},
         "\(hash("e"))":{"leechers":4}}
        """
        let counts = LivePeerCounts.decode(json)
        XCTAssertEqual(counts, [hash("a"): 12, hash("b"): 0])
        XCTAssertEqual(LivePeerCounts.decode("{}"), [:])
        XCTAssertEqual(LivePeerCounts.decode("not json"), [:])
        XCTAssertEqual(LivePeerCounts.decode(""), [:])
    }

    // MARK: - Scrape request

    func testScrapeRequestRespectsPrivacyAndCaps() throws {
        var streams = (0..<40).map { index in
            StreamSource(infoHash: String(format: "%040lx", index + 1), name: "1080p", sources: ["tracker:http://t\(index % 3).example/announce", "dht:x"])
        }
        streams.insert(StreamSource(url: "https://debrid.example/a.mkv", infoHash: hash("f"), name: "1080p"), at: 0)
        streams.append(streams[1]) // duplicate hash

        XCTAssertNil(PeerScrapeRequest.make(streams: streams, privacy: PrivacySettings(blockP2P: true), credentials: nil))

        let direct = try XCTUnwrap(PeerScrapeRequest.make(streams: streams, privacy: p2p, credentials: ProxyCredentials(username: "u", password: "p")))
        XCTAssertEqual(direct.infoHashes.count, PeerScrapeRequest.maxHashes)
        XCTAssertFalse(direct.infoHashes.contains(hash("f")), "debrid URLs are not scraped")
        XCTAssertEqual(direct.infoHashes.first, String(format: "%040lx", 1))
        XCTAssertEqual(Set(direct.trackers).count, direct.trackers.count)
        XCTAssertEqual(direct.trackers.count, 4)
        XCTAssertEqual(direct.proxyHost, "")
        XCTAssertEqual(direct.proxyUser, "", "credentials are only used with the proxy")

        let proxied = PrivacySettings(enforceHTTPS: true, blockP2P: false, proxyEnabled: true, proxyHost: " socks.example ", proxyPort: 1080)
        let viaProxy = try XCTUnwrap(PeerScrapeRequest.make(streams: streams, privacy: proxied, credentials: ProxyCredentials(username: "u", password: "secret-pw")))
        XCTAssertEqual(viaProxy.proxyHost, "socks.example")
        XCTAssertEqual(viaProxy.proxyPort, 1080)
        XCTAssertEqual(viaProxy.proxyPass, "secret-pw")
        XCTAssertFalse(String(describing: viaProxy).contains("secret-pw"))
        XCTAssertFalse(String(reflecting: viaProxy).contains("secret-pw"))

        let chunks = viaProxy.chunked(by: 10)
        XCTAssertEqual(chunks.map(\.infoHashes.count), [10, 10, 10])
        XCTAssertEqual(chunks.flatMap(\.infoHashes), viaProxy.infoHashes)
        XCTAssertTrue(chunks.allSatisfy { $0.proxyHost == "socks.example" && $0.trackers == viaProxy.trackers })

        XCTAssertNil(PeerScrapeRequest.make(streams: [StreamSource(url: "https://cdn.example/a.mkv", name: "1080p")], privacy: p2p, credentials: nil))
    }

    func testStubScraperConformsAndMerges() async {
        final class StubScraper: PeerScraping {
            var requests: [PeerScrapeRequest] = []
            func scrapePeers(_ request: PeerScrapeRequest) async -> [String: Int] {
                requests.append(request)
                return Dictionary(uniqueKeysWithValues: request.infoHashes.map { ($0, 7) })
            }
        }
        let stub = StubScraper()
        let stream = torrent("a", "👤 0")
        let request = PeerScrapeRequest.make(streams: [stream], privacy: p2p, credentials: nil)
        XCTAssertNotNil(request)
        let counts = await stub.scrapePeers(request!)
        XCTAssertEqual(stub.requests.count, 1)
        XCTAssertEqual(SmartPlayEngine.rank([stream], rules: .default, privacy: p2p, livePeers: counts).best, stream)
    }
}
