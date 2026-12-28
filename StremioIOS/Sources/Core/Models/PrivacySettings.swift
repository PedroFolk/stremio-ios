import Foundation

struct PrivacySettings: Codable, Hashable {
    static let `default` = PrivacySettings()

    var enforceHTTPS: Bool
    var blockP2P: Bool
    var ephemeralSession: Bool
    var faceIDLock: Bool
    var proxyEnabled: Bool
    var proxyHost: String
    var proxyPort: Int?

    init(
        enforceHTTPS: Bool = true,
        blockP2P: Bool = true,
        ephemeralSession: Bool = true,
        faceIDLock: Bool = false,
        proxyEnabled: Bool = false,
        proxyHost: String = "",
        proxyPort: Int? = nil
    ) {
        self.enforceHTTPS = enforceHTTPS
        self.blockP2P = blockP2P
        self.ephemeralSession = ephemeralSession
        self.faceIDLock = faceIDLock
        self.proxyEnabled = proxyEnabled
        self.proxyHost = proxyHost
        self.proxyPort = proxyPort
    }

    enum CodingKeys: String, CodingKey {
        case enforceHTTPS, blockP2P, ephemeralSession, faceIDLock, proxyEnabled, proxyHost, proxyPort
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enforceHTTPS = container.lossyBool(forKey: .enforceHTTPS) ?? true
        blockP2P = container.lossyBool(forKey: .blockP2P) ?? true
        ephemeralSession = container.lossyBool(forKey: .ephemeralSession) ?? true
        faceIDLock = container.lossyBool(forKey: .faceIDLock) ?? false
        proxyEnabled = container.lossyBool(forKey: .proxyEnabled) ?? false
        proxyHost = container.lossyString(forKey: .proxyHost) ?? ""
        proxyPort = container.lossyInt(forKey: .proxyPort)
    }

    var trimmedProxyHost: String {
        proxyHost.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasValidProxy: Bool {
        guard let proxyPort else { return false }
        return !trimmedProxyHost.isEmpty && (1...65535).contains(proxyPort)
    }

    var isProxyActive: Bool {
        proxyEnabled && hasValidProxy
    }

    var isFullyProtected: Bool {
        enforceHTTPS && blockP2P && ephemeralSession
    }
}
