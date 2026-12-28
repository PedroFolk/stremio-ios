import XCTest
@testable import StremioIOS

final class SmartPlayEngineTests: XCTestCase {
    private let strict = PrivacySettings(enforceHTTPS: true, blockP2P: true)
    private let relaxed = PrivacySettings(enforceHTTPS: false, blockP2P: false)

    private func stream(_ name: String, _ title: String = "", url: String? = nil, infoHash: String? = nil) -> StreamSource {
        StreamSource(
            url: url ?? "https://cdn.example/\(UUID().uuidString).mkv",
            infoHash: infoHash,
            name: name,
            title: title,
            addonName: "Test"
        )
    }

    private func rules(_ preset: SmartPlayPreset, languages: [String] = [], maxSizeGB: Double? = nil) -> SmartPlayRules {
        SmartPlayRules(preset: preset, preferredLanguages: languages, maxSizeGB: maxSizeGB)
    }

    func testEmptyInputReturnsNilBest() {
        let result = SmartPlayEngine.rank([], rules: SmartPlayRules(), privacy: strict)
        XCTAssertNil(result.best)
        XCTAssertTrue(result.ranked.isEmpty)
        XCTAssertNil(result.bestBadge)
    }

    func testAllFilteredReturnsNilBest() {
        let streams = [
            StreamSource(infoHash: "abc", name: "4k RD+"),
            StreamSource(url: "http://insecure.example/a.mkv", name: "1080p"),
            StreamSource(url: "magnet:?xt=urn:btih:abc", name: "720p")
        ]
        let result = SmartPlayEngine.rank(streams, rules: SmartPlayRules(), privacy: strict)
        XCTAssertNil(result.best)
        XCTAssertTrue(result.ranked.isEmpty)
    }

    func testZeroP2PFilter() {
        let hybrid = StreamSource(url: "https://cdn.example/hybrid.mkv", infoHash: "abc", name: "4k RD+")
        let direct = StreamSource(url: "https://cdn.example/direct.mkv", name: "720p")
        let torrentOnly = StreamSource(infoHash: "def", name: "4k")
        let magnet = StreamSource(url: "magnet:?xt=urn:btih:def", name: "4k")
        let input = [hybrid, direct, torrentOnly, magnet]

        let blocked = SmartPlayEngine.rank(input, rules: rules(.maxQuality), privacy: PrivacySettings(enforceHTTPS: true, blockP2P: true))
        XCTAssertEqual(blocked.ranked.map(\.stream), [direct])

        // Peer health ranks first: the torrent-only source has no seeder info ("unknown"), so it
        // now sits below the direct sources, which don't depend on peers.
        let allowed = SmartPlayEngine.rank(input, rules: rules(.maxQuality), privacy: PrivacySettings(enforceHTTPS: true, blockP2P: false))
        XCTAssertEqual(allowed.ranked.map(\.stream), [hybrid, direct, torrentOnly])
        XCTAssertFalse(allowed.ranked.map(\.stream).contains(magnet))

        let relaxed = SmartPlayEngine.rank(input, rules: rules(.maxQuality), privacy: PrivacySettings(enforceHTTPS: false, blockP2P: false))
        XCTAssertEqual(relaxed.ranked.map(\.stream), [hybrid, direct, torrentOnly])
    }

    func testHTTPSOnlyFilter() {
        let insecure = StreamSource(url: "http://192.168.1.10:11470/a.mkv", name: "4k RD+")
        let secure = StreamSource(url: "https://cdn.example/b.mkv", name: "720p")
        let enforced = SmartPlayEngine.rank([insecure, secure], rules: rules(.maxQuality), privacy: PrivacySettings(enforceHTTPS: true))
        XCTAssertEqual(enforced.ranked.map(\.stream), [secure])

        let relaxed = SmartPlayEngine.rank([insecure, secure], rules: rules(.maxQuality), privacy: PrivacySettings(enforceHTTPS: false))
        XCTAssertEqual(relaxed.ranked.map(\.stream), [insecure, secure])
    }

    func testStreamsWithoutPlayableURLAreDropped() {
        let streams = [
            StreamSource(ytId: "abc", name: "1080p"),
            StreamSource(externalUrl: "https://example.com/watch", name: "1080p"),
            StreamSource(url: "   ", name: "1080p"),
            StreamSource(url: "ftp://example.com/a.mkv", name: "1080p"),
            StreamSource(url: "https://cdn.example/ok.mkv", name: "480p")
        ]
        let result = SmartPlayEngine.rank(streams, rules: rules(.balanced), privacy: relaxed)
        XCTAssertEqual(result.ranked.map(\.stream.url), ["https://cdn.example/ok.mkv"])
    }

    func testBalancedPicksBestCachedUnderBudget() {
        let huge = stream("[RD+] Torrentio\n4k DV", "💾 24.6 GB")
        let fourK = stream("[RD+] Torrentio\n4k", "💾 12 GB")
        let hd = stream("[RD+] Torrentio\n1080p", "💾 4.2 GB")
        let uncached = stream("Torrentio\n4k DV", "💾 9 GB")
        let small = stream("[RD+] Torrentio\n720p", "💾 1.1 GB")
        let result = SmartPlayEngine.rank([huge, uncached, small, hd, fourK], rules: rules(.balanced), privacy: strict)
        XCTAssertEqual(result.best, fourK)
        XCTAssertEqual(result.ranked.first?.badge, "4K · RD+ · 12.0 GB")
        XCTAssertEqual(result.ranked.map(\.stream).prefix(2), [fourK, hd])
        XCTAssertEqual(result.ranked.count, 5)
    }

    func testBalancedRespectsCustomMaxSize() {
        let fourK = stream("[RD+] 4k", "💾 12 GB")
        let hd = stream("[RD+] 1080p", "💾 4.2 GB")
        let result = SmartPlayEngine.rank([fourK, hd], rules: rules(.balanced, maxSizeGB: 5), privacy: strict)
        XCTAssertEqual(result.best, hd)
    }

    func testBalancedFallsBackWhenNothingFits() {
        let big = stream("4k", "💾 40 GB")
        let bigger = stream("4k", "💾 60 GB")
        let result = SmartPlayEngine.rank([bigger, big], rules: rules(.balanced), privacy: strict)
        XCTAssertEqual(result.best, big)
    }

    func testFastLightPicksSmallestCachedUpTo1080p() {
        let fourK = stream("[RD+] 4k", "💾 8 GB")
        let hd = stream("[RD+] 1080p", "💾 4.2 GB")
        let light = stream("[RD+] 720p", "💾 1.1 GB")
        let uncachedTiny = stream("480p", "💾 400 MB")
        let unknownSize = stream("[RD+] 480p")
        let result = SmartPlayEngine.rank([fourK, hd, uncachedTiny, unknownSize, light], rules: rules(.fastLight), privacy: strict)
        XCTAssertEqual(result.best, light)
        XCTAssertEqual(result.ranked.map(\.stream).prefix(3), [light, hd, unknownSize])
        XCTAssertEqual(result.ranked.first?.badge, "720p · RD+ · 1.1 GB")
    }

    func testMaxQualityPicksDolbyVisionRemux() {
        let remuxDV = stream("Torrentio\n4k DV", "Dune.2160p.BluRay.REMUX.DV.mkv\n💾 60 GB")
        let dv = stream("[RD+] Torrentio\n4k DV", "💾 24.6 GB")
        let hdr = stream("[RD+] Torrentio\n4k HDR", "💾 30 GB")
        let remux1080 = stream("[RD+] 1080p", "BluRay.REMUX\n💾 40 GB")
        let result = SmartPlayEngine.rank([hdr, remux1080, dv, remuxDV], rules: rules(.maxQuality), privacy: strict)
        XCTAssertEqual(result.best, remuxDV)
        XCTAssertEqual(result.ranked.map(\.stream), [remuxDV, dv, hdr, remux1080])
        XCTAssertEqual(result.ranked.first?.isRemux, true)
        XCTAssertEqual(result.ranked.first?.isDolbyVision, true)
        XCTAssertEqual(result.ranked.first?.badge, "4K DV · 60.0 GB")
    }

    func testPreferredLanguageBoost() {
        let english = stream("[RD+] 1080p", "English\n💾 4 GB")
        let dubbed = stream("[RD+] 1080p", "Dublado\n💾 4 GB")
        let result = SmartPlayEngine.rank([english, dubbed], rules: rules(.balanced, languages: ["pt-BR", "en"]), privacy: strict)
        XCTAssertEqual(result.best, dubbed)
        let englishFirst = SmartPlayEngine.rank([english, dubbed], rules: rules(.balanced, languages: ["en"]), privacy: strict)
        XCTAssertEqual(englishFirst.best, english)
        let prefixMatch = SmartPlayEngine.rank([english, dubbed], rules: rules(.fastLight, languages: ["pt"]), privacy: strict)
        XCTAssertEqual(prefixMatch.best, dubbed)
    }

    func testLanguageMatching() {
        XCTAssertTrue(SmartPlayEngine.languageMatches("pt-BR", "pt"))
        XCTAssertTrue(SmartPlayEngine.languageMatches("pt-BR", "PT-br"))
        XCTAssertTrue(SmartPlayEngine.languageMatches("multi", "en"))
        XCTAssertFalse(SmartPlayEngine.languageMatches("en", "pt-BR"))
        XCTAssertEqual(SmartPlayEngine.languageScore([], preferred: ["en"]), 0)
        XCTAssertEqual(SmartPlayEngine.languageScore(["en"], preferred: ["pt-BR", "en"]), 1)
        XCTAssertEqual(SmartPlayEngine.languageScore(["pt-BR"], preferred: ["pt-BR", "en"]), 2)
    }

    func testTiesKeepInputOrder() {
        let first = stream("[RD+] 1080p", "💾 4 GB", url: "https://cdn.example/1.mkv")
        let second = stream("[RD+] 1080p", "💾 4 GB", url: "https://cdn.example/2.mkv")
        let third = stream("[RD+] 1080p", "💾 4 GB", url: "https://cdn.example/3.mkv")
        for preset in SmartPlayPreset.allCases {
            let result = SmartPlayEngine.rank([first, second, third], rules: rules(preset), privacy: strict)
            XCTAssertEqual(result.ranked.map(\.stream), [first, second, third], preset.rawValue)
        }
    }

    func testScoresDescendAndRankedCarriesTraits() {
        let a = stream("[RD+] 4k DV", "👤 10 💾 12 GB Dublado")
        let b = stream("720p", "💾 1 GB")
        let result = SmartPlayEngine.rank([b, a], rules: rules(.balanced, languages: ["pt-BR"]), privacy: strict)
        XCTAssertEqual(result.ranked.map(\.stream), [a, b])
        XCTAssertGreaterThan(result.ranked[0].score, result.ranked[1].score)
        let top = result.ranked[0]
        XCTAssertEqual(top.resolution, 2160)
        XCTAssertTrue(top.isHDR)
        XCTAssertTrue(top.isCached)
        XCTAssertEqual(top.cachedTag, "RD+")
        XCTAssertEqual(top.seeders, 10)
        XCTAssertEqual(top.languages, ["pt-BR"])
        XCTAssertNotNil(top.sizeBytes)
        XCTAssertEqual(top.id, a.id)
    }

    func testBadgeFallsBackToAddonName() {
        let plain = StreamSource(url: "https://cdn.example/x.mp4", name: "Direct", addonName: "My Addon")
        let result = SmartPlayEngine.rank([plain], rules: SmartPlayRules(), privacy: strict)
        XCTAssertEqual(result.bestBadge, "My Addon")
    }
}
