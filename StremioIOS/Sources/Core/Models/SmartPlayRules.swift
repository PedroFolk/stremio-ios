import Foundation

enum SmartPlayPreset: String, Codable, CaseIterable, Hashable, Identifiable {
    case balanced
    case fastLight
    case maxQuality

    var id: String {
        rawValue
    }

    var displayName: String {
        switch self {
        case .balanced: return "Balanced"
        case .fastLight: return "Fast & Light"
        case .maxQuality: return "Max Quality"
        }
    }
}

struct SmartPlayRules: Codable, Hashable {
    static let defaultLanguages = ["pt-BR", "en"]
    static let `default` = SmartPlayRules()

    var preset: SmartPlayPreset
    var preferredLanguages: [String]
    var maxSizeGB: Double?

    init(
        preset: SmartPlayPreset = .balanced,
        preferredLanguages: [String] = SmartPlayRules.defaultLanguages,
        maxSizeGB: Double? = nil
    ) {
        self.preset = preset
        self.preferredLanguages = preferredLanguages
        self.maxSizeGB = maxSizeGB
    }

    enum CodingKeys: String, CodingKey {
        case preset, preferredLanguages, maxSizeGB
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        preset = container.lossy(SmartPlayPreset.self, forKey: .preset) ?? .balanced
        preferredLanguages = container.lossyArray(String.self, forKey: .preferredLanguages) ?? SmartPlayRules.defaultLanguages
        maxSizeGB = container.lossyDouble(forKey: .maxSizeGB)
    }
}
