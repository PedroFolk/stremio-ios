import Foundation

enum ExternalPlayer: String, CaseIterable, Identifiable {
    case vlc
    case outplayer

    var id: String {
        rawValue
    }

    var displayName: String {
        switch self {
        case .vlc: return "VLC"
        case .outplayer: return "Outplayer"
        }
    }

    func link(for url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return nil }
        switch self {
        case .vlc:
            var components = URLComponents()
            components.scheme = "vlc-x-callback"
            components.host = "x-callback-url"
            components.path = "/stream"
            components.queryItems = [URLQueryItem(name: "url", value: url.absoluteString)]
            return components.url
        case .outplayer:
            return URL(string: "outplayer://\(url.absoluteString)")
        }
    }

    static func isLikelyUnsupportedByAVPlayer(_ stream: StreamSource) -> Bool {
        let candidates = [stream.playbackURL?.pathExtension, stream.behaviorHints?.filename.map { ($0 as NSString).pathExtension }]
        let unsupported: Set<String> = ["mkv", "avi", "wmv", "flv", "webm"]
        return candidates.contains { ext in
            guard let ext = ext?.lowercased(), !ext.isEmpty else { return false }
            return unsupported.contains(ext)
        }
    }
}
