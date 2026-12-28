import Foundation

struct StreamTraits: Hashable {
    var resolution: Int
    var isHDR: Bool
    var isDolbyVision: Bool
    var isRemux: Bool
    var cachedTag: String?
    var sizeBytes: Int64?
    var seeders: Int?
    var languages: [String]

    var isCached: Bool {
        cachedTag != nil
    }

    var dynamicRangeLevel: Int {
        if isDolbyVision { return 2 }
        if isHDR { return 1 }
        return 0
    }

    init(
        resolution: Int = 0,
        isHDR: Bool = false,
        isDolbyVision: Bool = false,
        isRemux: Bool = false,
        cachedTag: String? = nil,
        sizeBytes: Int64? = nil,
        seeders: Int? = nil,
        languages: [String] = []
    ) {
        self.resolution = resolution
        self.isHDR = isHDR
        self.isDolbyVision = isDolbyVision
        self.isRemux = isRemux
        self.cachedTag = cachedTag
        self.sizeBytes = sizeBytes
        self.seeders = seeders
        self.languages = languages
    }

    init(stream: StreamSource) {
        let text = StreamTraitParser.searchableText(for: stream)
        let parsedSize = StreamTraitParser.sizeBytes(in: text)
        let hintedSize = stream.behaviorHints?.videoSize.flatMap { $0 > 0 ? $0 : nil }
        let dolbyVision = StreamTraitParser.isDolbyVision(text)
        self.init(
            resolution: StreamTraitParser.resolution(in: text),
            isHDR: dolbyVision || StreamTraitParser.isHDR(text),
            isDolbyVision: dolbyVision,
            isRemux: StreamTraitParser.isRemux(text),
            cachedTag: StreamTraitParser.cachedTag(in: text),
            sizeBytes: hintedSize ?? parsedSize,
            seeders: stream.behaviorHints?.seeders ?? StreamTraitParser.seeders(in: text),
            languages: StreamTraitParser.languages(in: text)
        )
    }

    var badge: String {
        var parts: [String] = []
        let label = StreamTraitParser.resolutionLabel(resolution)
        if isDolbyVision {
            parts.append(label.map { "\($0) DV" } ?? "DV")
        } else if let label {
            parts.append(label)
        }
        if !isDolbyVision, isHDR {
            parts.append("HDR")
        }
        if let cachedTag {
            parts.append(cachedTag)
        }
        if let sizeBytes {
            parts.append(StreamTraitParser.formatSize(sizeBytes))
        }
        return parts.joined(separator: " · ")
    }
}
