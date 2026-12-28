import Foundation
#if canImport(TorrentEngine)
import TorrentEngine
#endif

// MARK: - Errors

/// Errors from the local torrent streaming bridge. Messages never contain proxy credentials.
enum TorrentStreamError: Error, Equatable {
    /// The stream has no infoHash, so it cannot be streamed by the torrent engine.
    case missingInfoHash
    /// This build does not include the TorrentEngine framework.
    case engineUnavailable
    /// The engine reported an error. The message is already sanitized.
    case engineFailed(String)
    /// The engine returned something other than a local `http://127.0.0.1:<port>/s/<token>/<file>` URL.
    case invalidStreamURL
    /// The start was cancelled, either by task cancellation or by `stop()`.
    case cancelled
}

extension TorrentStreamError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .missingInfoHash:
            return "This source has no torrent info hash, so it can't be streamed."
        case .engineUnavailable:
            return "Torrent streaming isn't available in this build of the app."
        case .engineFailed(let message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "The torrent engine couldn't start this stream." : "The torrent engine couldn't start this stream: \(trimmed)"
        case .invalidStreamURL:
            return "The torrent engine returned an unexpected stream address, so playback was blocked."
        case .cancelled:
            return "Torrent streaming was cancelled."
        }
    }
}

// MARK: - Request

struct TorrentStreamRequest: Equatable {
    var infoHash: String
    var fileIdx: Int          // -1 when unknown
    var trackers: [String]
    var proxyHost: String     // "" when proxy disabled
    var proxyPort: Int
    var proxyUser: String
    var proxyPass: String
}

extension TorrentStreamRequest {
    /// Builds an engine request from a stream and the current privacy settings.
    /// - Throws `PrivacyError.p2pNotAllowed` if `privacy.blockP2P`.
    /// - Throws `TorrentStreamError.missingInfoHash` if the stream has no infoHash.
    /// The SOCKS5 proxy is optional: it is used only when `privacy.proxyEnabled` is true and the
    /// host/port are valid (`privacy.hasValidProxy`). Otherwise the request is built in direct mode
    /// (`proxyHost == ""`, `proxyPort == 0`, empty credentials).
    /// Credentials are only used when the proxy is used.
    static func make(stream: StreamSource, privacy: PrivacySettings, credentials: ProxyCredentials?) throws -> TorrentStreamRequest {
        if privacy.blockP2P {
            throw PrivacyError.p2pNotAllowed
        }
        let infoHash = (stream.infoHash ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !infoHash.isEmpty else {
            throw TorrentStreamError.missingInfoHash
        }

        var seen = Set<String>()
        let trackers = (stream.sources ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.contains(",") && seen.insert($0).inserted }

        var proxyHost = ""
        var proxyPort = 0
        var proxyUser = ""
        var proxyPass = ""
        if privacy.proxyEnabled, privacy.hasValidProxy, let port = privacy.proxyPort {
            proxyHost = privacy.trimmedProxyHost
            proxyPort = port
            if let credentials, !credentials.isEmpty {
                proxyUser = credentials.username
                proxyPass = credentials.password
            }
        }

        let fileIdx = stream.fileIdx.map { $0 >= 0 ? $0 : -1 } ?? -1
        return TorrentStreamRequest(
            infoHash: infoHash,
            fileIdx: fileIdx,
            trackers: trackers,
            proxyHost: proxyHost,
            proxyPort: proxyPort,
            proxyUser: proxyUser,
            proxyPass: proxyPass
        )
    }

    var trackersCSV: String {
        trackers.joined(separator: ",")
    }

    /// Removes this request's proxy credentials (and any URL user-info) from an engine message.
    func sanitized(_ message: String) -> String {
        var result = message
        for secret in [proxyPass, proxyUser] where !secret.isEmpty {
            result = result.replacingOccurrences(of: secret, with: "<redacted>")
        }
        result = result.replacingOccurrences(
            of: "://[^/@\\s]+@",
            with: "://",
            options: .regularExpression
        )
        return result
    }
}

extension TorrentStreamRequest: CustomStringConvertible, CustomDebugStringConvertible {
    var description: String {
        let proxy = proxyHost.isEmpty ? "direct" : "socks5 \(proxyHost):\(proxyPort)"
        let auth = proxyUser.isEmpty && proxyPass.isEmpty ? "" : " (auth <redacted>)"
        return "TorrentStreamRequest(infoHash: \(infoHash), fileIdx: \(fileIdx), trackers: \(trackers.count), proxy: \(proxy)\(auth))"
    }

    var debugDescription: String {
        description
    }
}

extension TorrentStreamRequest: CustomReflectable {
    var customMirror: Mirror {
        Mirror(self, children: ["description": description], displayStyle: .struct)
    }
}

// MARK: - StreamSource

extension StreamSource {
    /// True when infoHash is non-empty and there is no direct http/https url.
    var needsTorrentEngine: Bool {
        guard let infoHash, !infoHash.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        return !isDirectURL
    }
}

// MARK: - Peer scrape

/// A batch of torrent info hashes to scrape for live seeder counts. Built from the same privacy
/// rules as playback: nil when Zero-P2P is on, and the optional SOCKS5 proxy is reused as is.
struct PeerScrapeRequest: Equatable {
    static let maxHashes = 30
    static let timeoutMilliseconds = 2500

    var infoHashes: [String]
    var trackers: [String]
    var proxyHost: String
    var proxyPort: Int
    var proxyUser: String
    var proxyPass: String

    /// Takes torrent-only streams (`needsTorrentEngine`) in the given order, up to `maxHashes`
    /// unique info hashes, and the union of their trackers.
    static func make(streams: [StreamSource], privacy: PrivacySettings, credentials: ProxyCredentials?) -> PeerScrapeRequest? {
        guard !privacy.blockP2P else { return nil }
        var hashes: [String] = []
        var trackers: [String] = []
        var seenHashes = Set<String>()
        var seenTrackers = Set<String>()
        var proxy: TorrentStreamRequest?
        for stream in streams where stream.needsTorrentEngine && hashes.count < maxHashes {
            guard let request = try? TorrentStreamRequest.make(stream: stream, privacy: privacy, credentials: credentials),
                  seenHashes.insert(LivePeerCounts.key(request.infoHash)).inserted else { continue }
            hashes.append(request.infoHash)
            trackers += request.trackers.filter { seenTrackers.insert($0).inserted }
            proxy = proxy ?? request
        }
        guard let proxy, !hashes.isEmpty else { return nil }
        return PeerScrapeRequest(
            infoHashes: hashes,
            trackers: trackers,
            proxyHost: proxy.proxyHost,
            proxyPort: proxy.proxyPort,
            proxyUser: proxy.proxyUser,
            proxyPass: proxy.proxyPass
        )
    }

    /// Splits the request into smaller batches (same trackers and proxy) so results can arrive progressively.
    func chunked(by size: Int) -> [PeerScrapeRequest] {
        stride(from: 0, to: infoHashes.count, by: max(size, 1)).map { start in
            var chunk = self
            chunk.infoHashes = Array(infoHashes[start..<min(start + max(size, 1), infoHashes.count)])
            return chunk
        }
    }
}

extension PeerScrapeRequest: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    var description: String {
        let proxy = proxyHost.isEmpty ? "direct" : "socks5 \(proxyHost):\(proxyPort)"
        return "PeerScrapeRequest(hashes: \(infoHashes.count), trackers: \(trackers.count), proxy: \(proxy))"
    }

    var debugDescription: String {
        description
    }

    var customMirror: Mirror {
        Mirror(self, children: ["description": description], displayStyle: .struct)
    }
}

/// Fetches live seeder counts without touching the playback session. Stubbed in tests.
protocol PeerScraping: AnyObject {
    /// Seeders per lowercase info hash, only for hashes some tracker knew. Never throws.
    func scrapePeers(_ request: PeerScrapeRequest) async -> [String: Int]
}

// MARK: - Service

protocol TorrentStreamServicing: AnyObject {
    func start(_ request: TorrentStreamRequest) async throws -> URL
    func stop()
}

/// Bridges to the Go TorrentEngine framework.
///
/// Ordering:
/// - `start` runs the blocking engine call on a serial background queue, never on the main actor.
/// - `stop` never blocks the caller. It stops the engine on a separate serial queue, so it also
///   interrupts an in-flight start. A start requested after `stop` waits for that stop to finish
///   first, and a start requested before `stop` that has not begun yet is dropped.
/// - Cancelling the task awaiting `start` stops the engine (unless a newer start superseded it).
final class TorrentStreamService: TorrentStreamServicing, PeerScraping {
    static let shared = TorrentStreamService()

    private let startQueue = DispatchQueue(label: "com.pedrofolk.stremioios.torrent.start", qos: .userInitiated)
    private let stopQueue = DispatchQueue(label: "com.pedrofolk.stremioios.torrent.stop", qos: .userInitiated)
    private let lock = NSLock()
    /// Bumped by every `stop()`. A start that sees a different generation than it captured is stale.
    private var stopGeneration = 0
    /// Bumped by every `start(_:)`, so cancellation only stops the engine for the latest start.
    private var latestStartID = 0

    init() {}

    static var isEngineAvailable: Bool {
        #if canImport(TorrentEngine)
        return true
        #else
        return false
        #endif
    }

    func start(_ request: TorrentStreamRequest) async throws -> URL {
        guard TorrentStreamService.isEngineAvailable else {
            throw TorrentStreamError.engineUnavailable
        }
        if Task.isCancelled {
            throw TorrentStreamError.cancelled
        }

        let (generation, startID) = withLock { () -> (Int, Int) in
            latestStartID += 1
            return (stopGeneration, latestStartID)
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
                startQueue.async { [self] in
                    continuation.resume(with: Result { try runStart(request, generation: generation) })
                }
            }
        } onCancel: { [weak self] in
            self?.cancelStart(startID)
        }
    }

    /// Runs the blocking tracker scrape off the main thread. Independent of start/stop, and
    /// bounded by the engine's own timeout (`PeerScrapeRequest.timeoutMilliseconds`).
    func scrapePeers(_ request: PeerScrapeRequest) async -> [String: Int] {
        guard TorrentStreamService.isEngineAvailable, !request.infoHashes.isEmpty else { return [:] }
        return await withCheckedContinuation { (continuation: CheckedContinuation<[String: Int], Never>) in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: LivePeerCounts.decode(TorrentStreamService.engineScrape(request)))
            }
        }
    }

    func stop() {
        withLock { stopGeneration += 1 }
        stopQueue.async {
            TorrentStreamService.engineStop()
        }
    }

    // MARK: Private

    /// Runs on `startQueue`.
    private func runStart(_ request: TorrentStreamRequest, generation: Int) throws -> URL {
        // Let any stop() requested before this start finish first, so it can't kill the new stream.
        stopQueue.sync {}
        guard isCurrent(generation) else {
            throw TorrentStreamError.cancelled
        }

        let raw = try TorrentStreamService.engineStart(request)

        guard isCurrent(generation) else {
            // stop() or cancellation arrived while metadata was loading.
            TorrentStreamService.engineStop()
            throw TorrentStreamError.cancelled
        }
        guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              PrivacyURLValidator.isLoopbackStreamURL(url) else {
            TorrentStreamService.engineStop()
            throw TorrentStreamError.invalidStreamURL
        }
        return url
    }

    private func cancelStart(_ startID: Int) {
        let isLatest = withLock { latestStartID == startID }
        if isLatest {
            stop()
        }
    }

    private func isCurrent(_ generation: Int) -> Bool {
        withLock { stopGeneration == generation }
    }

    private func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    // MARK: Engine calls

    /// Blocking. Must not be called on the main thread.
    private static func engineStart(_ request: TorrentStreamRequest) throws -> String {
        #if canImport(TorrentEngine)
        var error: NSError?
        let result: String = TorrentEngineStartStream(
            request.infoHash,
            request.fileIdx,
            request.trackersCSV,
            request.proxyHost,
            request.proxyPort,
            request.proxyUser,
            request.proxyPass,
            &error
        )
        if let error {
            throw TorrentStreamError.engineFailed(request.sanitized(error.localizedDescription))
        }
        return result
        #else
        throw TorrentStreamError.engineUnavailable
        #endif
    }

    /// Blocking. Must not be called on the main thread. Returns the engine's JSON.
    private static func engineScrape(_ request: PeerScrapeRequest) -> String {
        #if canImport(TorrentEngine)
        return TorrentEngineScrapePeers(
            request.infoHashes.joined(separator: ","),
            request.trackers.joined(separator: ","),
            request.proxyHost,
            request.proxyPort,
            request.proxyUser,
            request.proxyPass,
            PeerScrapeRequest.timeoutMilliseconds
        )
        #else
        return "{}"
        #endif
    }

    private static func engineStop() {
        #if canImport(TorrentEngine)
        TorrentEngineStop()
        #endif
    }
}
