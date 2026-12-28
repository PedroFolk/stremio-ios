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
        let traitBadge = traits.badge
        badge = traitBadge.isEmpty ? (stream.addonName ?? "") : traitBadge
    }

    var id: String {
        stream.id
    }

    var isCached: Bool {
        cachedTag != nil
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

    var bestRanked: RankedStream? {
        ranked.first
    }

    var bestBadge: String? {
        ranked.first?.badge
    }
}
