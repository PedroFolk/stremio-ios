import Foundation

struct Episode: Codable, Hashable, Identifiable {
    var id: String
    var title: String?
    var season: Int?
    var episode: Int?
    var thumbnail: String?
    var released: String?
    var overview: String?

    init(
        id: String,
        title: String? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        thumbnail: String? = nil,
        released: String? = nil,
        overview: String? = nil
    ) {
        self.id = id
        self.title = title
        self.season = season
        self.episode = episode
        self.thumbnail = thumbnail
        self.released = released
        self.overview = overview
    }

    enum CodingKeys: String, CodingKey {
        case id, title, season, episode, thumbnail, released, overview
    }

    private enum AlternateKeys: String, CodingKey {
        case name, number, description
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let alternate = try decoder.container(keyedBy: AlternateKeys.self)
        title = container.lossyString(forKey: .title) ?? alternate.lossyString(forKey: .name)
        season = container.lossyInt(forKey: .season)
        episode = container.lossyInt(forKey: .episode) ?? alternate.lossyInt(forKey: .number)
        thumbnail = container.lossyString(forKey: .thumbnail)
        released = container.lossyString(forKey: .released)
        overview = container.lossyString(forKey: .overview) ?? alternate.lossyString(forKey: .description)
        id = container.lossyString(forKey: .id) ?? "\(season ?? 0):\(episode ?? 0)"
    }

    var isSpecial: Bool {
        season == 0
    }

    var displayTitle: String {
        if let title, !title.isEmpty {
            return title
        }
        if let episode {
            return "Episode \(episode)"
        }
        return id
    }

    var thumbnailURL: URL? {
        CatalogItem.url(from: thumbnail)
    }

    var releasedDate: Date? {
        guard let released, !released.isEmpty else { return nil }
        return Episode.fractionalFormatter.date(from: released) ?? Episode.plainFormatter.date(from: released)
    }

    private static let fractionalFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let plainFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
}
