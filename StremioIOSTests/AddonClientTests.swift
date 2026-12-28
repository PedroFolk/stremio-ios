import XCTest
@testable import StremioIOS

final class AddonClientTests: XCTestCase {
    private var client: StremioAddonClient!

    private let cinemetaURL = "https://cinemeta.test/manifest.json"
    private let streamsURL = "https://streams.test/token/manifest.json"
    private let brokenURL = "https://broken.test/manifest.json"
    private let offlineURL = "https://offline.test/manifest.json"

    override func setUp() {
        super.setUp()
        StubURLProtocol.reset()
        client = StremioAddonClient(
            session: StubURLProtocol.makeSession(),
            validator: PrivacyURLValidator(settings: PrivacySettings())
        )
    }

    override func tearDown() {
        StubURLProtocol.reset()
        client = nil
        super.tearDown()
    }

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    private var cinemetaManifestJSON: String {
        """
        {
          "id": "com.linvo.cinemeta",
          "version": "3.0.13",
          "name": "Cinemeta",
          "resources": ["catalog", "meta", "addon_catalog"],
          "types": ["movie", "series"],
          "idPrefixes": ["tt"],
          "catalogs": [
            {"type": "movie", "id": "top", "name": "Popular", "extra": [{"name": "search"}, {"name": "genre", "options": ["Action"]}, {"name": "skip"}]},
            {"type": "series", "id": "top", "name": "Popular", "extra": [{"name": "search"}, {"name": "skip"}]},
            {"type": "movie", "id": "imdbRating", "extra": [{"name": "genre", "isRequired": true}]}
          ]
        }
        """
    }

    private var cinemetaManifest: AddonManifest {
        get throws { try decode(AddonManifest.self, cinemetaManifestJSON) }
    }

    private func manifest(id: String, name: String, resources: String, catalogs: String = "[]") throws -> AddonManifest {
        try decode(AddonManifest.self, """
        {"id": "\(id)", "version": "1.0.0", "name": "\(name)", "resources": \(resources), "types": ["movie", "series"], "catalogs": \(catalogs)}
        """)
    }

    func testDecodesCatalogResponseFixture() throws {
        let response = try decode(CatalogResponse.self, """
        {"metas": [
          {"id": "tt15239678", "type": "movie", "name": "Dune: Part Two", "releaseInfo": "2024", "poster": "https://images.metahub.space/poster/medium/tt15239678/img"},
          {"type": "movie", "name": "Broken without id"},
          {"id": "tt11280740", "type": "series", "name": "Severance", "releaseInfo": "2022–"}
        ]}
        """)
        XCTAssertEqual(response.metas.map(\.id), ["tt15239678", "tt11280740"])
        XCTAssertEqual(response.metas.first?.year, 2024)
        XCTAssertTrue(try decode(CatalogResponse.self, "{}").metas.isEmpty)
    }

    func testDecodesMetaAndStreamsResponseFixtures() throws {
        let meta = try decode(MetaResponse.self, """
        {"meta": {"id": "tt11280740", "type": "series", "name": "Severance", "videos": [
          {"id": "tt11280740:1:1", "title": "Good News About Hell", "season": 1, "episode": 1},
          {"id": "tt11280740:2:1", "name": "Hello, Ms. Cobel", "season": 2, "number": 1}
        ]}}
        """)
        XCTAssertEqual(meta.meta?.name, "Severance")
        XCTAssertEqual(meta.meta?.seasons, [1, 2])
        XCTAssertNil(try decode(MetaResponse.self, "{}").meta)

        let streams = try decode(StreamsResponse.self, """
        {"streams": [
          {"name": "[RD+] Torrentio\\n4k DV", "title": "Dune.Part.Two.2160p.DV.mkv\\n👤 152 💾 24.6 GB", "url": "https://debrid.example/dl/1"},
          {"name": "Torrentio\\n1080p", "title": "Dune 1080p", "infoHash": "0123456789abcdef0123456789abcdef01234567", "fileIdx": 2},
          {"title": "Odd", "url": 42, "behaviorHints": {"videoSize": "1048576", "filename": "a.mkv"}}
        ]}
        """)
        XCTAssertEqual(streams.streams.count, 3)
        XCTAssertEqual(streams.streams[0].url, "https://debrid.example/dl/1")
        XCTAssertTrue(streams.streams[1].isP2P)
        XCTAssertEqual(streams.streams[2].behaviorHints?.videoSize, 1_048_576)
        XCTAssertTrue(try decode(StreamsResponse.self, #"{"streams": null}"#).streams.isEmpty)
    }

    func testFetchManifestNormalizesURL() async throws {
        StubURLProtocol.stub(cinemetaURL, json: cinemetaManifestJSON)
        let manifest = try await client.fetchManifest(url: "stremio://cinemeta.test/")
        XCTAssertEqual(manifest.name, "Cinemeta")
        XCTAssertTrue(manifest.supportsSearch)
        XCTAssertEqual(StubURLProtocol.requestedURLs, [cinemetaURL])

        let addon = try await client.addon(from: "cinemeta.test")
        XCTAssertEqual(addon.manifestURL, cinemetaURL)
        XCTAssertEqual(addon.manifest?.id, "com.linvo.cinemeta")
        XCTAssertEqual(addon.displayName, "Cinemeta")
    }

    func testSingleRequestsBuildExpectedURLs() async throws {
        let addon = AddonConfig(manifestURL: cinemetaURL, manifest: try cinemetaManifest)
        StubURLProtocol.stub(
            "https://cinemeta.test/catalog/movie/top/search=dune%20part%20two.json",
            json: #"{"metas": [{"id": "tt15239678", "type": "movie", "name": "Dune: Part Two"}]}"#
        )
        StubURLProtocol.stub(
            "https://cinemeta.test/meta/movie/tt15239678.json",
            json: #"{"meta": {"id": "tt15239678", "type": "movie", "name": "Dune: Part Two"}}"#
        )
        StubURLProtocol.stub(
            "https://cinemeta.test/stream/series/tt11280740:1:1.json",
            json: #"{"streams": [{"url": "https://cdn.example/s1e1.mp4"}]}"#
        )
        let items = try await client.catalog(addon: addon, type: "movie", id: "top", extra: [.search("dune part two")])
        XCTAssertEqual(items.map(\.id), ["tt15239678"])
        let meta = try await client.meta(addon: addon, type: "movie", id: "tt15239678")
        XCTAssertEqual(meta.name, "Dune: Part Two")
        let streams = try await client.streams(addon: addon, type: "series", videoId: "tt11280740:1:1")
        XCTAssertEqual(streams.map(\.url), ["https://cdn.example/s1e1.mp4"])
    }

    func testBadStatusThrows() async throws {
        let addon = AddonConfig(manifestURL: brokenURL)
        StubURLProtocol.stub("https://broken.test/meta/movie/tt1.json", status: 500, json: "{}")
        do {
            _ = try await client.meta(addon: addon, type: "movie", id: "tt1")
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? AddonClientError, .badStatus(500))
        }
    }

    func testInsecureAddonBlockedBeforeRequest() async throws {
        let addon = AddonConfig(manifestURL: "http://insecure.test/manifest.json")
        do {
            _ = try await client.streams(addon: addon, type: "movie", videoId: "tt1")
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? PrivacyError, .insecureScheme)
        }
        XCTAssertTrue(StubURLProtocol.requestedURLs.isEmpty)
    }

    func testStreamsAggregationSurvivesFailingAddon() async throws {
        let streamResources = #"[{"name": "stream", "types": ["movie", "series"], "idPrefixes": ["tt"]}]"#
        let good = AddonConfig(manifestURL: streamsURL, manifest: try manifest(id: "good", name: "Good Streams", resources: streamResources))
        let broken = AddonConfig(manifestURL: brokenURL, manifest: try manifest(id: "broken", name: "Broken", resources: streamResources))
        let fetched = AddonConfig(manifestURL: "https://fetched.test/manifest.json", name: "Renamed")
        let offline = AddonConfig(manifestURL: offlineURL)
        let disabled = AddonConfig(manifestURL: "https://disabled.test/manifest.json", isEnabled: false, manifest: try manifest(id: "off", name: "Off", resources: streamResources))
        let metaOnly = AddonConfig(manifestURL: cinemetaURL, manifest: try cinemetaManifest)

        StubURLProtocol.stub("https://streams.test/token/stream/movie/tt15239678.json", json: """
        {"streams": [
          {"name": "4k", "url": "https://cdn.example/a.mkv"},
          {"name": "1080p", "url": "https://cdn.example/b.mkv"},
          {"name": "p2p", "infoHash": "abc", "fileIdx": 1}
        ]}
        """)
        StubURLProtocol.stub("https://broken.test/stream/movie/tt15239678.json", status: 500, json: "{}")
        StubURLProtocol.stub("https://fetched.test/manifest.json", json: """
        {"id": "fetched", "name": "Fetched", "resources": \(streamResources), "types": ["movie"], "catalogs": []}
        """)
        StubURLProtocol.stub("https://fetched.test/stream/movie/tt15239678.json", json: """
        {"streams": [
          {"name": "dup", "url": "https://cdn.example/a.mkv"},
          {"name": "dup p2p", "infoHash": "abc", "fileIdx": 1},
          {"name": "720p", "url": "https://cdn.example/c.mkv"}
        ]}
        """)
        StubURLProtocol.stub("https://disabled.test/stream/movie/tt15239678.json", json: #"{"streams": [{"url": "https://cdn.example/z.mkv"}]}"#)

        let streams = await client.streams(
            addons: [good, broken, offline, disabled, metaOnly, fetched],
            type: "movie",
            videoId: "tt15239678"
        )
        XCTAssertEqual(streams.map(\.name), ["4k", "1080p", "p2p", "720p"])
        XCTAssertEqual(streams.map(\.addonName), ["Good Streams", "Good Streams", "Good Streams", "Renamed"])
        let requested = StubURLProtocol.requestedURLs
        XCTAssertFalse(requested.contains { $0.hasPrefix("https://disabled.test") })
        XCTAssertFalse(requested.contains { $0.hasPrefix("https://cinemeta.test/stream") })
    }

    func testCatalogAggregationDedupesAndSkipsRequiredExtras() async throws {
        let other = AddonConfig(
            manifestURL: streamsURL,
            manifest: try manifest(
                id: "other",
                name: "Other",
                resources: #"["catalog"]"#,
                catalogs: #"[{"type": "movie", "id": "trending"}]"#
            )
        )
        let broken = AddonConfig(
            manifestURL: brokenURL,
            manifest: try manifest(id: "broken", name: "Broken", resources: #"["catalog"]"#, catalogs: #"[{"type": "movie", "id": "x"}]"#)
        )
        let cinemeta = AddonConfig(manifestURL: cinemetaURL, manifest: try cinemetaManifest)
        StubURLProtocol.stub("https://cinemeta.test/catalog/movie/top.json", json: """
        {"metas": [{"id": "tt1", "type": "movie", "name": "One"}, {"id": "tt2", "type": "movie", "name": "Two"}]}
        """)
        StubURLProtocol.stub("https://streams.test/token/catalog/movie/trending.json", json: """
        {"metas": [{"id": "tt2", "type": "movie", "name": "Two again"}, {"id": "tt3", "type": "movie", "name": "Three"}]}
        """)
        StubURLProtocol.stub("https://broken.test/catalog/movie/x.json", status: 503, json: "{}")

        let items = await client.catalogs(addons: [cinemeta, broken, other], type: "movie")
        XCTAssertEqual(items.map(\.id), ["tt1", "tt2", "tt3"])
        XCTAssertEqual(items[1].name, "Two")
        XCTAssertFalse(StubURLProtocol.requestedURLs.contains { $0.contains("imdbRating") })
    }

    func testSearchQueriesSearchCatalogsAndFetchesStaticCatalogs() async throws {
        let cinemeta = AddonConfig(manifestURL: cinemetaURL, manifest: try cinemetaManifest)
        let noSearch = AddonConfig(
            manifestURL: streamsURL,
            manifest: try manifest(id: "plain", name: "Plain", resources: #"["catalog"]"#, catalogs: #"[{"type": "movie", "id": "top"}]"#)
        )
        StubURLProtocol.stub("https://cinemeta.test/catalog/movie/top/search=sever%26ance.json", json: """
        {"metas": [{"id": "tt9", "type": "movie", "name": "Movie"}]}
        """)
        StubURLProtocol.stub("https://cinemeta.test/catalog/series/top/search=sever%26ance.json", json: """
        {"metas": [{"id": "tt11280740", "type": "series", "name": "Severance"}, {"id": "tt9", "type": "series", "name": "Dup"}]}
        """)
        let items = await client.search("  sever&ance ", addons: [noSearch, cinemeta])
        XCTAssertEqual(items.map(\.id), ["tt9", "tt11280740"])
        XCTAssertFalse(StubURLProtocol.requestedURLs.contains { $0.hasPrefix("https://streams.test/token/catalog/movie/top/search") })
        XCTAssertTrue(StubURLProtocol.requestedURLs.contains("https://streams.test/token/catalog/movie/top.json"))
        XCTAssertFalse(StubURLProtocol.requestedURLs.contains { $0.contains("imdbRating") })

        let empty = await client.search("   ", addons: [cinemeta])
        XCTAssertTrue(empty.isEmpty)
    }

    func testMetaAggregationReturnsFirstSuccessInAddonOrder() async throws {
        let metaResources = #"[{"name": "meta", "types": ["movie"], "idPrefixes": ["tt"]}]"#
        let broken = AddonConfig(manifestURL: brokenURL, manifest: try manifest(id: "broken", name: "Broken", resources: metaResources))
        let first = AddonConfig(manifestURL: cinemetaURL, manifest: try cinemetaManifest)
        let second = AddonConfig(manifestURL: streamsURL, manifest: try manifest(id: "second", name: "Second", resources: metaResources))
        StubURLProtocol.stub("https://broken.test/meta/movie/tt15239678.json", status: 404, json: "{}")
        StubURLProtocol.stub("https://cinemeta.test/meta/movie/tt15239678.json", json: #"{"meta": {"id": "tt15239678", "type": "movie", "name": "From Cinemeta"}}"#)
        StubURLProtocol.stub("https://streams.test/token/meta/movie/tt15239678.json", json: #"{"meta": {"id": "tt15239678", "type": "movie", "name": "From Second"}}"#)

        let meta = try await client.meta(addons: [broken, first, second], type: "movie", id: "tt15239678")
        XCTAssertEqual(meta.name, "From Cinemeta")

        do {
            _ = try await client.meta(addons: [broken], type: "movie", id: "tt15239678")
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? AddonClientError, .notFound)
        }
    }
}
