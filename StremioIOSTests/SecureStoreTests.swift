import Security
import XCTest
@testable import StremioIOS

final class SecureStoreTests: XCTestCase {
    func testInMemoryRoundTrip() throws {
        let store = InMemorySecureStore()
        XCTAssertNil(try store.data(for: "missing"))
        try store.set("secret-token", for: "token")
        XCTAssertEqual(try store.string(for: "token"), "secret-token")
        try store.set("rotated", for: "token")
        XCTAssertEqual(try store.string(for: "token"), "rotated")
        try store.delete("token")
        XCTAssertNil(try store.string(for: "token"))
    }

    func testInMemoryCodableRoundTrip() throws {
        let store = InMemorySecureStore()
        let configs = [
            AddonConfig(manifestURL: "https://torrentio.example/realdebrid=SECRET/manifest.json", name: "Torrentio"),
            AddonConfig(manifestURL: "https://v3-cinemeta.strem.io/manifest.json", isEnabled: false)
        ]
        try store.setCodable(configs, for: "addon-configs")
        XCTAssertEqual(try store.codable([AddonConfig].self, for: "addon-configs"), configs)
    }

    func testRealKeychainRoundTrip() throws {
        let store = KeychainStore(service: "com.pedrofolk.stremioios.tests.\(UUID().uuidString)")
        let key = "round-trip"
        defer { try? store.delete(key) }
        do {
            try store.set("value-1", for: key)
        } catch KeychainError.unexpectedStatus(let status) where status == errSecMissingEntitlement || status == errSecNotAvailable || status == errSecInteractionNotAllowed {
            throw XCTSkip("Keychain unavailable in this test environment (status \(status))")
        }
        XCTAssertEqual(try store.string(for: key), "value-1")
        try store.set("value-2", for: key)
        XCTAssertEqual(try store.string(for: key), "value-2")
        let configs = [AddonConfig(manifestURL: "https://example.com/token=abc/manifest.json")]
        try store.setCodable(configs, for: key)
        XCTAssertEqual(try store.codable([AddonConfig].self, for: key), configs)
        try store.delete(key)
        XCTAssertNil(try store.data(for: key))
        XCTAssertNoThrow(try store.delete(key))
    }
}
