import Foundation

struct MetaLink: Codable, Hashable {
    var name: String?
    var category: String?
    var url: String?

    init(name: String? = nil, category: String? = nil, url: String? = nil) {
        self.name = name
        self.category = category
        self.url = url
    }

    enum CodingKeys: String, CodingKey {
        case name, category, url
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = container.lossyString(forKey: .name)
        category = container.lossyString(forKey: .category)
        url = container.lossyString(forKey: .url)
    }
}

struct MetaDetail: Codable, Hashable, Identifiable {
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
    var runtime: String?
    var cast: [String]?
    var director: [String]?
    var videos: [Episode]
    var links: [MetaLink]?

    init(
        item: CatalogItem,
        runtime: String? = nil,
        cast: [String]? = nil,
        director: [String]? = nil,
        videos: [Episode] = [],
        links: [MetaLink]? = nil
    ) {
        id = item.id
        type = item.type
        name = item.name
        poster = item.poster
        background = item.background
        logo = item.logo
        posterShape = item.posterShape
        releaseInfo = item.releaseInfo
        year = item.year
        imdbRating = item.imdbRating
        genres = item.genres
        description = item.description
        self.runtime = runtime
        self.cast = cast
        self.director = director
        self.videos = videos
        self.links = links
    }

    enum CodingKeys: String, CodingKey {
        case id, type, name, poster, background, logo, posterShape, releaseInfo, year, imdbRating, genres, description
        case runtime, cast, director, videos, links
    }

    init(from decoder: Decoder) throws {
        let item = try CatalogItem(from: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            item: item,
            runtime: container.lossyString(forKey: .runtime),
            cast: container.stringList(forKey: .cast),
            director: container.stringList(forKey: .director),
            videos: container.lossyArray(Episode.self, forKey: .videos) ?? [],
            links: container.lossyArray(MetaLink.self, forKey: .links)
        )
    }

    var catalogItem: CatalogItem {
        CatalogItem(
            id: id,
            type: type,
            name: name,
            poster: poster,
            background: background,
            logo: logo,
            posterShape: posterShape,
            releaseInfo: releaseInfo,
            year: year,
            imdbRating: imdbRating,
            genres: genres,
            description: description
        )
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

    var seasons: [Int] {
        Array(Set(videos.compactMap(\.season))).sorted()
    }

    func episodes(inSeason season: Int) -> [Episode] {
        videos
            .filter { $0.season == season }
            .sorted { ($0.episode ?? 0) < ($1.episode ?? 0) }
    }
}
