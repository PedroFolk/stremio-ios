import XCTest
@testable import StremioIOS

final class CorePersistenceTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("core-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func progress(_ id: String, position: Double = 100, duration: Double = 1000, at seconds: TimeInterval) -> WatchProgress {
        WatchProgress(
            id: id,
            type: "movie",
            name: id,
            positionSeconds: position,
            durationSeconds: duration,
            updatedAt: Date(timeIntervalSince1970: seconds)
        )
    }

    func testUpsertAndSort() {
        let store = ContinueWatchingStore(directory: directory)
        store.upsert(progress("a", at: 100))
        store.upsert(progress("b", at: 300))
        store.upsert(progress("c", at: 200))
        XCTAssertEqual(store.all().map(\.id), ["b", "c", "a"])

        store.upsert(progress("a", position: 500, at: 400))
        XCTAssertEqual(store.all().map(\.id), ["a", "b", "c"])
        XCTAssertEqual(store.all().count, 3)
        XCTAssertEqual(store.progress(for: "a")?.positionSeconds, 500)
        XCTAssertNil(store.progress(for: "zzz"))
    }

    func testRemove() {
        let store = ContinueWatchingStore(directory: directory)
        store.upsert(progress("a", at: 100))
        store.upsert(progress("b", at: 200))
        store.remove(id: "a")
        XCTAssertNil(store.progress(for: "a"))
        XCTAssertEqual(store.all().map(\.id), ["b"])
        store.remove(id: "missing")
        XCTAssertEqual(store.all().count, 1)
    }

    func testPersistenceAcrossInstances() {
        var series = progress("tt11280740", position: 1200, duration: 3300, at: 1_700_000_000.123)
        series.type = "series"
        series.videoId = "tt11280740:2:4"
        series.season = 2
        series.episode = 4
        let first = ContinueWatchingStore(directory: directory)
        first.upsert(series)
        first.upsert(progress("tt15239678", at: 1_600_000_000))
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent("continue-watching.json").path))

        let second = ContinueWatchingStore(directory: directory)
        XCTAssertEqual(second.all().map(\.id), ["tt11280740", "tt15239678"])
        XCTAssertEqual(second.progress(for: "tt11280740"), series)

        second.remove(id: "tt15239678")
        let third = ContinueWatchingStore(directory: directory)
        XCTAssertEqual(third.all().map(\.id), ["tt11280740"])
    }

    func testFinishedItemsKeptButExcludedFromUpNext() {
        let store = ContinueWatchingStore(directory: directory)
        store.upsert(progress("hero", at: 500))
        store.upsert(progress("second", at: 400))
        store.upsert(progress("finished", position: 950, duration: 1000, at: 450))
        store.upsert(progress("third", at: 300))

        XCTAssertEqual(store.all().count, 4)
        XCTAssertTrue(store.progress(for: "finished")?.isFinished ?? false)
        XCTAssertEqual(store.active().map(\.id), ["hero", "second", "third"])
        XCTAssertEqual(store.hero()?.id, "hero")
        XCTAssertEqual(store.upNext(excludingHero: "hero").map(\.id), ["second", "third"])
        XCTAssertEqual(store.upNext(excludingHero: nil).map(\.id), ["hero", "second", "third"])
    }

    func testCorruptFileStartsEmpty() throws {
        try Data("not json".utf8).write(to: directory.appendingPathComponent("continue-watching.json"))
        let store = ContinueWatchingStore(directory: directory)
        XCTAssertTrue(store.all().isEmpty)
    }

    func testLibraryStore() {
        let dune = CatalogItem(id: "tt15239678", type: "movie", name: "Dune: Part Two")
        let shogun = CatalogItem(id: "tt2788316", type: "series", name: "Shōgun")
        let store = LibraryStore(directory: directory)
        XCTAssertTrue(store.all().isEmpty)
        store.add(dune)
        store.add(shogun)
        store.add(dune)
        XCTAssertEqual(store.all().map(\.id), ["tt15239678", "tt2788316"])
        XCTAssertTrue(store.contains(id: "tt2788316"))

        let reloaded = LibraryStore(directory: directory)
        XCTAssertEqual(reloaded.all(), [dune, shogun])
        reloaded.remove(id: "tt15239678")
        XCTAssertFalse(reloaded.contains(id: "tt15239678"))
        XCTAssertFalse(reloaded.toggle(shogun))
        XCTAssertTrue(reloaded.toggle(shogun))
        XCTAssertEqual(LibraryStore(directory: directory).all().map(\.id), ["tt2788316"])
    }
}
