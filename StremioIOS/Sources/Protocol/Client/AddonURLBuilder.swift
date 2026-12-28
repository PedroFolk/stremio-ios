import Foundation

enum AddonURLBuilder {
    static let manifestSuffix = "/manifest.json"

    static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    static let idAllowed = unreserved.union(CharacterSet(charactersIn: ":"))

    static func normalizeManifestURL(_ raw: String) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let stremioScheme = "stremio://"
        if text.lowercased().hasPrefix(stremioScheme) {
            text = "https://" + text.dropFirst(stremioScheme.count)
        } else if !text.contains("://") {
            text = "https://" + text
        }
        while text.hasSuffix("/") {
            text.removeLast()
        }
        if !text.lowercased().hasSuffix(manifestSuffix) {
            text += manifestSuffix
        }
        guard let url = URL(string: text), url.scheme != nil, url.host?.isEmpty == false else {
            return nil
        }
        return url
    }

    static func baseURL(forManifest url: URL) -> String {
        let text = url.absoluteString
        guard text.lowercased().hasSuffix(manifestSuffix) else {
            return text.hasSuffix("/") ? String(text.dropLast()) : text
        }
        return String(text.dropLast(manifestSuffix.count))
    }

    static func encode(_ value: String, allowed: CharacterSet = unreserved) -> String {
        value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    static func resourceURL(
        base: String,
        resource: String,
        type: String,
        id: String,
        extra: [CatalogExtraValue] = []
    ) -> URL? {
        var path = "\(base)/\(encode(resource))/\(encode(type))/\(encode(id, allowed: idAllowed))"
        let extras = extra
            .filter { !$0.name.isEmpty }
            .map { "\(encode($0.name))=\(encode($0.value))" }
        if !extras.isEmpty {
            path += "/" + extras.joined(separator: "&")
        }
        return URL(string: path + ".json")
    }
}
