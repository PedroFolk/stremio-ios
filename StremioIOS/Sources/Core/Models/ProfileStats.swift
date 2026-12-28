import Foundation

struct ProfileStats: Equatable {
    var watched: Int
    var inProgress: Int
    var saved: Int

    static func compute(progress: [WatchProgress], libraryCount: Int) -> ProfileStats {
        let watched = progress.filter(\.isFinished).count
        return ProfileStats(
            watched: watched,
            inProgress: progress.count - watched,
            saved: max(libraryCount, 0)
        )
    }
}

struct ProfileIdentity: Equatable {
    static let localName = "Local Profile"

    var name: String
    var subtitle: String
    var initials: String

    static func make(email: String?, isSignedIn: Bool) -> ProfileIdentity {
        let trimmed = email?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard isSignedIn else {
            return ProfileIdentity(name: localName, subtitle: "Local Profile · No Account", initials: initials(from: localName))
        }
        let name = trimmed.isEmpty ? "Stremio Account" : trimmed
        let local = trimmed.split(separator: "@").first.map(String.init) ?? ""
        return ProfileIdentity(
            name: name,
            subtitle: "Stremio Account · Add-ons & Library synced",
            initials: initials(from: local.isEmpty ? name : local)
        )
    }

    static func initials(from text: String) -> String {
        let words = text
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { !$0.isEmpty }
        let letters: String
        if words.count >= 2 {
            letters = String(words[0].prefix(1)) + String(words[1].prefix(1))
        } else if let word = words.first {
            letters = String(word.prefix(2))
        } else {
            letters = "?"
        }
        return letters.uppercased()
    }
}
