import Foundation

/// An entry of the Stremio account datastore collection `libraryItem`.
///
/// Stremio keeps every title the user saved *or* watched here:
/// - saved in the library: `removed == false && temp == false`
/// - watched but never saved: `temp == true` (Stremio writes `removed: true, temp: true`)
/// - removed from the library / dismissed: `removed == true && temp == false`
///
/// Times inside `state` (`timeOffset`, `duration`, `timeWatched`, `overallTimeWatched`)
/// are milliseconds. Fields this app doesn't model are kept in `extra` so pushes
/// write them back unchanged.
struct StremioLibraryItem: Codable, Hashable {
    static let collection = "libraryItem"

    var id: String
    var name: String
    var type: String
    var poster: String?
    var posterShape: String?
    var background: String?
    var removed: Bool
    var temp: Bool
    var ctime: Date?
    var mtime: Date?
    var state: StremioLibraryItemState
    var extra: [String: JSONValue]

    init(
        id: String,
        name: String,
        type: String,
        poster: String? = nil,
        posterShape: String? = nil,
        background: String? = nil,
        removed: Bool = false,
        temp: Bool = false,
        ctime: Date? = nil,
        mtime: Date? = nil,
        state: StremioLibraryItemState = StremioLibraryItemState(),
        extra: [String: JSONValue] = [:]
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.poster = poster
        self.posterShape = posterShape
        self.background = background
        self.removed = removed
        self.temp = temp
        self.ctime = ctime
        self.mtime = mtime
        self.state = state
        self.extra = extra
    }

    /// A fresh item for a title the cloud doesn't know yet, marked as watched-but-not-saved.
    static func new(id: String, type: String, name: String, poster: String?, background: String?, now: Date) -> StremioLibraryItem {
        StremioLibraryItem(
            id: id,
            name: name,
            type: type,
            poster: poster,
            posterShape: "poster",
            background: background,
            removed: true,
            temp: true,
            ctime: now,
            mtime: now,
            extra: [
                "behaviorHints": .object([
                    "defaultVideoId": .null,
                    "featuredVideoId": .null,
                    "hasScheduledVideos": .bool(false)
                ])
            ]
        )
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id = "_id"
        case name, type, poster, posterShape, background, removed, temp
        case ctime = "_ctime"
        case mtime = "_mtime"
        case state
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = container.lossyString(forKey: .id)?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: container, debugDescription: "Missing library item id")
        }
        self.id = id
        name = container.lossyString(forKey: .name) ?? ""
        type = container.lossyString(forKey: .type) ?? ""
        poster = container.lossyString(forKey: .poster)
        posterShape = container.lossyString(forKey: .posterShape)
        background = container.lossyString(forKey: .background)
        removed = container.lossyBool(forKey: .removed) ?? false
        temp = container.lossyBool(forKey: .temp) ?? false
        ctime = container.lossyDate(forKey: .ctime)
        mtime = container.lossyDate(forKey: .mtime)
        state = container.lossy(StremioLibraryItemState.self, forKey: .state) ?? StremioLibraryItemState()
        extra = try decoder.container(keyedBy: AnyCodingKey.self)
            .unknownValues(excluding: Set(CodingKeys.allCases.map(\.rawValue)))
    }

    func encode(to encoder: Encoder) throws {
        var unknown = encoder.container(keyedBy: AnyCodingKey.self)
        try unknown.encode(unknown: extra)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(type, forKey: .type)
        try container.encode(poster, forKey: .poster)
        try container.encodeIfPresent(posterShape, forKey: .posterShape)
        try container.encodeIfPresent(background, forKey: .background)
        try container.encode(removed, forKey: .removed)
        try container.encode(temp, forKey: .temp)
        try container.encodeIfPresent(ctime.map(ISO8601Dates.string), forKey: .ctime)
        try container.encodeIfPresent(mtime.map(ISO8601Dates.string), forKey: .mtime)
        try container.encode(state, forKey: .state)
    }

    /// Saved in the user's library.
    var isInLibrary: Bool {
        !removed && !temp
    }

    /// Explicitly removed from the library (not a watched-only entry).
    var isRemoved: Bool {
        removed && !temp
    }

    /// When the item was last watched, falling back to its modification/creation time.
    var watchedAt: Date? {
        state.lastWatched ?? mtime ?? ctime
    }

    var catalogItem: CatalogItem {
        CatalogItem(id: id, type: type, name: name, poster: poster, background: background, posterShape: posterShape)
    }
}

struct StremioLibraryItemState: Codable, Hashable {
    var lastWatched: Date?
    /// Milliseconds.
    var timeOffset: Int64
    /// Milliseconds.
    var duration: Int64
    var videoId: String?
    var flaggedWatched: Int
    var timesWatched: Int
    /// Milliseconds.
    var timeWatched: Int64
    /// Milliseconds.
    var overallTimeWatched: Int64
    var watched: String?
    var noNotif: Bool
    var season: Int?
    var episode: Int?
    var extra: [String: JSONValue]

    init(
        lastWatched: Date? = nil,
        timeOffset: Int64 = 0,
        duration: Int64 = 0,
        videoId: String? = nil,
        flaggedWatched: Int = 0,
        timesWatched: Int = 0,
        timeWatched: Int64 = 0,
        overallTimeWatched: Int64 = 0,
        watched: String? = nil,
        noNotif: Bool = false,
        season: Int? = nil,
        episode: Int? = nil,
        extra: [String: JSONValue] = [:]
    ) {
        self.lastWatched = lastWatched
        self.timeOffset = timeOffset
        self.duration = duration
        self.videoId = videoId
        self.flaggedWatched = flaggedWatched
        self.timesWatched = timesWatched
        self.timeWatched = timeWatched
        self.overallTimeWatched = overallTimeWatched
        self.watched = watched
        self.noNotif = noNotif
        self.season = season
        self.episode = episode
        self.extra = extra
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case lastWatched, timeOffset, duration
        case videoId = "video_id"
        case flaggedWatched, timesWatched, timeWatched, overallTimeWatched, watched, noNotif, season, episode
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        lastWatched = container.lossyDate(forKey: .lastWatched)
        timeOffset = max(container.lossyInt64(forKey: .timeOffset) ?? 0, 0)
        duration = max(container.lossyInt64(forKey: .duration) ?? 0, 0)
        videoId = container.lossyString(forKey: .videoId).flatMap { $0.isEmpty ? nil : $0 }
        flaggedWatched = Self.count(in: container, forKey: .flaggedWatched)
        timesWatched = Self.count(in: container, forKey: .timesWatched)
        timeWatched = max(container.lossyInt64(forKey: .timeWatched) ?? 0, 0)
        overallTimeWatched = max(container.lossyInt64(forKey: .overallTimeWatched) ?? 0, 0)
        watched = container.lossyString(forKey: .watched)
        noNotif = container.lossyBool(forKey: .noNotif) ?? false
        season = container.lossyInt(forKey: .season)
        episode = container.lossyInt(forKey: .episode)
        extra = try decoder.container(keyedBy: AnyCodingKey.self)
            .unknownValues(excluding: Set(CodingKeys.allCases.map(\.rawValue)))
    }

    func encode(to encoder: Encoder) throws {
        var unknown = encoder.container(keyedBy: AnyCodingKey.self)
        try unknown.encode(unknown: extra)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(lastWatched.map(ISO8601Dates.string), forKey: .lastWatched)
        try container.encode(timeOffset, forKey: .timeOffset)
        try container.encode(duration, forKey: .duration)
        try container.encode(videoId, forKey: .videoId)
        try container.encode(flaggedWatched, forKey: .flaggedWatched)
        try container.encode(timesWatched, forKey: .timesWatched)
        try container.encode(timeWatched, forKey: .timeWatched)
        try container.encode(overallTimeWatched, forKey: .overallTimeWatched)
        try container.encodeIfPresent(watched, forKey: .watched)
        try container.encode(noNotif, forKey: .noNotif)
        try container.encodeIfPresent(season, forKey: .season)
        try container.encodeIfPresent(episode, forKey: .episode)
    }

    /// The title has been played or marked as watched at some point.
    var hasWatchActivity: Bool {
        timeOffset > 0 || flaggedWatched > 0 || timesWatched > 0 || lastWatched != nil
    }

    private static func count(in container: KeyedDecodingContainer<CodingKeys>, forKey key: CodingKeys) -> Int {
        let value = container.lossyInt(forKey: key) ?? container.lossyBool(forKey: key).map { $0 ? 1 : 0 } ?? 0
        return max(value, 0)
    }
}

struct StremioDatastoreGetRequest: Encodable {
    var authKey: String
    var collection: String = StremioLibraryItem.collection
    var ids: [String] = []
    var all: Bool = true
}

struct StremioDatastorePutRequest: Encodable {
    var authKey: String
    var collection: String = StremioLibraryItem.collection
    var changes: [StremioLibraryItem]
}

/// Accepts any `result` shape (`{"success": true}`, `true`, `{}`...).
struct StremioIgnoredResult: Decodable {
    init(from decoder: Decoder) throws {}
}
