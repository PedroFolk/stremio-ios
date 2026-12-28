import Foundation

struct StremioAccountCredentials: Codable, Equatable {
    var authKey: String
    var email: String

    init(authKey: String, email: String) {
        self.authKey = authKey
        self.email = email
    }

    init(session: StremioAccountSession) {
        self.init(authKey: session.authKey, email: session.email)
    }
}

extension StremioAccountCredentials: CustomStringConvertible, CustomDebugStringConvertible {
    var description: String {
        "StremioAccountCredentials(email: \(email), authKey: <redacted>)"
    }

    var debugDescription: String {
        description
    }
}

final class StremioAccountStore {
    static let account = "stremio-account"

    private let secureStore: SecureStore

    init(secureStore: SecureStore) {
        self.secureStore = secureStore
    }

    func load() -> StremioAccountCredentials? {
        guard let credentials = try? secureStore.codable(StremioAccountCredentials.self, for: StremioAccountStore.account),
              !credentials.authKey.isEmpty else {
            return nil
        }
        return credentials
    }

    func save(_ credentials: StremioAccountCredentials) throws {
        try secureStore.setCodable(credentials, for: StremioAccountStore.account)
    }

    func clear() throws {
        try secureStore.delete(StremioAccountStore.account)
    }
}
