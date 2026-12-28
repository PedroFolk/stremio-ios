import Foundation

enum PrivateURLSessionFactory {
    static let userAgent = "Mozilla/5.0"
    static let requestTimeout: TimeInterval = 15
    static let resourceTimeout: TimeInterval = 60

    static let socksEnableKey = "SOCKSEnable"
    static let socksHostKey = "SOCKSProxy"
    static let socksPortKey = "SOCKSPort"

    static func makeSession(settings: PrivacySettings) -> URLSession {
        URLSession(configuration: configuration(for: settings))
    }

    static func configuration(for settings: PrivacySettings) -> URLSessionConfiguration {
        let configuration: URLSessionConfiguration
        if settings.ephemeralSession {
            configuration = .ephemeral
            configuration.httpCookieStorage = nil
            configuration.httpCookieAcceptPolicy = .never
            configuration.httpShouldSetCookies = false
            configuration.urlCredentialStorage = nil
        } else {
            configuration = .default
        }
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = requestTimeout
        configuration.timeoutIntervalForResource = resourceTimeout
        configuration.tlsMinimumSupportedProtocolVersion = .TLSv12
        configuration.httpAdditionalHeaders = headers
        configuration.connectionProxyDictionary = proxyDictionary(for: settings)
        return configuration
    }

    static var headers: [String: String] {
        [
            "User-Agent": userAgent,
            "Accept": "application/json, */*"
        ]
    }

    static func proxyDictionary(for settings: PrivacySettings) -> [AnyHashable: Any]? {
        guard settings.isProxyActive, let port = settings.proxyPort else { return nil }
        return [
            socksEnableKey: 1,
            socksHostKey: settings.trimmedProxyHost,
            socksPortKey: port
        ]
    }
}
