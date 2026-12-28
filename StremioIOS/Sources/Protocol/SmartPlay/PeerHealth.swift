import Foundation

/// How likely a source is to start, judged by its swarm. Pure logic so it can be unit tested.
/// Raw values order the torrent tiers: healthy > low > unknown > no peers.
enum PeerHealth: Int, Hashable {
    /// A torrent reported with 0 seeders. Never auto-recommended.
    case noPeers
    /// A torrent with no seeder information from the add-on or the trackers.
    case unknown
    /// A torrent with a few seeders (fewer than `healthyThreshold`).
    case low
    /// A torrent with at least `healthyThreshold` seeders.
    case healthy
    /// Direct HTTP(S) / debrid sources: playback doesn't depend on peers.
    case notRequired

    static let healthyThreshold = 5

    init(seeders: Int?, requiresPeers: Bool) {
        guard requiresPeers else {
            self = .notRequired
            return
        }
        guard let seeders else {
            self = .unknown
            return
        }
        if seeders <= 0 {
            self = .noPeers
        } else if seeders < PeerHealth.healthyThreshold {
            self = .low
        } else {
            self = .healthy
        }
    }

    /// Primary ranking key. Direct sources rank with healthy torrents, so the Smart Play preset
    /// decides between them.
    var rankKey: Int {
        self == .notRequired ? PeerHealth.healthy.rawValue : rawValue
    }

    var isRecommendable: Bool {
        self != .noPeers
    }

    var requiresPeers: Bool {
        self != .notRequired
    }
}

/// Live seeder counts from `TorrentEngine.ScrapePeers`, keyed by lowercase info hash.
enum LivePeerCounts {
    private struct Entry: Decodable {
        var seeders: Int?
        var leechers: Int?
        var known: Bool?
    }

    static func key(_ infoHash: String) -> String {
        infoHash.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Decodes `{"<hash>":{"seeders":N,"leechers":M,"known":true}}` into seeders per hash.
    /// Entries that are unknown or malformed are dropped, so they fall back to add-on counts.
    static func decode(_ json: String) -> [String: Int] {
        guard let data = json.data(using: .utf8),
              let entries = try? JSONDecoder().decode([String: Entry].self, from: data) else {
            return [:]
        }
        var counts: [String: Int] = [:]
        for (hash, entry) in entries where entry.known == true {
            if let seeders = entry.seeders, seeders >= 0 {
                counts[key(hash)] = seeders
            }
        }
        return counts
    }
}
