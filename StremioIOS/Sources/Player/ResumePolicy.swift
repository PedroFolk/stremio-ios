import Foundation

enum ResumePolicy {
    static let minimumResumeSeconds: Double = 10
    static let progressSaveInterval: Double = 5

    static func resumePosition(for progress: WatchProgress?, videoId: String?) -> Double? {
        guard let progress, !progress.isFinished else { return nil }
        guard progress.positionSeconds.isFinite, progress.positionSeconds > minimumResumeSeconds else { return nil }
        if let videoId, let savedVideoId = progress.videoId, savedVideoId != videoId {
            return nil
        }
        if progress.durationSeconds.isFinite, progress.durationSeconds > 0, progress.positionSeconds >= progress.durationSeconds {
            return nil
        }
        return progress.positionSeconds
    }
}

extension PlayerRequest {
    func watchProgress(positionSeconds: Double, durationSeconds: Double, now: Date = Date()) -> WatchProgress? {
        guard positionSeconds.isFinite, durationSeconds.isFinite, durationSeconds > 0, positionSeconds > 0 else {
            return nil
        }
        return WatchProgress(
            id: metaId,
            type: type,
            name: name,
            poster: poster,
            background: background,
            videoId: videoId,
            season: season,
            episode: episode,
            positionSeconds: min(positionSeconds, durationSeconds),
            durationSeconds: durationSeconds,
            updatedAt: now
        )
    }
}
