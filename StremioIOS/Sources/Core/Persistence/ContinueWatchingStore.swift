import Foundation

final class ContinueWatchingStore {
    static let fileName = "continue-watching.json"

    private let file: JSONFileStore<[WatchProgress]>
    private let lock = NSLock()
    private var items: [String: WatchProgress]

    init(directory: URL? = nil, fileManager: FileManager = .default) {
        let store = JSONFileStore<[WatchProgress]>(fileName: ContinueWatchingStore.fileName, directory: directory, fileManager: fileManager)
        let stored = store.load() ?? []
        file = store
        items = Dictionary(stored.map { ($0.id, $0) }, uniquingKeysWith: { $0.updatedAt >= $1.updatedAt ? $0 : $1 })
    }

    var fileURL: URL {
        file.fileURL
    }

    func upsert(_ progress: WatchProgress) {
        lock.lock()
        defer { lock.unlock() }
        items[progress.id] = progress
        persist()
    }

    func progress(for id: String) -> WatchProgress? {
        lock.lock()
        defer { lock.unlock() }
        return items[id]
    }

    func remove(id: String) {
        lock.lock()
        defer { lock.unlock() }
        guard items.removeValue(forKey: id) != nil else { return }
        persist()
    }

    func removeAll() {
        lock.lock()
        defer { lock.unlock() }
        items.removeAll()
        persist()
    }

    func all() -> [WatchProgress] {
        lock.lock()
        defer { lock.unlock() }
        return items.values.sorted(by: ContinueWatchingStore.newestFirst)
    }

    func active() -> [WatchProgress] {
        all().filter { !$0.isFinished }
    }

    func hero() -> WatchProgress? {
        active().first
    }

    func upNext(excludingHero heroID: String?) -> [WatchProgress] {
        active().filter { $0.id != heroID }
    }

    private func persist() {
        try? file.save(items.values.sorted(by: ContinueWatchingStore.newestFirst))
    }

    private static func newestFirst(_ lhs: WatchProgress, _ rhs: WatchProgress) -> Bool {
        if lhs.updatedAt != rhs.updatedAt {
            return lhs.updatedAt > rhs.updatedAt
        }
        return lhs.id < rhs.id
    }
}
