import XCTest
@testable import StremioIOS

final class ExploreFilterTests: XCTestCase {
    private let items: [CatalogItem] = [
        CatalogItem(id: "a", type: "movie", name: "Alpha", year: 2024, imdbRating: "8.6", genres: ["Sci-Fi", "Adventure"]),
        CatalogItem(id: "b", type: "series", name: "Bravo", year: 2022, imdbRating: "8.7", genres: ["Thriller", "Drama"]),
        CatalogItem(id: "c", type: "movie", name: "Charlie", year: 2015, imdbRating: "7.2", genres: ["action"]),
        CatalogItem(id: "d", type: "series", name: "Delta", year: 1999, imdbRating: "not rated", genres: ["Drama"]),
        CatalogItem(id: "e", type: "movie", name: "Echo", imdbRating: nil, genres: nil),
        CatalogItem(id: "f", type: "Series", name: "Foxtrot", year: 2025, imdbRating: " 8,0 ", genres: ["Comedy"])
    ]

    private func ids(_ filter: ExploreFilter) -> [String] {
        ExploreFilterEngine.apply(filter, to: items).map(\.id)
    }

    func testDefaultFilterKeepsEverythingInOrder() {
        XCTAssertEqual(ids(ExploreFilter()), ["a", "b", "c", "d", "e", "f"])
    }

    func testTypeFilter() {
        XCTAssertEqual(ids(ExploreFilter(mediaType: .movie)), ["a", "c", "e"])
        XCTAssertEqual(ids(ExploreFilter(mediaType: .series)), ["b", "d", "f"])
    }

    func testGenreFilterIsCaseInsensitive() {
        XCTAssertEqual(ids(ExploreFilter(genre: "Drama")), ["b", "d"])
        XCTAssertEqual(ids(ExploreFilter(genre: "Action")), ["c"])
        XCTAssertEqual(ids(ExploreFilter(genre: "sci-fi")), ["a"])
        XCTAssertEqual(ids(ExploreFilter(genre: "Animation")), [])
    }

    func testReleaseWindowsExcludeUnknownYears() {
        XCTAssertEqual(ids(ExploreFilter(releaseWindow: .recent)), ["a", "f"])
        XCTAssertEqual(ids(ExploreFilter(releaseWindow: .twenties)), ["a", "b", "f"])
        XCTAssertEqual(ids(ExploreFilter(releaseWindow: .tens)), ["c"])
        XCTAssertEqual(ids(ExploreFilter(releaseWindow: .classic)), ["d"])
        XCTAssertTrue(ExploreReleaseWindow.any.contains(year: nil))
        XCTAssertFalse(ExploreReleaseWindow.classic.contains(year: nil))
        XCTAssertTrue(ExploreReleaseWindow.tens.contains(year: 2010))
        XCTAssertTrue(ExploreReleaseWindow.tens.contains(year: 2019))
        XCTAssertFalse(ExploreReleaseWindow.tens.contains(year: 2020))
        XCTAssertFalse(ExploreReleaseWindow.classic.contains(year: 2010))
    }

    func testMinimumRatingExcludesMissingAndUnparsableRatings() {
        XCTAssertEqual(ids(ExploreFilter(minimumRating: .seven)), ["a", "b", "c", "f"])
        XCTAssertEqual(ids(ExploreFilter(minimumRating: .eight)), ["a", "b", "f"])
        XCTAssertEqual(ids(ExploreFilter(minimumRating: .eightAndHalf)), ["a", "b"])
    }

    func testRatingParsing() {
        func rating(_ raw: String?) -> Double? {
            ExploreFilterEngine.rating(of: CatalogItem(id: "x", type: "movie", name: "X", imdbRating: raw))
        }
        XCTAssertEqual(rating("7.5"), 7.5)
        XCTAssertEqual(rating(" 8,0 "), 8.0)
        XCTAssertNil(rating(nil))
        XCTAssertNil(rating(""))
        XCTAssertNil(rating("N/A"))
        XCTAssertNil(rating("nan"))
    }

    func testSortTopRatedPutsMissingLastAndIsStable() {
        let extra = items + [CatalogItem(id: "g", type: "movie", name: "Golf", imdbRating: "8.7")]
        let sorted = ExploreFilterEngine.sorted(extra, by: .topRated).map(\.id)
        XCTAssertEqual(sorted, ["b", "g", "a", "f", "c", "d", "e"])
    }

    func testSortNewestPutsUnknownYearLastAndIsStable() {
        let extra = items + [CatalogItem(id: "g", type: "movie", name: "Golf", year: 2024)]
        let sorted = ExploreFilterEngine.sorted(extra, by: .newest).map(\.id)
        XCTAssertEqual(sorted, ["f", "a", "g", "b", "c", "d", "e"])
    }

    func testTrendingKeepsCatalogOrder() {
        let reversed = Array(items.reversed())
        XCTAssertEqual(ExploreFilterEngine.sorted(reversed, by: .trending).map(\.id), reversed.map(\.id))
    }

    func testCombinedFilters() {
        let filter = ExploreFilter(
            mediaType: .series,
            genre: "drama",
            releaseWindow: .twenties,
            minimumRating: .eight,
            sort: .newest
        )
        XCTAssertEqual(ids(filter), ["b"])

        let movies = ExploreFilter(mediaType: .movie, minimumRating: .seven, sort: .topRated)
        XCTAssertEqual(ids(movies), ["a", "c"])
    }

    func testFourKToggleCountsButDoesNotFilter() {
        let filter = ExploreFilter(only4K: true)
        XCTAssertEqual(filter.activeFilterCount, 1)
        XCTAssertEqual(ids(filter), ids(ExploreFilter()))
    }

    func testActiveFilterCount() {
        XCTAssertEqual(ExploreFilter().activeFilterCount, 0)
        XCTAssertFalse(ExploreFilter().hasActiveSelection)

        let typeAndGenre = ExploreFilter(mediaType: .movie, genre: "Drama")
        XCTAssertEqual(typeAndGenre.activeFilterCount, 0)
        XCTAssertTrue(typeAndGenre.hasActiveSelection)

        var all = ExploreFilter(releaseWindow: .tens, minimumRating: .eight, only4K: true, sort: .topRated)
        XCTAssertEqual(all.activeFilterCount, 4)
        XCTAssertTrue(all.hasActiveSelection)

        all.reset()
        XCTAssertEqual(all, ExploreFilter())
    }

    func testGenresListAppendsDiscoveredGenresOnce() {
        let genres = ExploreFilterEngine.genres(in: items + [
            CatalogItem(id: "h", type: "movie", name: "Hotel", genres: ["Mystery", "mystery", "DRAMA", " "])
        ])
        XCTAssertEqual(genres.first, "All")
        XCTAssertEqual(Array(genres.prefix(10)), ["All"] + ExploreFilterEngine.featuredGenres)
        XCTAssertEqual(Array(genres.dropFirst(10)), ["Mystery"])

        let withSelected = ExploreFilterEngine.genres(in: [], selected: "Western")
        XCTAssertEqual(withSelected.last, "Western")
        XCTAssertTrue(ExploreFilterEngine.isSameGenre("sci-fi", "Sci-Fi"))
    }

    func testTextMatchingCoversNameAndGenre() {
        let alpha = items[0]
        XCTAssertTrue(ExploreFilterEngine.matchesText(alpha, query: "alp"))
        XCTAssertTrue(ExploreFilterEngine.matchesText(alpha, query: "adventure"))
        XCTAssertTrue(ExploreFilterEngine.matchesText(alpha, query: "  "))
        XCTAssertFalse(ExploreFilterEngine.matchesText(alpha, query: "zulu"))
    }

    func testSearchSourceMergesRemoteThenLocalMatches() {
        let remote = [
            CatalogItem(id: "r", type: "movie", name: "Remote Drama"),
            items[1]
        ]
        let merged = ExploreFilterEngine.searchSource(query: "drama", remote: remote, local: items)
        XCTAssertEqual(merged.map(\.id), ["r", "b", "d"])
        XCTAssertEqual(ExploreFilterEngine.searchSource(query: " ", remote: remote, local: items).map(\.id), items.map(\.id))
    }

    func testSampleCatalogSearchSurfacesSeverance() {
        let merged = ExploreFilterEngine.searchSource(
            query: "Sev",
            remote: SampleCatalog.search("Sev"),
            local: SampleCatalog.trending
        )
        XCTAssertEqual(merged.map(\.id), [SampleCatalog.severance.id])
    }
}
