import Foundation

enum SubtitlePreference: String, CaseIterable, Hashable, Identifiable {
    case ptBR = "PT-BR"
    case english = "EN"
    case off = "Off"

    static let `default` = SubtitlePreference.ptBR

    var id: String {
        rawValue
    }

    var displayName: String {
        rawValue
    }

    var languages: [String] {
        switch self {
        case .ptBR: return ["pt-BR"]
        case .english: return ["en"]
        case .off: return []
        }
    }
}

enum PlayerEngine: String, CaseIterable, Hashable, Identifiable {
    case avPlayer = "AVPlayer"
    case vlcKit = "VLCKit"

    static let `default` = PlayerEngine.avPlayer

    var id: String {
        rawValue
    }

    var displayName: String {
        rawValue
    }

    var isBundled: Bool {
        self == .avPlayer
    }
}
