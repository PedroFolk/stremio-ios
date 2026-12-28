import Foundation

enum PlayerEngine: Equatable {
    case avPlayer
    case vlc
}

/// Pure decision of which playback engine handles a resolved stream URL.
///
/// - Native containers (HLS, MP4 family, QuickTime) stay on AVPlayer.
/// - Known non-native containers (MKV, AVI, WebM, ...) go to VLC.
/// - Unknown or missing extension: torrent streams use VLC (the file can be anything),
///   direct URLs keep AVPlayer (typically HLS/MP4 behind an extensionless endpoint).
enum PlayerEngineSelector {
    static let nativeExtensions: Set<String> = ["m3u8", "mp4", "m4v", "mov"]
    static let vlcExtensions: Set<String> = [
        "mkv", "avi", "webm", "wmv", "flv", "ts", "m2ts", "mts", "mpg", "mpeg", "vob",
        "ogv", "ogg", "ogm", "3gp", "divx", "xvid", "rm", "rmvb", "asf", "f4v",
    ]

    static func engine(for url: URL?, filename: String?, isTorrent: Bool) -> PlayerEngine {
        switch containerExtension(url: url, filename: filename) {
        case let ext? where nativeExtensions.contains(ext):
            return .avPlayer
        case let ext? where vlcExtensions.contains(ext):
            return .vlc
        default:
            return isTorrent ? .vlc : .avPlayer
        }
    }

    static func engine(for stream: StreamSource, resolvedURL: URL?, isTorrent: Bool) -> PlayerEngine {
        engine(for: resolvedURL, filename: stream.behaviorHints?.filename, isTorrent: isTorrent)
    }

    /// The URL's path extension when it is a recognized container, otherwise the
    /// extension of `filename` when recognized, otherwise whatever non-empty extension exists.
    static func containerExtension(url: URL?, filename: String?) -> String? {
        let fromURL = normalizedExtension(url?.pathExtension)
        let fromFilename = normalizedExtension(filename.map { ($0 as NSString).pathExtension })
        if let fromURL, isKnown(fromURL) {
            return fromURL
        }
        if let fromFilename, isKnown(fromFilename) {
            return fromFilename
        }
        return fromURL ?? fromFilename
    }

    private static func isKnown(_ ext: String) -> Bool {
        nativeExtensions.contains(ext) || vlcExtensions.contains(ext)
    }

    private static func normalizedExtension(_ ext: String?) -> String? {
        guard let value = ext?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !value.isEmpty else {
            return nil
        }
        return value
    }
}

enum PlaybackTimeFormatter {
    static func string(from seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    static func remainingString(position: Double, duration: Double) -> String {
        guard duration.isFinite, duration > 0 else { return "--:--" }
        let remaining = max(0, duration - (position.isFinite ? position : 0))
        return "-" + string(from: remaining)
    }
}
