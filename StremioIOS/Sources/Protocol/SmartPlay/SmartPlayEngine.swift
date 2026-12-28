import Foundation

enum SmartPlayEngine {
    static let defaultBalancedMaxSizeGB: Double = 15

    /// Ranks playable streams: torrent peer health first (healthy > low > unknown > 0 peers, with
    /// direct/debrid sources counted as healthy), then the Smart Play preset. `livePeers` holds
    /// live tracker seeder counts keyed by lowercase info hash; they override add-on counts.
    /// A torrent with 0 peers is never returned as `best`.
    static func rank(
        _ streams: [StreamSource],
        rules: SmartPlayRules,
        privacy: PrivacySettings,
        livePeers: [String: Int] = [:]
    ) -> SmartPlayResult {
        let candidates = filter(streams, privacy: privacy).enumerated().map { index, stream in
            Candidate(index: index, stream: stream, traits: traits(for: stream, livePeers: livePeers))
        }
        guard !candidates.isEmpty else { return .empty }
        let keyed = candidates.map { candidate -> (Candidate, [Double]) in
            let health = PeerHealth(seeders: candidate.traits.seeders, requiresPeers: candidate.stream.needsTorrentEngine)
            return (candidate, [Double(health.rankKey)] + sortKeys(for: candidate.traits, rules: rules))
        }
        let sorted = keyed.sorted { lhs, rhs in
            if let order = compare(lhs.1, rhs.1) {
                return order
            }
            return lhs.0.index < rhs.0.index
        }
        let count = Double(sorted.count)
        let ranked = sorted.enumerated().map { position, entry in
            RankedStream(stream: entry.0.stream, traits: entry.0.traits, score: (count - Double(position)) / count)
        }
        let best = ranked.first.flatMap { $0.peerHealth.isRecommendable ? $0.stream : nil }
        return SmartPlayResult(best: best, ranked: ranked)
    }

    /// Stream traits with the effective seeder count: the live count for torrent-only sources when
    /// trackers answered, otherwise what the add-on reported.
    static func traits(for stream: StreamSource, livePeers: [String: Int]) -> StreamTraits {
        var traits = StreamTraits(stream: stream)
        if stream.needsTorrentEngine, let infoHash = stream.infoHash, let live = livePeers[LivePeerCounts.key(infoHash)] {
            traits.seeders = live
        }
        return traits
    }

    static func filter(_ streams: [StreamSource], privacy: PrivacySettings) -> [StreamSource] {
        streams.filter { isAllowed($0, privacy: privacy) }
    }

    static func isAllowed(_ stream: StreamSource, privacy: PrivacySettings) -> Bool {
        if privacy.blockP2P, stream.isP2P {
            return false
        }
        // Torrent-only streams (infoHash, no direct URL) play through the local engine on
        // 127.0.0.1, so HTTPS-Only does not apply to them.
        if stream.needsTorrentEngine {
            return true
        }
        guard stream.isDirectURL, stream.playbackURL?.host?.isEmpty == false else { return false }
        if privacy.enforceHTTPS, !stream.isHTTPS {
            return false
        }
        return true
    }

    static func languageScore(_ languages: [String], preferred: [String]) -> Double {
        guard !languages.isEmpty else { return 0 }
        for (index, preference) in preferred.enumerated() where languages.contains(where: { languageMatches($0, preference) }) {
            return Double(preferred.count - index)
        }
        return 0
    }

    static func languageMatches(_ language: String, _ preference: String) -> Bool {
        let lhs = language.lowercased()
        if lhs == "multi" {
            return true
        }
        return primarySubtag(lhs) == primarySubtag(preference.lowercased())
    }

    private static func primarySubtag(_ code: String) -> String {
        String(code.split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? Substring(code))
    }

    private struct Candidate {
        let index: Int
        let stream: StreamSource
        let traits: StreamTraits
    }

    private static func sortKeys(for traits: StreamTraits, rules: SmartPlayRules) -> [Double] {
        let cached: Double = traits.isCached ? 1 : 0
        let language = languageScore(traits.languages, preferred: rules.preferredLanguages)
        let resolution = Double(traits.resolution)
        let dynamicRange = Double(traits.dynamicRangeLevel)
        let seeders = Double(traits.seeders ?? 0)
        let size = traits.sizeBytes.map(Double.init)
        switch rules.preset {
        case .balanced:
            let limit = (rules.maxSizeGB ?? defaultBalancedMaxSizeGB) * StreamTraitParser.bytesPerGB
            let fits = size.map { $0 <= limit } ?? true
            let inBudget: Double = (traits.resolution == 2160 || traits.resolution == 1080) && fits ? 1 : 0
            let sizeKey = size.map { fits ? $0 : -$0 } ?? 0
            return [cached, inBudget, language, resolution, dynamicRange, sizeKey, seeders]
        case .fastLight:
            let light: Double = (1...1080).contains(traits.resolution) ? 1 : 0
            let known: Double = size == nil ? 0 : 1
            return [cached, light, language, known, -(size ?? 0), resolution, seeders]
        case .maxQuality:
            let remux: Double = traits.isRemux ? 1 : 0
            return [resolution, dynamicRange, remux, language, size ?? 0, cached, seeders]
        }
    }

    private static func compare(_ lhs: [Double], _ rhs: [Double]) -> Bool? {
        for (left, right) in zip(lhs, rhs) where left != right {
            return left > right
        }
        return nil
    }
}
