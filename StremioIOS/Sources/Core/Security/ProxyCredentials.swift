import Foundation

/// SOCKS5 proxy username/password. Stored only in the keychain (via `SettingsStore`),
/// never in UserDefaults, and never printed: both descriptions are redacted.
struct ProxyCredentials: Codable, Equatable {
    var username: String
    var password: String

    /// True when both fields are empty (after trimming whitespace from the username).
    var isEmpty: Bool {
        username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && password.isEmpty
    }
}

extension ProxyCredentials: CustomStringConvertible, CustomDebugStringConvertible {
    var description: String {
        "ProxyCredentials(username: <redacted>, password: <redacted>)"
    }

    var debugDescription: String {
        description
    }
}

extension ProxyCredentials: CustomReflectable {
    var customMirror: Mirror {
        Mirror(self, children: ["username": "<redacted>", "password": "<redacted>"], displayStyle: .struct)
    }
}
