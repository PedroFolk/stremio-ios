import Foundation

struct StremioProgressMergeResult: Equatable {
    /// The merged Continue Watching state, newest first.
    var progress: [WatchProgress]
    /// Local entries the cloud is missing or has older versions of.
    var pushes: [WatchProgress]
}

struct StremioLibraryMergeResult: Equatable {
    /// The merged saved titles.
    var items: [CatalogItem]
    /// Locally saved titles the cloud doesn't have in its library.
    var pushes: [CatalogItem]
}

/// Pure mapping and conflict resolution between the Stremio `libraryItem` collection
/// and the local Continue Watching / Library stores.
enum StremioLibrarySync {
    /// Timestamps closer than this are treated as equal: Stremio stores milliseconds and
    /// local saves are sub-millisecond, so a round trip must not look like a change.
    static let timestampTolerance: TimeInterval = 1

    enum Freshness: Equatable {
        case remoteNewer
        case localNewer
        case same
    }

    static func compare(remote: Date, local: Date) -> Freshness {
        let delta = remote.timeIntervalSince(local)
        if delta > timestampTolerance { return .remoteNewer }
        if delta < -timestampTolerance { return .localNewer }
        return .same
    }

    // MARK: - Remote -> local

    /// The local progress for a remote item, or nil when it was removed or never watched.
    ///
    /// A title marked watched (`flaggedWatched`/`timesWatched`) with no saved offset is
    /// mapped as finished: position == duration (duration at least 1 s).
    static func progress(from item: StremioLibraryItem) -> WatchProgress? {
        guard !item.isRemoved, item.state.hasWatchActivity else { return nil }
        let state = item.state
        var duration = Double(state.duration) / 1000
        var position = Double(state.timeOffset) / 1000
        if position <= 0, state.flaggedWatched > 0 || state.timesWatched > 0 {
            duration = max(duration, 1)
            position = duration
        } else if duration > 0 {
            position = min(position, duration)
        }
        let parsed = episodeNumbers(fromVideoId: state.videoId)
        let type = item.type.isEmpty ? (parsed == nil ? "movie" : "series") : item.type
        return WatchProgress(
            id: item.id,
            type: type,
            name: item.name,
            poster: item.poster,
            background: item.background,
            videoId: state.videoId,
            season: state.season ?? parsed?.season,
            episode: state.episode ?? parsed?.episode,
            positionSeconds: position,
            durationSeconds: duration,
            updatedAt: item.watchedAt ?? .distantPast
        )
    }

    /// Season and episode from a series video id like `tt0944947:2:5`.
    static func episodeNumbers(fromVideoId videoId: String?) -> (season: Int, episode: Int)? {
        guard let parts = videoId?.split(separator: ":", omittingEmptySubsequences: false), parts.count >= 3,
              let season = Int(parts[parts.count - 2]), let episode = Int(parts[parts.count - 1]),
              season >= 0, episode >= 0 else {
            return nil
        }
        return (season, episode)
    }

    // MARK: - Merge

    /// Newest wins per title. Remote removals newer than the local entry delete it;
    /// local entries that are newer, or unknown to (or never watched in) the cloud, are pushed.
    static func mergeProgress(local: [WatchProgress], remote: [StremioLibraryItem]) -> StremioProgressMergeResult {
        var merged = Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { $0.updatedAt >= $1.updatedAt ? $0 : $1 })
        var pushes: [String: WatchProgress] = [:]
        let remoteByID = latestByID(remote)

        for item in remoteByID.values {
            let localItem = merged[item.id]
            if item.isRemoved {
                guard let localItem else { continue }
                switch compare(remote: item.mtime ?? item.watchedAt ?? .distantPast, local: localItem.updatedAt) {
                case .remoteNewer: merged[item.id] = nil
                case .localNewer: pushes[item.id] = localItem
                case .same: break
                }
                continue
            }
            guard let remoteProgress = progress(from: item) else {
                if let localItem {
                    pushes[item.id] = localItem
                }
                continue
            }
            guard let localItem else {
                merged[item.id] = remoteProgress
                continue
            }
            switch compare(remote: remoteProgress.updatedAt, local: localItem.updatedAt) {
            case .remoteNewer:
                var updated = remoteProgress
                updated.poster = updated.poster ?? localItem.poster
                updated.background = updated.background ?? localItem.background
                if updated.name.isEmpty {
                    updated.name = localItem.name
                }
                merged[item.id] = updated
            case .localNewer:
                pushes[item.id] = localItem
            case .same:
                break
            }
        }

        for (id, localItem) in merged where remoteByID[id] == nil {
            pushes[id] = localItem
        }
        return StremioProgressMergeResult(
            progress: merged.values.sorted(by: newestFirst),
            pushes: pushes.values.sorted(by: newestFirst)
        )
    }

    /// Cloud library titles are added locally and cloud removals delete local titles.
    /// Locally saved titles the cloud has no saved entry for are pushed (kept locally).
    static func mergeLibrary(local: [CatalogItem], remote: [StremioLibraryItem]) -> StremioLibraryMergeResult {
        let remoteByID = latestByID(remote)
        var items = local.filter { remoteByID[$0.id]?.isRemoved != true }
        let pushes = items.filter { remoteByID[$0.id]?.isInLibrary != true }
        let known = Set(items.map(\.id))
        let added = remoteByID.values
            .filter { $0.isInLibrary && !known.contains($0.id) }
            .sorted { lhs, rhs in
                let left = lhs.mtime ?? .distantPast
                let right = rhs.mtime ?? .distantPast
                return left != right ? left > right : lhs.id < rhs.id
            }
        items.append(contentsOf: added.map(\.catalogItem))
        return StremioLibraryMergeResult(items: items, pushes: pushes)
    }

    // MARK: - Local -> remote

    /// The `libraryItem` changes to upload, built on top of the last known cloud items so
    /// unrelated fields (`_ctime`, `state.watched`, behavior hints...) are preserved.
    static func changes(
        progress: [WatchProgress] = [],
        saved: [CatalogItem] = [],
        unsaved: [CatalogItem] = [],
        known: [String: StremioLibraryItem],
        now: Date
    ) -> [StremioLibraryItem] {
        var result: [String: StremioLibraryItem] = [:]
        func base(id: String, type: String, name: String, poster: String?, background: String?) -> StremioLibraryItem {
            result[id] ?? known[id] ?? .new(id: id, type: type, name: name, poster: poster, background: background, now: now)
        }
        for item in saved {
            var change = base(id: item.id, type: item.type, name: item.name, poster: item.poster, background: item.background)
            change.setInLibrary(true)
            result[item.id] = change
        }
        for item in unsaved {
            var change = base(id: item.id, type: item.type, name: item.name, poster: item.poster, background: item.background)
            change.setInLibrary(false)
            result[item.id] = change
        }
        for entry in progress {
            var change = base(id: entry.id, type: entry.type, name: entry.name, poster: entry.poster, background: entry.background)
            change.apply(entry)
            result[entry.id] = change
        }
        return result.values
            .map { item in
                var item = item
                item.mtime = now
                return item
            }
            .sorted { $0.id < $1.id }
    }

    /// `local` with `queued` entries applied where they are newer (or missing), one per title.
    static func overlay(_ local: [WatchProgress], with queued: [WatchProgress]) -> [WatchProgress] {
        guard !queued.isEmpty else { return local }
        var byID = Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { $0.updatedAt >= $1.updatedAt ? $0 : $1 })
        for entry in queued {
            if let existing = byID[entry.id], existing.updatedAt >= entry.updatedAt {
                continue
            }
            byID[entry.id] = entry
        }
        return byID.values.sorted(by: newestFirst)
    }

    static func latestByID(_ items: [StremioLibraryItem]) -> [String: StremioLibraryItem] {
        Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { lhs, rhs in
            (lhs.mtime ?? .distantPast) >= (rhs.mtime ?? .distantPast) ? lhs : rhs
        })
    }

    private static func newestFirst(_ lhs: WatchProgress, _ rhs: WatchProgress) -> Bool {
        lhs.updatedAt != rhs.updatedAt ? lhs.updatedAt > rhs.updatedAt : lhs.id < rhs.id
    }
}

extension StremioLibraryItem {
    /// Saving clears both flags. Removing keeps a watched title as a watched-only entry
    /// (`temp`) so it stays in Continue Watching, like Stremio does.
    mutating func setInLibrary(_ saved: Bool) {
        if saved {
            removed = false
            temp = false
        } else {
            removed = true
            temp = state.hasWatchActivity
        }
    }

    /// Writes local playback progress into `state` (milliseconds). Library membership is
    /// preserved, except an explicitly removed entry becomes watched-only again.
    mutating func apply(_ progress: WatchProgress) {
        if name.isEmpty { name = progress.name }
        if type.isEmpty { type = progress.type }
        poster = poster ?? progress.poster
        background = background ?? progress.background
        state.lastWatched = progress.updatedAt
        state.timeOffset = Self.milliseconds(progress.positionSeconds)
        state.duration = Self.milliseconds(progress.durationSeconds)
        state.videoId = progress.videoId ?? state.videoId
        state.season = progress.season ?? state.season
        state.episode = progress.episode ?? state.episode
        if progress.isFinished, state.flaggedWatched == 0 {
            state.flaggedWatched = 1
        }
        if isRemoved {
            temp = true
        }
    }

    static func milliseconds(_ seconds: Double) -> Int64 {
        guard seconds.isFinite, seconds > 0 else { return 0 }
        return Int64((min(seconds, 1_000_000_000) * 1000).rounded())
    }
}
