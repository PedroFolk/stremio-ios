import Foundation

enum ExploreMediaType: String, CaseIterable, Identifiable {
    case all
    case movie
    case series

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .all: return "All"
        case .movie: return "Movies"
        case .series: return "Series"
        }
    }
}

enum ExploreSort: String, CaseIterable, Identifiable {
    case trending
    case topRated
    case newest

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .trending: return "Trending"
        case .topRated: return "Top Rated"
        case .newest: return "Newest"
        }
    }
}

enum ExploreReleaseWindow: String, CaseIterable, Identifiable {
    case any
    case recent
    case twenties
    case tens
    case classic

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .any: return "Any Year"
        case .recent: return "2024 – 2025"
        case .twenties: return "2020s"
        case .tens: return "2010s"
        case .classic: return "Classic"
        }
    }

    func contains(year: Int?) -> Bool {
        guard self != .any else { return true }
        guard let year else { return false }
        switch self {
        case .any: return true
        case .recent: return year >= 2024
        case .twenties: return (2020...2029).contains(year)
        case .tens: return (2010...2019).contains(year)
        case .classic: return year < 2010
        }
    }
}

enum ExploreMinimumRating: String, CaseIterable, Identifiable {
    case any
    case seven
    case eight
    case eightAndHalf

    var id: String {
        rawValue
    }

    var threshold: Double? {
        switch self {
        case .any: return nil
        case .seven: return 7.0
        case .eight: return 8.0
        case .eightAndHalf: return 8.5
        }
    }

    var title: String {
        switch self {
        case .any: return "Any"
        case .seven: return "★ 7.0+"
        case .eight: return "★ 8.0+"
        case .eightAndHalf: return "★ 8.5+"
        }
    }
}

struct ExploreFilter: Equatable {
    var mediaType: ExploreMediaType = .all
    var genre: String?
    var releaseWindow: ExploreReleaseWindow = .any
    var minimumRating: ExploreMinimumRating = .any
    var only4K = false
    var sort: ExploreSort = .trending

    var activeFilterCount: Int {
        var count = 0
        if releaseWindow != .any { count += 1 }
        if minimumRating != .any { count += 1 }
        if only4K { count += 1 }
        if sort != .trending { count += 1 }
        return count
    }

    var hasActiveSelection: Bool {
        activeFilterCount > 0 || mediaType != .all || genre != nil
    }

    mutating func reset() {
        self = ExploreFilter()
    }
}

enum ExploreFilterEngine {
    static let allGenresLabel = "All"

    static let featuredGenres = [
        "Action", "Sci-Fi", "Drama", "Thriller", "Comedy", "Crime", "Animation", "Adventure", "History"
    ]

    static func apply(_ filter: ExploreFilter, to items: [CatalogItem]) -> [CatalogItem] {
        sorted(items.filter { matches($0, filter: filter) }, by: filter.sort)
    }

    static func matches(_ item: CatalogItem, filter: ExploreFilter) -> Bool {
        switch filter.mediaType {
        case .all:
            break
        case .movie, .series:
            guard item.type.lowercased() == filter.mediaType.rawValue else { return false }
        }
        if let genre = filter.genre, !hasGenre(item, genre) {
            return false
        }
        if !filter.releaseWindow.contains(year: item.year) {
            return false
        }
        if let threshold = filter.minimumRating.threshold {
            guard let value = rating(of: item), value >= threshold else { return false }
        }
        return true
    }

    static func isSameGenre(_ lhs: String, _ rhs: String) -> Bool {
        normalized(lhs) == normalized(rhs)
    }

    static func hasGenre(_ item: CatalogItem, _ genre: String) -> Bool {
        let target = normalized(genre)
        return (item.genres ?? []).contains { normalized($0) == target }
    }

    static func rating(of item: CatalogItem) -> Double? {
        guard let raw = item.imdbRating?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        guard let value = Double(raw.replacingOccurrences(of: ",", with: ".")), value.isFinite else {
            return nil
        }
        return value
    }

    static func sorted(_ items: [CatalogItem], by sort: ExploreSort) -> [CatalogItem] {
        switch sort {
        case .trending:
            return items
        case .topRated:
            return stableDescending(items) { rating(of: $0) }
        case .newest:
            return stableDescending(items) { $0.year.map { Double($0) } }
        }
    }

    static func genres(in items: [CatalogItem], selected: String? = nil) -> [String] {
        var result = [allGenresLabel] + featuredGenres
        var seen = Set(result.map(normalized))
        let discovered = items.flatMap { $0.genres ?? [] } + [selected].compactMap { $0 }
        for genre in discovered {
            let trimmed = genre.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(normalized(trimmed)).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    static func matchesText(_ item: CatalogItem, query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        if item.name.range(of: trimmed, options: options) != nil {
            return true
        }
        return (item.genres ?? []).contains { $0.range(of: trimmed, options: options) != nil }
    }

    static func searchSource(query: String, remote: [CatalogItem], local: [CatalogItem]) -> [CatalogItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return local }
        var seen = Set<String>()
        var result: [CatalogItem] = []
        for item in remote + local.filter({ matchesText($0, query: trimmed) }) where seen.insert(item.id).inserted {
            result.append(item)
        }
        return result
    }

    private static func normalized(_ genre: String) -> String {
        genre.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private static func stableDescending(_ items: [CatalogItem], key: (CatalogItem) -> Double?) -> [CatalogItem] {
        items.enumerated()
            .map { (offset: $0.offset, item: $0.element, key: key($0.element)) }
            .sorted { lhs, rhs in
                switch (lhs.key, rhs.key) {
                case let (left?, right?) where left != right:
                    return left > right
                case (.some, .none):
                    return true
                case (.none, .some):
                    return false
                default:
                    return lhs.offset < rhs.offset
                }
            }
            .map { $0.item }
    }
}
