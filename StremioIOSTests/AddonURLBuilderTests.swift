import XCTest
@testable import StremioIOS

final class AddonURLBuilderTests: XCTestCase {
    func testNormalizesStremioScheme() {
        XCTAssertEqual(
            AddonURLBuilder.normalizeManifestURL("stremio://torrentio.strem.fun/qualityfilter=480p/manifest.json")?.absoluteString,
            "https://torrentio.strem.fun/qualityfilter=480p/manifest.json"
        )
        XCTAssertEqual(
            AddonURLBuilder.normalizeManifestURL("STREMIO://example.com/addon")?.absoluteString,
            "https://example.com/addon/manifest.json"
        )
    }

    func testAppendsManifestToBaseURL() {
        XCTAssertEqual(
            AddonURLBuilder.normalizeManifestURL("https://v3-cinemeta.strem.io/")?.absoluteString,
            "https://v3-cinemeta.strem.io/manifest.json"
        )
        XCTAssertEqual(
            AddonURLBuilder.normalizeManifestURL("https://v3-cinemeta.strem.io")?.absoluteString,
            "https://v3-cinemeta.strem.io/manifest.json"
        )
        XCTAssertEqual(
            AddonURLBuilder.normalizeManifestURL("  https://v3-cinemeta.strem.io/manifest.json \n")?.absoluteString,
            "https://v3-cinemeta.strem.io/manifest.json"
        )
        XCTAssertEqual(
            AddonURLBuilder.normalizeManifestURL("example.com/config")?.absoluteString,
            "https://example.com/config/manifest.json"
        )
    }

    func testRejectsEmptyOrHostlessInput() {
        XCTAssertNil(AddonURLBuilder.normalizeManifestURL(""))
        XCTAssertNil(AddonURLBuilder.normalizeManifestURL("   "))
        XCTAssertNil(AddonURLBuilder.normalizeManifestURL("https://"))
    }

    func testBaseURLStripsManifest() throws {
        let url = try XCTUnwrap(URL(string: "https://torrentio.strem.fun/providers=yts/manifest.json"))
        XCTAssertEqual(AddonURLBuilder.baseURL(forManifest: url), "https://torrentio.strem.fun/providers=yts")
    }

    func testCatalogURLWithoutExtra() {
        let url = AddonURLBuilder.resourceURL(base: "https://v3-cinemeta.strem.io", resource: "catalog", type: "movie", id: "top")
        XCTAssertEqual(url?.absoluteString, "https://v3-cinemeta.strem.io/catalog/movie/top.json")
    }

    func testCatalogURLEncodesSearchExtra() {
        let url = AddonURLBuilder.resourceURL(
            base: "https://v3-cinemeta.strem.io",
            resource: "catalog",
            type: "movie",
            id: "top",
            extra: [.search("dune part two & more/1=2")]
        )
        XCTAssertEqual(
            url?.absoluteString,
            "https://v3-cinemeta.strem.io/catalog/movie/top/search=dune%20part%20two%20%26%20more%2F1%3D2.json"
        )
    }

    func testCatalogURLEncodesUnicodeSearch() {
        let url = AddonURLBuilder.resourceURL(
            base: "https://v3-cinemeta.strem.io",
            resource: "catalog",
            type: "series",
            id: "top",
            extra: [.search("Shōgun")]
        )
        XCTAssertEqual(url?.absoluteString, "https://v3-cinemeta.strem.io/catalog/series/top/search=Sh%C5%8Dgun.json")
    }

    func testCatalogURLJoinsMultipleExtrasInOrder() {
        let url = AddonURLBuilder.resourceURL(
            base: "https://v3-cinemeta.strem.io",
            resource: "catalog",
            type: "movie",
            id: "top",
            extra: [.genre("Sci-Fi & Fantasy"), .skip(100)]
        )
        XCTAssertEqual(
            url?.absoluteString,
            "https://v3-cinemeta.strem.io/catalog/movie/top/genre=Sci-Fi%20%26%20Fantasy&skip=100.json"
        )
    }

    func testMetaAndStreamURLs() {
        XCTAssertEqual(
            AddonURLBuilder.resourceURL(base: "https://v3-cinemeta.strem.io", resource: "meta", type: "series", id: "tt0903747")?.absoluteString,
            "https://v3-cinemeta.strem.io/meta/series/tt0903747.json"
        )
        XCTAssertEqual(
            AddonURLBuilder.resourceURL(base: "https://torrentio.strem.fun/abc", resource: "stream", type: "series", id: "tt0903747:1:2")?.absoluteString,
            "https://torrentio.strem.fun/abc/stream/series/tt0903747:1:2.json"
        )
    }

    func testClientManifestURLAppliesPrivacyPolicy() {
        let strict = StremioAddonClient(
            session: URLSession(configuration: .ephemeral),
            validator: PrivacyURLValidator(settings: PrivacySettings(enforceHTTPS: true))
        )
        XCTAssertThrowsError(try strict.manifestURL(from: "http://192.168.1.10:7000/manifest.json")) { error in
            XCTAssertEqual(error as? PrivacyError, .insecureScheme)
        }
        XCTAssertThrowsError(try strict.manifestURL(from: "")) { error in
            XCTAssertEqual(error as? AddonClientError, .invalidURL)
        }
        XCTAssertEqual(
            try strict.manifestURL(from: "stremio://v3-cinemeta.strem.io/manifest.json").absoluteString,
            StremioAddonClient.defaultAddonURL
        )

        let relaxed = StremioAddonClient(
            session: URLSession(configuration: .ephemeral),
            validator: PrivacyURLValidator(settings: PrivacySettings(enforceHTTPS: false))
        )
        XCTAssertEqual(
            try relaxed.manifestURL(from: "http://192.168.1.10:7000").absoluteString,
            "http://192.168.1.10:7000/manifest.json"
        )
    }

    func testDefaultAddonIsCinemeta() {
        XCTAssertEqual(StremioAddonClient.defaultAddonURL, "https://v3-cinemeta.strem.io/manifest.json")
        XCTAssertEqual(StremioAddonClient.defaultAddon.manifestURL, StremioAddonClient.defaultAddonURL)
        XCTAssertTrue(StremioAddonClient.defaultAddon.isEnabled)
    }
}
