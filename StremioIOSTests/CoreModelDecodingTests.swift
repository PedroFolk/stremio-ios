import XCTest
@testable import StremioIOS

final class CoreModelDecodingTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    func testCatalogItemDecodesCinemetaPreview() throws {
        let json = """
        {
          "id": "tt15239678",
          "imdb_id": "tt15239678",
          "type": "movie",
          "name": "Dune: Part Two",
          "poster": "https://images.metahub.space/poster/medium/tt15239678/img",
          "background": "https://images.metahub.space/background/medium/tt15239678/img",
          "posterShape": "poster",
          "releaseInfo": "2024",
          "imdbRating": "8.5",
          "genres": ["Action", "Adventure", "Drama"],
          "description": "Paul Atreides unites with the Fremen.",
          "popularities": {"moviedb": 1200.5},
          "unknownField": [1, 2, 3]
        }
        """
        let item = try decode(CatalogItem.self, json)
        XCTAssertEqual(item.id, "tt15239678")
        XCTAssertEqual(item.type, "movie")
        XCTAssertEqual(item.name, "Dune: Part Two")
        XCTAssertEqual(item.year, 2024)
        XCTAssertEqual(item.imdbRating, "8.5")
        XCTAssertEqual(item.genres, ["Action", "Adventure", "Drama"])
        XCTAssertEqual(item.posterShape, "poster")
        XCTAssertNotNil(item.posterURL)
        XCTAssertFalse(item.isSeries)
    }

    func testCatalogItemToleratesMissingAndOddFields() throws {
        let json = """
        {"id": "tt0903747", "type": "series", "name": "Breaking Bad", "releaseInfo": "2008–2013", "imdbRating": 9.5, "genre": "Drama", "poster": ""}
        """
        let item = try decode(CatalogItem.self, json)
        XCTAssertEqual(item.year, 2008)
        XCTAssertEqual(item.imdbRating, "9.5")
        XCTAssertEqual(item.genres, ["Drama"])
        XCTAssertNil(item.posterURL)
        XCTAssertNil(item.background)
        XCTAssertNil(item.description)
        XCTAssertTrue(item.isSeries)
    }

    func testCatalogItemOnlyIdIsRequired() throws {
        let item = try decode(CatalogItem.self, #"{"id": "x1"}"#)
        XCTAssertEqual(item.id, "x1")
        XCTAssertEqual(item.name, "")
        XCTAssertThrowsError(try decode(CatalogItem.self, #"{"name": "No id"}"#))
    }

    func testLossyArraySkipsBrokenItems() throws {
        let json = """
        {"metas": [{"id": "a", "type": "movie", "name": "A"}, {"name": "broken"}, 42, {"id": "b", "type": "movie", "name": "B"}]}
        """
        struct Response: Decodable {
            let metas: [CatalogItem]
            enum CodingKeys: String, CodingKey { case metas }
            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                metas = container.lossyArray(CatalogItem.self, forKey: .metas) ?? []
            }
        }
        let response = try decode(Response.self, json)
        XCTAssertEqual(response.metas.map(\.id), ["a", "b"])
    }

    func testMetaDetailSeriesWithEpisodes() throws {
        let json = """
        {
          "meta": {
            "id": "tt11280740",
            "type": "series",
            "name": "Severance",
            "releaseInfo": "2022–",
            "runtime": "55 min",
            "cast": ["Adam Scott", "Britt Lower"],
            "director": "Ben Stiller",
            "genres": ["Drama", "Mystery"],
            "links": [{"name": "Drama", "category": "Genres", "url": "stremio:///discover/x"}, {"bad": true}],
            "videos": [
              {"id": "tt11280740:2:4", "name": "Woe's Hollow", "season": 2, "episode": 4, "thumbnail": "https://example.com/t.jpg", "released": "2025-02-07T05:00:00.000Z", "overview": "The team goes outdoors."},
              {"id": "tt11280740:1:1", "title": "Good News About Hell", "season": 1, "number": 1, "released": "2022-02-18T00:00:00Z", "description": "Mark leads a team."},
              {"id": "tt11280740:0:1", "season": 0, "episode": 1}
            ]
          }
        }
        """
        struct Response: Decodable { let meta: MetaDetail }
        let meta = try decode(Response.self, json).meta
        XCTAssertTrue(meta.isSeries)
        XCTAssertEqual(meta.year, 2022)
        XCTAssertEqual(meta.runtime, "55 min")
        XCTAssertEqual(meta.cast, ["Adam Scott", "Britt Lower"])
        XCTAssertEqual(meta.director, ["Ben Stiller"])
        XCTAssertEqual(meta.links?.count, 2)
        XCTAssertEqual(meta.links?.first?.category, "Genres")
        XCTAssertEqual(meta.videos.count, 3)
        XCTAssertEqual(meta.seasons, [0, 1, 2])

        let woe = try XCTUnwrap(meta.videos.first { $0.id == "tt11280740:2:4" })
        XCTAssertEqual(woe.title, "Woe's Hollow")
        XCTAssertEqual(woe.season, 2)
        XCTAssertEqual(woe.episode, 4)
        XCTAssertEqual(woe.overview, "The team goes outdoors.")
        XCTAssertNotNil(woe.releasedDate)
        XCTAssertNotNil(woe.thumbnailURL)

        let pilot = try XCTUnwrap(meta.episodes(inSeason: 1).first)
        XCTAssertEqual(pilot.title, "Good News About Hell")
        XCTAssertEqual(pilot.episode, 1)
        XCTAssertEqual(pilot.overview, "Mark leads a team.")
        XCTAssertNotNil(pilot.releasedDate)

        let special = try XCTUnwrap(meta.episodes(inSeason: 0).first)
        XCTAssertTrue(special.isSpecial)
        XCTAssertNil(special.title)
        XCTAssertEqual(special.displayTitle, "Episode 1")
    }

    func testMetaDetailMovieWithoutVideos() throws {
        let json = """
        {"id": "tt15239678", "type": "movie", "name": "Dune: Part Two", "runtime": "166 min", "cast": null, "videos": null}
        """
        let meta = try decode(MetaDetail.self, json)
        XCTAssertEqual(meta.videos, [])
        XCTAssertNil(meta.cast)
        XCTAssertEqual(meta.catalogItem.id, "tt15239678")
    }

    func testMetaDetailRoundTrip() throws {
        let item = CatalogItem(id: "tt1", type: "series", name: "Show", releaseInfo: "2020")
        let meta = MetaDetail(item: item, runtime: "40 min", videos: [Episode(id: "tt1:1:1", title: "Pilot", season: 1, episode: 1)])
        let data = try JSONEncoder().encode(meta)
        let decoded = try JSONDecoder().decode(MetaDetail.self, from: data)
        XCTAssertEqual(decoded, meta)
    }

    func testStreamWithOnlyInfoHash() throws {
        let json = """
        {"name": "Torrentio\\n4k", "title": "Dune.Part.Two.2024.2160p.WEB-DL.DV.mkv\\n👤 120 💾 24.6 GB", "infoHash": "0123456789abcdef0123456789abcdef01234567", "fileIdx": 2, "sources": ["tracker:udp://tracker.example.org:80"]}
        """
        let stream = try decode(StreamSource.self, json)
        XCTAssertTrue(stream.isP2P)
        XCTAssertFalse(stream.isDirectURL)
        XCTAssertFalse(stream.isHTTPS)
        XCTAssertNil(stream.url)
        XCTAssertEqual(stream.fileIdx, 2)
        XCTAssertEqual(stream.id, "0123456789abcdef0123456789abcdef01234567:2")
        XCTAssertNil(stream.addonName)
    }

    func testStreamWithHTTPSURLAndBehaviorHints() throws {
        let json = """
        {
          "name": "[RD+] Torrentio\\n4k DV",
          "title": "Dune.Part.Two.2024.2160p.REMUX.mkv",
          "url": "https://real-debrid.example.com/d/ABC/Dune.mkv",
          "behaviorHints": {
            "bingeGroup": "torrentio|4k|dv",
            "filename": "Dune.Part.Two.2024.2160p.REMUX.mkv",
            "videoSize": 26414321664,
            "notWebReady": true,
            "proxyHeaders": {"request": {"Referer": "https://example.com"}}
          }
        }
        """
        let stream = try decode(StreamSource.self, json)
        XCTAssertTrue(stream.isDirectURL)
        XCTAssertTrue(stream.isHTTPS)
        XCTAssertFalse(stream.isP2P)
        XCTAssertEqual(stream.id, "https://real-debrid.example.com/d/ABC/Dune.mkv")
        XCTAssertEqual(stream.behaviorHints?.bingeGroup, "torrentio|4k|dv")
        XCTAssertEqual(stream.behaviorHints?.videoSize, 26_414_321_664)
        XCTAssertEqual(stream.behaviorHints?.notWebReady, true)
        XCTAssertEqual(stream.behaviorHints?.proxyHeaders?.request?["Referer"], "https://example.com")
    }

    func testStreamWithHTTPURLAndMagnet() throws {
        let http = try decode(StreamSource.self, #"{"url": "http://example.com/video.mp4", "name": "Plain"}"#)
        XCTAssertTrue(http.isDirectURL)
        XCTAssertFalse(http.isHTTPS)
        XCTAssertFalse(http.isP2P)

        let magnet = try decode(StreamSource.self, #"{"url": "magnet:?xt=urn:btih:0123456789abcdef"}"#)
        XCTAssertTrue(magnet.isP2P)
        XCTAssertFalse(magnet.isDirectURL)
    }

    func testStreamWithMissingOptionalFields() throws {
        let stream = try decode(StreamSource.self, #"{"ytId": "dQw4w9WgXcQ", "behaviorHints": "garbage", "fileIdx": "3"}"#)
        XCTAssertEqual(stream.ytId, "dQw4w9WgXcQ")
        XCTAssertNil(stream.behaviorHints)
        XCTAssertEqual(stream.fileIdx, 3)
        XCTAssertEqual(stream.id, "dQw4w9WgXcQ")
        XCTAssertFalse(stream.isP2P)
        XCTAssertFalse(stream.isDirectURL)

        let empty = try decode(StreamSource.self, "{}")
        XCTAssertEqual(empty.id, "")
    }

    func testStreamAddonNameRoundTrip() throws {
        var stream = StreamSource(url: "https://example.com/a.mkv", name: "A")
        stream.addonName = "Torrentio"
        let decoded = try JSONDecoder().decode(StreamSource.self, from: JSONEncoder().encode(stream))
        XCTAssertEqual(decoded, stream)
        XCTAssertEqual(decoded.addonName, "Torrentio")
    }

    func testManifestDecodesCinemeta() throws {
        let json = """
        {
          "id": "com.linvo.cinemeta",
          "version": "3.0.13",
          "name": "Cinemeta",
          "description": "The official add-on for movie and series catalogs",
          "resources": ["catalog", "meta", "addon_catalog"],
          "types": ["movie", "series"],
          "idPrefixes": ["tt"],
          "catalogs": [
            {"type": "movie", "id": "top", "name": "Popular", "extra": [{"name": "genre", "options": ["Action", "Drama"]}, {"name": "search"}, {"name": "skip"}]},
            {"type": "series", "id": "top", "name": "Popular", "extraSupported": ["search", "genre"]},
            {"type": "movie", "id": "year", "extra": [{"name": "genre", "isRequired": true, "options": ["2024"]}]}
          ],
          "behaviorHints": {"newEpisodeNotifications": true}
        }
        """
        let manifest = try decode(AddonManifest.self, json)
        XCTAssertEqual(manifest.id, "com.linvo.cinemeta")
        XCTAssertEqual(manifest.version, "3.0.13")
        XCTAssertEqual(manifest.resources.map(\.name), ["catalog", "meta", "addon_catalog"])
        XCTAssertEqual(manifest.catalogs.count, 3)
        XCTAssertTrue(manifest.supportsSearch)
        XCTAssertTrue(manifest.catalogs[1].supportsSearch)
        XCTAssertFalse(manifest.catalogs[0].requiresExtra)
        XCTAssertTrue(manifest.catalogs[2].requiresExtra)
        XCTAssertEqual(manifest.catalogs[0].extra.first?.options, ["Action", "Drama"])
        XCTAssertTrue(manifest.supports(resource: "meta", type: "movie", id: "tt123"))
        XCTAssertFalse(manifest.supports(resource: "meta", type: "movie", id: "kitsu:1"))
        XCTAssertFalse(manifest.supports(resource: "meta", type: "channel"))
        XCTAssertFalse(manifest.supports(resource: "stream", type: "movie", id: "tt123"))
        XCTAssertTrue(manifest.supports(resource: "catalog", type: "series"))
    }

    func testManifestDecodesObjectResources() throws {
        let json = """
        {
          "id": "org.example.streams",
          "version": "1.0.0",
          "name": "Example Streams",
          "resources": [{"name": "stream", "types": ["movie", "series"], "idPrefixes": ["tt", "kitsu"]}, "subtitles"],
          "types": ["movie", "series", "anime"],
          "catalogs": []
        }
        """
        let manifest = try decode(AddonManifest.self, json)
        XCTAssertFalse(manifest.supportsSearch)
        XCTAssertTrue(manifest.supports(resource: "stream", type: "series", id: "tt0903747:1:1"))
        XCTAssertTrue(manifest.supports(resource: "stream", type: "movie", id: "kitsu:123"))
        XCTAssertFalse(manifest.supports(resource: "stream", type: "anime", id: "tt1"))
        XCTAssertFalse(manifest.supports(resource: "stream", type: "movie", id: "yt:abc"))
        XCTAssertTrue(manifest.supports(resource: "subtitles", type: "anime", id: "anything"))

        let roundTrip = try JSONDecoder().decode(AddonManifest.self, from: JSONEncoder().encode(manifest))
        XCTAssertEqual(roundTrip, manifest)
    }

    func testAddonConfigRoundTrip() throws {
        let manifest = AddonManifest(id: "a", name: "Cinemeta")
        let config = AddonConfig(manifestURL: "https://v3-cinemeta.strem.io/manifest.json", manifest: manifest)
        XCTAssertEqual(config.id, config.manifestURL)
        XCTAssertTrue(config.isEnabled)
        XCTAssertEqual(config.name, "Cinemeta")
        let decoded = try JSONDecoder().decode(AddonConfig.self, from: JSONEncoder().encode(config))
        XCTAssertEqual(decoded, config)
        let legacy = try decode(AddonConfig.self, #"{"manifestURL": "https://x.example/manifest.json"}"#)
        XCTAssertTrue(legacy.isEnabled)
        XCTAssertNil(legacy.manifest)
    }

    func testSmartPlayRulesDefaultsAndDecoding() throws {
        let rules = SmartPlayRules()
        XCTAssertEqual(rules.preset, .balanced)
        XCTAssertEqual(rules.preferredLanguages, ["pt-BR", "en"])
        XCTAssertNil(rules.maxSizeGB)
        let decoded = try decode(SmartPlayRules.self, #"{"preset": "maxQuality", "maxSizeGB": 40}"#)
        XCTAssertEqual(decoded.preset, .maxQuality)
        XCTAssertEqual(decoded.preferredLanguages, ["pt-BR", "en"])
        XCTAssertEqual(decoded.maxSizeGB, 40)
        let unknown = try decode(SmartPlayRules.self, #"{"preset": "turbo"}"#)
        XCTAssertEqual(unknown.preset, .balanced)
    }

    func testPrivacySettingsDefaults() throws {
        let settings = PrivacySettings()
        XCTAssertTrue(settings.enforceHTTPS)
        XCTAssertTrue(settings.blockP2P)
        XCTAssertTrue(settings.ephemeralSession)
        XCTAssertFalse(settings.faceIDLock)
        XCTAssertFalse(settings.proxyEnabled)
        XCTAssertFalse(settings.isProxyActive)
        XCTAssertTrue(settings.isFullyProtected)
        let decoded = try decode(PrivacySettings.self, "{}")
        XCTAssertEqual(decoded, settings)
    }

    func testWatchProgressFractionAndFinished() {
        var progress = WatchProgress(id: "tt1", type: "movie", name: "Movie", positionSeconds: 600, durationSeconds: 6000)
        XCTAssertEqual(progress.fraction, 0.1, accuracy: 0.0001)
        XCTAssertFalse(progress.isFinished)
        progress.positionSeconds = 5600
        XCTAssertTrue(progress.isFinished)
        progress.positionSeconds = 9000
        XCTAssertEqual(progress.fraction, 1)
        progress.positionSeconds = -10
        XCTAssertEqual(progress.fraction, 0)
        progress.durationSeconds = 0
        XCTAssertEqual(progress.fraction, 0)
        XCTAssertFalse(progress.isFinished)
    }
}
