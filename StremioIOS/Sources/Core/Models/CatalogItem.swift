import Foundation

struct CatalogItem: Codable, Hashable, Identifiable {
    var id: String
    var type: String
    var name: String
    var poster: String?
    var background: String?
    var logo: String?
    var posterShape: String?
    var releaseInfo: String?
    var year: Int?
    var imdbRating: String?
    var genres: [String]?
    var description: String?

    init(
        id: String,
        type: String,
        name: String,
        poster: String? = nil,
        background: String? = nil,
        logo: String? = nil,
        posterShape: String? = nil,
        releaseInfo: String? = nil,
        year: Int? = nil,
        imdbRating: String? = nil,
        genres: [String]? = nil,
        description: String? = nil
    ) {
        self.id = id
        self.type = type
        self.name = name
        self.poster = poster
        self.background = background
        self.logo = logo
        self.posterShape = posterShape
        self.releaseInfo = releaseInfo
        self.year = year ?? CatalogItem.leadingYear(from: releaseInfo)
        self.imdbRating = imdbRating
        self.genres = genres
        self.description = description
    }

    enum CodingKeys: String, CodingKey {
        case id, type, name, poster, background, logo, posterShape, releaseInfo, year, imdbRating, genres, description
    }

    private enum AlternateKeys: String, CodingKey {
        case genre
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let alternate = try decoder.container(keyedBy: AlternateKeys.self)
        id = try container.decode(String.self, forKey: .id)
        type = container.lossyString(forKey: .type) ?? ""
        name = container.lossyString(forKey: .name) ?? ""
        poster = container.lossyString(forKey: .poster)
        background = container.lossyString(forKey: .background)
        logo = container.lossyString(forKey: .logo)
        posterShape = container.lossyString(forKey: .posterShape)
        releaseInfo = container.lossyString(forKey: .releaseInfo)
        year = CatalogItem.leadingYear(from: container.lossyString(forKey: .year))
            ?? CatalogItem.leadingYear(from: releaseInfo)
        imdbRating = container.lossyString(forKey: .imdbRating)
        genres = container.stringList(forKey: .genres) ?? alternate.stringList(forKey: .genre)
        description = container.lossyString(forKey: .description)
    }

    var isSeries: Bool {
        type == "series"
    }

    var posterURL: URL? {
        CatalogItem.url(from: poster)
    }

    var backgroundURL: URL? {
        CatalogItem.url(from: background)
    }

    var logoURL: URL? {
        CatalogItem.url(from: logo)
    }

    static func leadingYear(from text: String?) -> Int? {
        guard let text else { return nil }
        let digits = text.trimmingCharacters(in: .whitespaces).prefix { $0.isASCII && $0.isNumber }
        guard digits.count >= 4 else { return nil }
        return Int(digits.prefix(4))
    }

    static func url(from text: String?) -> URL? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        guard let url = URL(string: text), url.scheme != nil else { return nil }
        return url
    }
}
