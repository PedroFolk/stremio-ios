import XCTest
@testable import StremioIOS

final class SearchAggregationTests: XCTestCase {
    private var client: StremioAddonClient!

    private let cinemetaURL = "https://cinemeta.test/manifest.json"
    private let openMoviesURL = "https://openmovies.test/manifest.json"
    private let brokenURL = "https://broken.test/manifest.json"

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

    private func manifest(id: String, name: String, types: String = #"["movie", "series"]"#, catalogs: String) throws -> AddonManifest {
        try JSONDecoder().decode(AddonManifest.self, from: Data("""
        {"id": "\(id)", "version": "1.0.0", "name": "\(name)", "resources": ["catalog"], "types": \(types), "catalogs": \(catalogs)}
        """.utf8))
    }

    private func cinemeta() throws -> AddonConfig {
        AddonConfig(
            manifestURL: cinemetaURL,
            manifest: try manifest(id: "com.linvo.cinemeta", name: "Cinemeta", catalogs: """
            [
              {"type": "movie", "id": "top", "extra": [{"name": "search"}, {"name": "skip"}]},
              {"type": "series", "id": "top", "extra": [{"name": "search"}, {"name": "skip"}]},
              {"type": "movie", "id": "imdbRating", "extra": [{"name": "genre", "isRequired": true}]}
            ]
            """)
        )
    }

    private func openMovies() throws -> AddonConfig {
        AddonConfig(
            manifestURL: openMoviesURL,
            manifest: try manifest(
                id: "org.openmovies",
                name: "Open Movies (HTTPS Test)",
                types: #"["movie", "channel"]"#,
                catalogs: """
                [
                  {"type": "movie", "id": "open"},
                  {"type": "channel", "id": "shorts", "extra": [{"name": "skip"}]},
                  {"type": "movie", "id": "byGenre", "extra": [{"name": "genre", "isRequired": true}]}
                ]
                """
            )
        )
    }

    private func stubOpenMovies() {
        StubURLProtocol.stub("https://openmovies.test/catalog/movie/open.json", json: """
        {"metas": [
          {"id": "open:bbb", "type": "movie", "name": "Big Buck Bunny"},
          {"id": "open:sintel", "type": "movie", "name": "Sintel"},
          {"id": "open:amelie", "type": "movie", "name": "Amélie Bunnies"}
        ]}
        """)
        StubURLProtocol.stub("https://openmovies.test/catalog/channel/shorts.json", json: """
        {"metas": [{"id": "open:bunnyclip", "type": "channel", "name": "Bunny Clip"}]}
        """)
    }

    func testRemoteSearchAddonUsesSearchExtra() async throws {
        StubURLProtocol.stub("https://cinemeta.test/catalog/movie/top/search=dune.json", json: """
        {"metas": [{"id": "tt1", "type": "movie", "name": "Dune"}]}
        """)
        StubURLProtocol.stub("https://cinemeta.test/catalog/series/top/search=dune.json", json: """
        {"metas": [{"id": "tt2", "type": "series", "name": "Dune: Prophecy"}]}
        """)

        let addon = try cinemeta()
        let items = await client.search("dune", addons: [addon])

        XCTAssertEqual(items.map(\.id), ["tt1", "tt2"])
        XCTAssertFalse(StubURLProtocol.requestedURLs.contains("https://cinemeta.test/catalog/movie/top.json"))
        XCTAssertFalse(StubURLProtocol.requestedURLs.contains { $0.contains("imdbRating") })
    }

    func testStaticAddonIsFilteredLocally() async throws {
        stubOpenMovies()

        let addon = try openMovies()
        let items = await client.search("bunny", addons: [addon])

        XCTAssertEqual(items.map(\.id), ["open:bbb", "open:amelie", "open:bunnyclip"])
        XCTAssertEqual(items.first?.name, "Big Buck Bunny")
        XCTAssertFalse(StubURLProtocol.requestedURLs.contains { $0.contains("search=") })
        XCTAssertFalse(StubURLProtocol.requestedURLs.contains { $0.contains("byGenre") })
    }

    func testLocalFilterIsCaseAndDiacriticInsensitive() async throws {
        stubOpenMovies()
        let addon = try openMovies()

        let upper = await client.search("BIG BUCK", addons: [addon])
        XCTAssertEqual(upper.map(\.id), ["open:bbb"])

        let plain = await client.search("amelie", addons: [addon])
        XCTAssertEqual(plain.map(\.id), ["open:amelie"])

        let none = await client.search("zzz", addons: [addon])
        XCTAssertTrue(none.isEmpty)
    }

    func testMixedAddonsListRemoteResultsFirstAndTolerateFailures() async throws {
        stubOpenMovies()
        StubURLProtocol.stub("https://cinemeta.test/catalog/movie/top/search=bunny.json", json: """
        {"metas": [{"id": "tt3", "type": "movie", "name": "Bunny Lake Is Missing"}]}
        """)
        StubURLProtocol.stub("https://cinemeta.test/catalog/series/top/search=bunny.json", status: 500, json: "{}")
        let broken = AddonConfig(
            manifestURL: brokenURL,
            manifest: try manifest(id: "broken", name: "Broken", catalogs: #"[{"type": "movie", "id": "x"}]"#)
        )
        StubURLProtocol.stub("https://broken.test/catalog/movie/x.json", status: 503, json: "{}")
        var disabled = try openMovies()
        disabled.manifestURL = "https://disabled.test/manifest.json"
        disabled.isEnabled = false

        let addons = [try openMovies(), broken, disabled, try cinemeta()]
        let items = await client.search("bunny", addons: addons)

        XCTAssertEqual(items.map(\.id), ["tt3", "open:bbb", "open:amelie", "open:bunnyclip"])
        XCTAssertFalse(StubURLProtocol.requestedURLs.contains { $0.hasPrefix("https://disabled.test") })
    }

    func testCombinedResultsAreDedupedByIDPreferringRemote() async throws {
        StubURLProtocol.stub("https://cinemeta.test/catalog/movie/top/search=bunny.json", json: """
        {"metas": [{"id": "tt1254207", "type": "movie", "name": "Big Buck Bunny (Remote)"}]}
        """)
        StubURLProtocol.stub("https://cinemeta.test/catalog/series/top/search=bunny.json", json: #"{"metas": []}"#)
        StubURLProtocol.stub("https://openmovies.test/catalog/movie/open.json", json: """
        {"metas": [
          {"id": "tt1254207", "type": "movie", "name": "Big Buck Bunny"},
          {"id": "open:bunny2", "type": "movie", "name": "Bunny 2"},
          {"id": "open:bunny2", "type": "movie", "name": "Bunny 2 duplicate"}
        ]}
        """)
        StubURLProtocol.stub("https://openmovies.test/catalog/channel/shorts.json", json: #"{"metas": []}"#)

        let addons = [try openMovies(), try cinemeta()]
        let items = await client.search("bunny", addons: addons)

        XCTAssertEqual(items.map(\.id), ["tt1254207", "open:bunny2"])
        XCTAssertEqual(items.first?.name, "Big Buck Bunny (Remote)")
        XCTAssertEqual(items.last?.name, "Bunny 2")
    }

    func testStaticCatalogsAreCachedBetweenSearches() async throws {
        stubOpenMovies()
        let addon = try openMovies()

        _ = await client.search("bunny", addons: [addon])
        let second = await client.search("sintel", addons: [addon])

        XCTAssertEqual(second.map(\.id), ["open:sintel"])
        let fetches = StubURLProtocol.requestedURLs.filter { $0 == "https://openmovies.test/catalog/movie/open.json" }
        XCTAssertEqual(fetches.count, 1)
    }

    func testFailedStaticFetchIsNotCached() async throws {
        let addon = try openMovies()
        StubURLProtocol.stub("https://openmovies.test/catalog/movie/open.json", status: 503, json: "{}")

        let first = await client.search("bunny", addons: [addon])
        XCTAssertTrue(first.isEmpty)

        stubOpenMovies()
        let second = await client.search("bunny", addons: [addon])
        XCTAssertEqual(second.map(\.id), ["open:bbb", "open:amelie", "open:bunnyclip"])
    }

    func testStaticCatalogCacheExpires() {
        let cache = StaticCatalogCache(lifetime: 60)
        let start = Date(timeIntervalSince1970: 1_000)
        let item = CatalogItem(id: "a", type: "movie", name: "A")
        cache.store([item], for: "key", now: start)

        XCTAssertEqual(cache.items(for: "key", now: start.addingTimeInterval(30))?.map(\.id), ["a"])
        XCTAssertNil(cache.items(for: "key", now: start.addingTimeInterval(61)))
    }
}
