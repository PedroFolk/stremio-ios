import Foundation

enum SampleCatalog {
    static let dune = CatalogItem(
        id: "tt15239678",
        type: "movie",
        name: "Dune: Part Two",
        releaseInfo: "2024",
        imdbRating: "8.5",
        genres: ["Sci-Fi", "Adventure"],
        description: "Paul Atreides unites with Chani and the Fremen while seeking revenge against the conspirators who destroyed his family."
    )

    static let severance = CatalogItem(
        id: "tt11280740",
        type: "series",
        name: "Severance",
        releaseInfo: "2022–",
        imdbRating: "8.7",
        genres: ["Thriller", "Drama"],
        description: "Mark leads a team of office workers whose memories have been surgically divided between their work and personal lives."
    )

    static let shogun = CatalogItem(
        id: "tt2788316",
        type: "series",
        name: "Shōgun",
        releaseInfo: "2024–",
        imdbRating: "8.6",
        genres: ["Drama", "History"],
        description: "When a mysterious European ship is found marooned in a nearby fishing village, Lord Yoshii Toranaga discovers secrets that could tip the scales of power."
    )

    static let andor = CatalogItem(
        id: "tt9253284",
        type: "series",
        name: "Andor",
        releaseInfo: "2022–2025",
        imdbRating: "8.4",
        genres: ["Sci-Fi", "Action"],
        description: "Cassian Andor discovers the difference he can make in the struggle against the tyrannical Galactic Empire."
    )

    static let batman = CatalogItem(
        id: "tt1877830",
        type: "movie",
        name: "The Batman",
        releaseInfo: "2022",
        imdbRating: "7.8",
        genres: ["Crime", "Mystery"],
        description: "When a sadistic serial killer begins murdering key political figures in Gotham, Batman is forced to investigate the city's hidden corruption."
    )

    static let oppenheimer = CatalogItem(
        id: "tt15398776",
        type: "movie",
        name: "Oppenheimer",
        releaseInfo: "2023",
        imdbRating: "8.3",
        genres: ["Drama", "History"],
        description: "The story of J. Robert Oppenheimer and his role in the development of the atomic bomb."
    )

    static let fallout = CatalogItem(
        id: "tt12637874",
        type: "series",
        name: "Fallout",
        releaseInfo: "2024–",
        imdbRating: "8.3",
        genres: ["Sci-Fi", "Drama"],
        description: "In a future, post-apocalyptic Los Angeles brought about by nuclear decimation, citizens must live in underground bunkers."
    )

    static let civilWar = CatalogItem(
        id: "tt17279496",
        type: "movie",
        name: "Civil War",
        releaseInfo: "2024",
        imdbRating: "7.0",
        genres: ["Action", "Thriller"],
        description: "A journey across a dystopian future America, following a team of military-embedded journalists."
    )

    static let bear = CatalogItem(
        id: "tt14452776",
        type: "series",
        name: "The Bear",
        releaseInfo: "2022–",
        imdbRating: "8.5",
        genres: ["Comedy", "Drama"],
        description: "A young chef from the fine dining world returns to Chicago to run his family's sandwich shop."
    )

    static let trending: [CatalogItem] = [dune, severance, shogun, andor, batman, oppenheimer, fallout, civilWar, bear]

    static func item(id: String) -> CatalogItem? {
        trending.first { $0.id == id }
    }

    static func contains(id: String) -> Bool {
        item(id: id) != nil
    }

    static func search(_ query: String) -> [CatalogItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return trending.filter {
            $0.name.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    static let runtimes: [String: String] = [
        dune.id: "2h 46m",
        batman.id: "2h 56m",
        oppenheimer.id: "3h 0m",
        civilWar.id: "1h 49m"
    ]

    static func meta(for item: CatalogItem) -> MetaDetail {
        MetaDetail(item: item, runtime: runtimes[item.id], videos: episodes(for: item))
    }

    static func episodes(for item: CatalogItem) -> [Episode] {
        switch item.id {
        case severance.id:
            return makeEpisodes(item.id, season: 1, titles: severanceSeasonOne)
                + makeEpisodes(item.id, season: 2, titles: severanceSeasonTwo)
        case shogun.id:
            return makeEpisodes(item.id, season: 1, titles: shogunSeasonOne)
        case andor.id:
            return makeEpisodes(item.id, season: 1, titles: genericTitles(6))
                + makeEpisodes(item.id, season: 2, titles: genericTitles(6))
        case fallout.id, bear.id:
            return makeEpisodes(item.id, season: 1, titles: genericTitles(8))
        default:
            return []
        }
    }

    private static let severanceSeasonOne = [
        "Good News About Hell", "Half Loop", "In Perpetuity", "The You You Are", "The Grim Barbarity of Optics and Design",
        "Hide and Seek", "Defiant Jazz", "What's for Dinner?", "The We We Are"
    ]

    private static let severanceSeasonTwo = [
        "Hello, Ms. Cobel", "Goodbye, Mrs. Selvig", "Who Is Alive?", "Woe's Hollow", "Trojan's Horse",
        "Attila", "Chikhai Bardo", "Sweet Vitriol", "The After Hours", "Cold Harbor"
    ]

    private static let shogunSeasonOne = [
        "Anjin", "Servants of Two Masters", "Tomorrow Is Tomorrow", "The Eightfold Fence", "Broken to the Fist",
        "Ladies of the Willow World", "A Stick of Time", "The Abyss of Life", "Crimson Sky", "A Dream of a Dream"
    ]

    private static func genericTitles(_ count: Int) -> [String] {
        (1...count).map { "Episode \($0)" }
    }

    private static func makeEpisodes(_ metaID: String, season: Int, titles: [String]) -> [Episode] {
        titles.enumerated().map { index, title in
            Episode(
                id: "\(metaID):\(season):\(index + 1)",
                title: title,
                season: season,
                episode: index + 1,
                overview: "Season \(season), episode \(index + 1)."
            )
        }
    }

    static func streams(for videoID: String) -> [StreamSource] {
        let slug = videoID.replacingOccurrences(of: ":", with: "-")
        let base = "https://media.example.com/sample/\(slug)"
        return [
            StreamSource(
                url: "\(base)/1080p.mp4",
                name: "Sample RD+ 1080p",
                title: "1080p · RD+ · 4.2 GB · English",
                addonName: "Sample"
            ),
            StreamSource(
                url: "\(base)/2160p-dv.mp4",
                name: "Sample RD+ 4K",
                title: "4K DV · RD+ · 24.6 GB · English",
                addonName: "Sample"
            ),
            StreamSource(
                url: "\(base)/720p.mp4",
                name: "Sample 720p",
                title: "720p · 1.1 GB · Multi",
                addonName: "Sample"
            ),
            StreamSource(
                url: "\(base)/2160p-remux.mkv",
                name: "Sample RD+ 4K Remux",
                title: "4K HDR Remux · RD+ · 58.3 GB · English",
                addonName: "Sample"
            ),
            StreamSource(
                infoHash: "0123456789abcdef0123456789abcdef01234567",
                fileIdx: 0,
                name: "Sample P2P",
                title: "1080p · 👤 120 · 3.8 GB",
                addonName: "Sample"
            )
        ]
    }

    static func seedProgress(now: Date) -> [WatchProgress] {
        [
            WatchProgress(
                id: severance.id,
                type: severance.type,
                name: severance.name,
                videoId: "\(severance.id):2:4",
                season: 2,
                episode: 4,
                positionSeconds: 1_260,
                durationSeconds: 3_180,
                updatedAt: now
            ),
            WatchProgress(
                id: dune.id,
                type: dune.type,
                name: dune.name,
                videoId: dune.id,
                positionSeconds: 4_980,
                durationSeconds: 9_960,
                updatedAt: now.addingTimeInterval(-3_600)
            ),
            WatchProgress(
                id: shogun.id,
                type: shogun.type,
                name: shogun.name,
                videoId: "\(shogun.id):1:3",
                season: 1,
                episode: 3,
                positionSeconds: 900,
                durationSeconds: 3_480,
                updatedAt: now.addingTimeInterval(-7_200)
            ),
            WatchProgress(
                id: andor.id,
                type: andor.type,
                name: andor.name,
                videoId: "\(andor.id):1:2",
                season: 1,
                episode: 2,
                positionSeconds: 2_100,
                durationSeconds: 2_640,
                updatedAt: now.addingTimeInterval(-10_800)
            )
        ]
    }
}
