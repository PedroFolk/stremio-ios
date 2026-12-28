import Foundation

struct RankedStream: Hashable, Identifiable {
    let stream: StreamSource
    let score: Double
    let resolution: Int
    let isHDR: Bool
    let isDolbyVision: Bool
    let isRemux: Bool
    let cachedTag: String?
    let sizeBytes: Int64?
    let seeders: Int?
    let languages: [String]
    let badge: String
    let peerHealth: PeerHealth

    init(stream: StreamSource, traits: StreamTraits, score: Double) {
        self.stream = stream
        self.score = score
        resolution = traits.resolution
        isHDR = traits.isHDR
        isDolbyVision = traits.isDolbyVision
        isRemux = traits.isRemux
        cachedTag = traits.cachedTag
        sizeBytes = traits.sizeBytes
        seeders = traits.seeders
        languages = traits.languages
        peerHealth = PeerHealth(seeders: traits.seeders, requiresPeers: stream.needsTorrentEngine)
        let traitBadge = traits.badge
        badge = traitBadge.isEmpty ? (stream.addonName ?? "") : traitBadge
    }

    var id: String {
        stream.id
    }

    var isCached: Bool {
        cachedTag != nil
    }

    /// "👤 142 peers" / "0 peers" for torrent sources with a known count; nil otherwise.
    var peerLabel: String? {
        guard peerHealth.requiresPeers, let seeders else { return nil }
        if seeders <= 0 {
            return "0 peers"
        }
        return "👤 \(seeders) \(seeders == 1 ? "peer" : "peers")"
    }
}

struct SmartPlayResult: Hashable {
    static let empty = SmartPlayResult(best: nil, ranked: [])

    let best: StreamSource?
    let ranked: [RankedStream]

    init(best: StreamSource?, ranked: [RankedStream]) {
        self.best = best
        self.ranked = ranked
    }

    /// The ranked entry for `best`; nil when nothing is recommended (e.g. only 0-peer torrents).
    var bestRanked: RankedStream? {
        guard let best else { return nil }
        return ranked.first { $0.id == best.id }
    }

    var bestBadge: String? {
        bestRanked?.badge
    }
}
