import Foundation

struct JSONFileStore<Value: Codable> {
    let fileURL: URL

    init(fileName: String, directory: URL? = nil, fileManager: FileManager = .default) {
        let base = directory ?? JSONFileStore.applicationSupportDirectory(fileManager: fileManager)
        try? fileManager.createDirectory(at: base, withIntermediateDirectories: true)
        fileURL = base.appendingPathComponent(fileName, isDirectory: false)
    }

    func load() -> Value? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    func save(_ value: Value) throws {
        let data = try JSONEncoder().encode(value)
        try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func delete() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    static func applicationSupportDirectory(fileManager: FileManager) -> URL {
        if let url = try? fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true) {
            return url
        }
        return fileManager.temporaryDirectory
    }
}
