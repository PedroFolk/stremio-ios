import Foundation

struct WatchProgress: Codable, Hashable, Identifiable {
    static let finishedThreshold = 0.92

    var id: String
    var type: String
    var name: String
    var poster: String?
    var background: String?
    var videoId: String?
    var season: Int?
    var episode: Int?
    var positionSeconds: Double
    var durationSeconds: Double
    var updatedAt: Date

    init(
        id: String,
        type: String,
        name: String,
        poster: String? = nil,
        background: String? = nil,
        videoId: String? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        positionSeconds: Double,
        durationSeconds: Double,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.type = type
        self.name = name
        self.poster = poster
        self.background = background
        self.videoId = videoId
        self.season = season
        self.episode = episode
        self.positionSeconds = positionSeconds
        self.durationSeconds = durationSeconds
        self.updatedAt = updatedAt
    }

    var fraction: Double {
        guard durationSeconds.isFinite, positionSeconds.isFinite, durationSeconds > 0 else { return 0 }
        return min(max(positionSeconds / durationSeconds, 0), 1)
    }

    var isFinished: Bool {
        fraction >= WatchProgress.finishedThreshold
    }

    var isSeries: Bool {
        type == "series"
    }

    var remainingSeconds: Double {
        guard durationSeconds.isFinite, positionSeconds.isFinite else { return 0 }
        return max(durationSeconds - positionSeconds, 0)
    }

    var posterURL: URL? {
        CatalogItem.url(from: poster)
    }

    var backgroundURL: URL? {
        CatalogItem.url(from: background)
    }
}
