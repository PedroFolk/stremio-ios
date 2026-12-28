import Foundation

final class InMemorySecureStore: SecureStore {
    private var storage: [String: Data]
    private let lock = NSLock()

    init(storage: [String: Data] = [:]) {
        self.storage = storage
    }

    func data(for key: String) throws -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return storage[key]
    }

    func set(_ data: Data, for key: String) throws {
        lock.lock()
        defer { lock.unlock() }
        storage[key] = data
    }

    func delete(_ key: String) throws {
        lock.lock()
        defer { lock.unlock() }
        storage[key] = nil
    }

    var keys: [String] {
        lock.lock()
        defer { lock.unlock() }
        return Array(storage.keys)
    }
}
