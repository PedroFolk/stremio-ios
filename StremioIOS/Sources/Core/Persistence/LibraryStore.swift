import Foundation

final class LibraryStore {
    static let fileName = "library.json"

    private let file: JSONFileStore<[CatalogItem]>
    private let lock = NSLock()
    private var items: [CatalogItem]

    init(directory: URL? = nil, fileManager: FileManager = .default) {
        let store = JSONFileStore<[CatalogItem]>(fileName: LibraryStore.fileName, directory: directory, fileManager: fileManager)
        var seen = Set<String>()
        items = (store.load() ?? []).filter { seen.insert($0.id).inserted }
        file = store
    }

    var fileURL: URL {
        file.fileURL
    }

    func add(_ item: CatalogItem) {
        lock.lock()
        defer { lock.unlock() }
        items.removeAll { $0.id == item.id }
        items.insert(item, at: 0)
        persist()
    }

    func remove(id: String) {
        lock.lock()
        defer { lock.unlock() }
        let count = items.count
        items.removeAll { $0.id == id }
        guard items.count != count else { return }
        persist()
    }

    func replaceAll(with newItems: [CatalogItem]) {
        lock.lock()
        defer { lock.unlock() }
        var seen = Set<String>()
        items = newItems.filter { seen.insert($0.id).inserted }
        persist()
    }

    func contains(id: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return items.contains { $0.id == id }
    }

    @discardableResult
    func toggle(_ item: CatalogItem) -> Bool {
        if contains(id: item.id) {
            remove(id: item.id)
            return false
        }
        add(item)
        return true
    }

    func all() -> [CatalogItem] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }

    private func persist() {
        try? file.save(items)
    }
}
