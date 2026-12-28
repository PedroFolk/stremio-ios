import Combine
import Foundation

final class SettingsStore: ObservableObject {
    static let smartPlayRulesKey = "smartPlayRules"
    static let privacySettingsKey = "privacySettings"
    static let addonConfigsAccount = "addon-configs"
    static let proxyCredentialsAccount = "proxy-credentials"
    static let defaultSubtitlesKey = "defaultSubtitles"
    static let playerEngineKey = "playerEngine"

    @Published var smartPlayRules: SmartPlayRules {
        didSet { save(smartPlayRules, forKey: SettingsStore.smartPlayRulesKey) }
    }

    @Published var privacySettings: PrivacySettings {
        didSet { save(privacySettings, forKey: SettingsStore.privacySettingsKey) }
    }

    @Published var defaultSubtitles: SubtitlePreference {
        didSet { defaults.set(defaultSubtitles.rawValue, forKey: SettingsStore.defaultSubtitlesKey) }
    }

    @Published var playerEngine: PlayerEngine {
        didSet { defaults.set(playerEngine.rawValue, forKey: SettingsStore.playerEngineKey) }
    }

    @Published private(set) var addons: [AddonConfig]

    /// SOCKS5 credentials. Kept only in the secure store, never in UserDefaults.
    @Published private(set) var proxyCredentials: ProxyCredentials?

    private let defaults: UserDefaults
    private let secureStore: SecureStore

    init(defaults: UserDefaults = .standard, secureStore: SecureStore) {
        self.defaults = defaults
        self.secureStore = secureStore
        smartPlayRules = SettingsStore.load(SmartPlayRules.self, forKey: SettingsStore.smartPlayRulesKey, from: defaults) ?? .default
        privacySettings = SettingsStore.load(PrivacySettings.self, forKey: SettingsStore.privacySettingsKey, from: defaults) ?? .default
        defaultSubtitles = defaults.string(forKey: SettingsStore.defaultSubtitlesKey).flatMap(SubtitlePreference.init(rawValue:)) ?? .default
        playerEngine = defaults.string(forKey: SettingsStore.playerEngineKey).flatMap(PlayerEngine.init(rawValue:)) ?? .default
        addons = (try? secureStore.codable([AddonConfig].self, for: SettingsStore.addonConfigsAccount)) ?? []
        proxyCredentials = SettingsStore.loadProxyCredentials(from: secureStore)
    }

    var enabledAddons: [AddonConfig] {
        addons.filter(\.isEnabled)
    }

    func setAddons(_ newValue: [AddonConfig]) throws {
        var seen = Set<String>()
        let unique = newValue.filter { seen.insert($0.id).inserted }
        try secureStore.setCodable(unique, for: SettingsStore.addonConfigsAccount)
        addons = unique
    }

    func addAddon(_ config: AddonConfig) throws {
        var updated = addons
        if let index = updated.firstIndex(where: { $0.id == config.id }) {
            updated[index] = config
        } else {
            updated.append(config)
        }
        try setAddons(updated)
    }

    func updateAddon(_ config: AddonConfig) throws {
        try addAddon(config)
    }

    func removeAddon(id: String) throws {
        try setAddons(addons.filter { $0.id != id })
    }

    func setAddon(id: String, enabled: Bool) throws {
        var updated = addons
        guard let index = updated.firstIndex(where: { $0.id == id }) else { return }
        updated[index].isEnabled = enabled
        try setAddons(updated)
    }

    func moveAddons(fromOffsets source: IndexSet, toOffset destination: Int) throws {
        var updated = addons
        let moving = source.sorted().map { updated[$0] }
        for index in source.sorted(by: >) {
            updated.remove(at: index)
        }
        let shift = source.filter { $0 < destination }.count
        updated.insert(contentsOf: moving, at: max(0, min(destination - shift, updated.count)))
        try setAddons(updated)
    }

    func reloadAddons() {
        addons = (try? secureStore.codable([AddonConfig].self, for: SettingsStore.addonConfigsAccount)) ?? []
    }

    /// Persists SOCKS5 credentials in the secure store. Passing `nil`, or credentials whose
    /// fields are both empty, deletes the stored entry.
    func setProxyCredentials(_ credentials: ProxyCredentials?) throws {
        guard let credentials, !credentials.isEmpty else {
            try secureStore.delete(SettingsStore.proxyCredentialsAccount)
            proxyCredentials = nil
            return
        }
        try secureStore.setCodable(credentials, for: SettingsStore.proxyCredentialsAccount)
        proxyCredentials = credentials
    }

    private static func loadProxyCredentials(from secureStore: SecureStore) -> ProxyCredentials? {
        guard let stored = try? secureStore.codable(ProxyCredentials.self, for: SettingsStore.proxyCredentialsAccount),
              !stored.isEmpty else {
            return nil
        }
        return stored
    }

    private func save<T: Encodable>(_ value: T, forKey key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }

    private static func load<T: Decodable>(_ type: T.Type, forKey key: String, from defaults: UserDefaults) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
