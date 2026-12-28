import XCTest
@testable import StremioIOS

final class SettingsStoreTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        suiteName = "settings-tests-\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testDefaultsWhenEmpty() {
        let store = SettingsStore(defaults: defaults, secureStore: InMemorySecureStore())
        XCTAssertEqual(store.smartPlayRules, SmartPlayRules())
        XCTAssertEqual(store.privacySettings, PrivacySettings())
        XCTAssertTrue(store.addons.isEmpty)
    }

    func testRulesAndPrivacyPersistInUserDefaults() {
        let secure = InMemorySecureStore()
        let store = SettingsStore(defaults: defaults, secureStore: secure)
        store.smartPlayRules = SmartPlayRules(preset: .fastLight, preferredLanguages: ["en"], maxSizeGB: 4)
        store.privacySettings.enforceHTTPS = false
        store.privacySettings.proxyEnabled = true
        store.privacySettings.proxyHost = "100.64.0.1"
        store.privacySettings.proxyPort = 1080

        let reloaded = SettingsStore(defaults: defaults, secureStore: secure)
        XCTAssertEqual(reloaded.smartPlayRules.preset, .fastLight)
        XCTAssertEqual(reloaded.smartPlayRules.maxSizeGB, 4)
        XCTAssertFalse(reloaded.privacySettings.enforceHTTPS)
        XCTAssertTrue(reloaded.privacySettings.isProxyActive)
    }

    func testAddonsPersistOnlyInSecureStore() throws {
        let secure = InMemorySecureStore()
        let store = SettingsStore(defaults: defaults, secureStore: secure)
        let secretURL = "https://torrentio.example/realdebrid=SECRETTOKEN/manifest.json"
        try store.addAddon(AddonConfig(manifestURL: secretURL, name: "Torrentio"))
        try store.addAddon(AddonConfig(manifestURL: "https://v3-cinemeta.strem.io/manifest.json", name: "Cinemeta"))
        try store.addAddon(AddonConfig(manifestURL: secretURL, name: "Torrentio RD"))
        XCTAssertEqual(store.addons.count, 2)
        XCTAssertEqual(store.addons.first?.name, "Torrentio RD")

        try store.setAddon(id: secretURL, enabled: false)
        XCTAssertEqual(store.enabledAddons.map(\.name), ["Cinemeta"])

        XCTAssertEqual(secure.keys, ["addon-configs"])
        for (_, value) in defaults.dictionaryRepresentation() {
            if let data = value as? Data {
                XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("SECRETTOKEN"))
            } else {
                XCTAssertFalse(String(describing: value).contains("SECRETTOKEN"))
            }
        }

        let reloaded = SettingsStore(defaults: defaults, secureStore: secure)
        XCTAssertEqual(reloaded.addons, store.addons)

        try reloaded.removeAddon(id: secretURL)
        XCTAssertEqual(SettingsStore(defaults: defaults, secureStore: secure).addons.map(\.name), ["Cinemeta"])
    }

    func testMoveAddons() throws {
        let store = SettingsStore(defaults: defaults, secureStore: InMemorySecureStore())
        try store.setAddons(["a", "b", "c"].map { AddonConfig(manifestURL: "https://\($0).example/manifest.json", name: $0) })
        try store.moveAddons(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        XCTAssertEqual(store.addons.map(\.name), ["b", "c", "a"])
        try store.moveAddons(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        XCTAssertEqual(store.addons.map(\.name), ["a", "b", "c"])
    }
}
