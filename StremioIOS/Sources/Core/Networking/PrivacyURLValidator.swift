import Foundation

enum PrivacyError: Error, Equatable {
    case insecureScheme
    case p2pNotAllowed
    case unsupportedScheme
}

extension PrivacyError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .insecureScheme:
            return "Blocked an insecure HTTP connection. Turn off HTTPS-Only in Privacy settings to allow it."
        case .p2pNotAllowed:
            return "Peer-to-peer (torrent/magnet) sources are blocked by Zero-P2P."
        case .unsupportedScheme:
            return "This link type is not supported."
        }
    }
}

struct PrivacyURLValidator {
    var settings: PrivacySettings

    init(settings: PrivacySettings) {
        self.settings = settings
    }

    func validate(_ url: URL) throws {
        guard let scheme = url.scheme?.lowercased() else {
            throw PrivacyError.unsupportedScheme
        }
        switch scheme {
        case "https":
            guard url.host?.isEmpty == false else { throw PrivacyError.unsupportedScheme }
        case "http":
            guard url.host?.isEmpty == false else { throw PrivacyError.unsupportedScheme }
            if settings.enforceHTTPS {
                throw PrivacyError.insecureScheme
            }
        case "magnet":
            throw PrivacyError.p2pNotAllowed
        default:
            throw PrivacyError.unsupportedScheme
        }
    }

    func isAllowed(_ url: URL) -> Bool {
        (try? validate(url)) != nil
    }

    @discardableResult
    func validate(_ stream: StreamSource) throws -> URL {
        if stream.isP2P {
            throw PrivacyError.p2pNotAllowed
        }
        guard let url = stream.playbackURL else {
            throw PrivacyError.unsupportedScheme
        }
        try validate(url)
        return url
    }

    func isAllowed(_ stream: StreamSource) -> Bool {
        (try? validate(stream)) != nil
    }
}
