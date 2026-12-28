import Foundation

final class StaticCatalogCache: @unchecked Sendable {
    private struct Entry {
        var items: [CatalogItem]
        var storedAt: Date
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    let lifetime: TimeInterval

    init(lifetime: TimeInterval = 600) {
        self.lifetime = lifetime
    }

    func items(for key: String, now: Date = Date()) -> [CatalogItem]? {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = entries[key] else { return nil }
        guard now.timeIntervalSince(entry.storedAt) < lifetime else {
            entries[key] = nil
            return nil
        }
        return entry.items
    }

    func store(_ items: [CatalogItem], for key: String, now: Date = Date()) {
        lock.lock()
        entries[key] = Entry(items: items, storedAt: now)
        lock.unlock()
    }

    func removeAll() {
        lock.lock()
        entries = [:]
        lock.unlock()
    }
}
