import Foundation

struct PlaybackSource: Equatable {
    static let httpHeadersOptionKey = "AVURLAssetHTTPHeaderFieldsKey"

    let url: URL
    let headers: [String: String]

    var assetOptions: [String: Any] {
        headers.isEmpty ? [:] : [PlaybackSource.httpHeadersOptionKey: headers]
    }
}

enum PlaybackPreflight {
    static func source(for stream: StreamSource, privacy: PrivacySettings) throws -> PlaybackSource {
        let url = try PrivacyURLValidator(settings: privacy).validate(stream)
        let headers = (stream.behaviorHints?.proxyHeaders?.request ?? [:])
            .filter { !$0.key.trimmingCharacters(in: .whitespaces).isEmpty }
        return PlaybackSource(url: url, headers: headers)
    }
}

extension PlaybackPreflight {
    /// Validates the loopback URL returned by the torrent engine before it is played.
    /// Torrent streams carry no add-on request headers.
    static func torrentSource(for url: URL, privacy: PrivacySettings) throws -> PlaybackSource {
        try PrivacyURLValidator(settings: privacy).validate(url)
        return PlaybackSource(url: url, headers: [:])
    }
}
