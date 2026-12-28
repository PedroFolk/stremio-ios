import Foundation

enum MediaTrackSelector {
    static func normalized(_ tag: String?) -> String? {
        guard let tag else { return nil }
        let value = tag
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: "-")
            .lowercased()
        guard !value.isEmpty, value != "und" else { return nil }
        return value
    }

    static func primarySubtag(_ tag: String?) -> String? {
        guard let value = normalized(tag) else { return nil }
        return value.split(separator: "-").first.map(String.init)
    }

    static func matches(_ language: String?, preferred: String) -> Bool {
        guard let language = normalized(language), let preferred = normalized(preferred) else { return false }
        if language == preferred {
            return true
        }
        return primarySubtag(language) == primarySubtag(preferred)
    }

    static func preferredIndex(languages: [String?], preferred: [String]) -> Int? {
        for wanted in preferred {
            if let exact = languages.firstIndex(where: { normalized($0) != nil && normalized($0) == normalized(wanted) }) {
                return exact
            }
            if let loose = languages.firstIndex(where: { matches($0, preferred: wanted) }) {
                return loose
            }
        }
        return nil
    }

    static func subtitleLanguage(audioLanguage: String?, preferred: [String]) -> String? {
        guard let first = preferred.first(where: { normalized($0) != nil }) else { return nil }
        if matches(audioLanguage, preferred: first) {
            return nil
        }
        return first
    }
}
