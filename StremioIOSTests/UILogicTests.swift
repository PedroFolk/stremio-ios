import XCTest
@testable import StremioIOS

@MainActor
final class UILogicTests: XCTestCase {
    func testBannerTextWhenProtected() {
        XCTAssertTrue(PrivacySettings.default.isPrivacySafe)
        XCTAssertEqual(PrivacySettings.default.bannerText, "Protected · HTTPS-only · Zero-P2P")
    }

    func testBannerTextDescribesWhatIsOff() {
        let p2pOff = PrivacySettings(blockP2P: false)
        XCTAssertFalse(p2pOff.isPrivacySafe)
        XCTAssertEqual(p2pOff.bannerText, "Reduced protection · Zero-P2P off")

        let bothOff = PrivacySettings(enforceHTTPS: false, blockP2P: false)
        XCTAssertEqual(bothOff.bannerText, "Reduced protection · HTTPS-only off · Zero-P2P off")
    }

    func testInterleaveAlternatesAndDedupes() {
        let a = CatalogItem(id: "a", type: "movie", name: "A")
        let b = CatalogItem(id: "b", type: "movie", name: "B")
        let x = CatalogItem(id: "x", type: "series", name: "X")
        let merged = AppModel.interleave([a, b], [x, a])
        XCTAssertEqual(merged.map(\.id), ["a", "x", "b"])
    }

    func testDefaultEpisodePrefersProgressThenFirstRegularSeason() {
        let meta = SampleCatalog.meta(for: SampleCatalog.severance)
        let progress = SampleCatalog.seedProgress(now: Date()).first { $0.id == SampleCatalog.severance.id }
        XCTAssertEqual(AppModel.defaultEpisode(in: meta, progress: progress)?.id, "tt11280740:2:4")
        XCTAssertEqual(AppModel.defaultEpisode(in: meta, progress: nil)?.id, "tt11280740:1:1")
    }

    func testSampleStreamsRankWithPrivacyFilters() {
        let streams = SampleCatalog.streams(for: SampleCatalog.dune.id)
        let result = SmartPlayEngine.rank(streams, rules: .default, privacy: .default)
        XCTAssertNotNil(result.best)
        XCTAssertFalse(result.ranked.contains { $0.stream.isP2P })
        XCTAssertEqual(result.ranked.count, streams.count - 1)
    }

    func testUITestingEnvironmentSeedsDeterministicHome() async {
        let model = AppModel(environment: .uiTesting())
        await model.reloadHome()
        XCTAssertEqual(model.hero?.id, SampleCatalog.severance.id)
        XCTAssertGreaterThanOrEqual(model.upNext.count, 2)
        XCTAssertFalse(model.upNext.contains { $0.id == SampleCatalog.severance.id })
        XCTAssertEqual(model.trending.map(\.id), SampleCatalog.trending.map(\.id))
        XCTAssertTrue(model.libraryItems.isEmpty)
        XCTAssertTrue(model.settings.privacySettings.isPrivacySafe)
    }
}
