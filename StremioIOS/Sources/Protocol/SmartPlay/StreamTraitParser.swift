import Foundation

enum StreamTraitParser {
    static let bytesPerKB: Double = 1024
    static let bytesPerMB: Double = 1024 * 1024
    static let bytesPerGB: Double = 1024 * 1024 * 1024
    static let bytesPerTB: Double = 1024 * 1024 * 1024 * 1024

    private static let before = "(?<![\\p{L}\\p{N}])"
    private static let after = "(?![\\p{L}\\p{N}])"

    private static func token(_ body: String) -> NSRegularExpression {
        pattern(before + "(?:" + body + ")" + after)
    }

    private static func pattern(_ text: String) -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: text, options: [.caseInsensitive])
        } catch {
            preconditionFailure("Invalid pattern \(text)")
        }
    }

    private static let resolutionPatterns: [(Int, NSRegularExpression)] = [
        (2160, token("4k|2160p?|uhd")),
        (1080, token("1080[pi]?|fhd|full[ ._-]?hd")),
        (720, token("720p?|hd")),
        (480, token("480p?|576p?|sd"))
    ]

    private static let dolbyVisionPattern = token("dv|dovi|dolby[ ._-]?vision")
    private static let hdrPattern = pattern(before + "(?:hdr(?:10)?(?:\\+|plus)?|hlg)(?![\\p{L}])")
    private static let remuxPattern = pattern("remux")
    private static let debridPattern = pattern(before + "(rd|ad|pm|tb|dl|ed|oc)\\+")
    private static let cachedWordPattern = token("cached")
    private static let sizePattern = pattern("(?<![\\d.,])(\\d+(?:[.,]\\d+)?)\\s*(tib|tb|gib|gb|mib|mb|kib|kb)" + after)
    private static let seedersPattern = pattern("(?:👤\\s*|" + before + "seed(?:er)?s?\\s*[:=]?\\s*)(\\d+)")
    private static let portuguesePattern = token("pt[-_ .]?br|dublado|dual[ ._-]?[aá]udio|portugu[eê]se?|brazilian")
    private static let englishPattern = token("english|eng")
    private static let multiPattern = token("multi")

    static func searchableText(for stream: StreamSource) -> String {
        [stream.name, stream.title, stream.description, stream.behaviorHints?.filename]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    static func resolution(in text: String) -> Int {
        for (value, regex) in resolutionPatterns where matches(regex, text) {
            return value
        }
        return 0
    }

    static func resolutionLabel(_ resolution: Int) -> String? {
        switch resolution {
        case 2160: return "4K"
        case 1080, 720, 480: return "\(resolution)p"
        default: return nil
        }
    }

    static func isDolbyVision(_ text: String) -> Bool {
        matches(dolbyVisionPattern, text)
    }

    static func isHDR(_ text: String) -> Bool {
        matches(hdrPattern, text)
    }

    static func isRemux(_ text: String) -> Bool {
        matches(remuxPattern, text)
    }

    static func cachedTag(in text: String) -> String? {
        if let tag = firstCapture(debridPattern, text) {
            return tag.uppercased() + "+"
        }
        if matches(cachedWordPattern, text) {
            return "Cached"
        }
        return nil
    }

    static func sizeBytes(in text: String) -> Int64? {
        guard let match = firstMatch(sizePattern, text),
              let numberText = capture(match, 1, in: text),
              let unitText = capture(match, 2, in: text),
              let number = Double(numberText.replacingOccurrences(of: ",", with: ".")) else {
            return nil
        }
        let multiplier: Double
        switch unitText.lowercased() {
        case "tb", "tib": multiplier = bytesPerTB
        case "gb", "gib": multiplier = bytesPerGB
        case "mb", "mib": multiplier = bytesPerMB
        default: multiplier = bytesPerKB
        }
        let bytes = (number * multiplier).rounded()
        guard bytes.isFinite, bytes > 0, bytes < 9.0e18 else { return nil }
        return Int64(bytes)
    }

    static func seeders(in text: String) -> Int? {
        firstCapture(seedersPattern, text).flatMap { Int($0) }
    }

    static func languages(in text: String) -> [String] {
        var result: [String] = []
        if matches(portuguesePattern, text) || text.contains("🇧🇷") || text.contains("🇵🇹") {
            result.append("pt-BR")
        }
        if matches(englishPattern, text) || text.contains("🇺🇸") || text.contains("🇬🇧") {
            result.append("en")
        }
        if matches(multiPattern, text) {
            result.append("multi")
        }
        return result
    }

    static func formatSize(_ bytes: Int64) -> String {
        let value = Double(bytes)
        if value >= bytesPerGB {
            return String(format: "%.1f GB", value / bytesPerGB)
        }
        return String(format: "%.0f MB", value / bytesPerMB)
    }

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        firstMatch(regex, text) != nil
    }

    private static func firstMatch(_ regex: NSRegularExpression, _ text: String) -> NSTextCheckingResult? {
        regex.firstMatch(in: text, options: [], range: NSRange(text.startIndex..., in: text))
    }

    private static func firstCapture(_ regex: NSRegularExpression, _ text: String) -> String? {
        firstMatch(regex, text).flatMap { capture($0, 1, in: text) }
    }

    private static func capture(_ match: NSTextCheckingResult, _ index: Int, in text: String) -> String? {
        guard index < match.numberOfRanges, let range = Range(match.range(at: index), in: text) else {
            return nil
        }
        return String(text[range])
    }
}
