import Foundation
import MobileVLCKit
import UIKit

struct VLCTrack: Identifiable, Equatable {
    let id: Int32
    let name: String
}

/// Pure helpers for the VLC path, kept free of VLCKit types so they are unit-testable.
enum VLCPlaybackSupport {
    static let networkCachingMilliseconds = 1500

    static func mediaOptions(headers: [String: String], startAt: Double?) -> [String] {
        var options = [":network-caching=\(networkCachingMilliseconds)"]
        if let startAt, startAt.isFinite, startAt > 0 {
            options.append(":start-time=\(String(format: "%.3f", startAt))")
        }
        for (key, value) in headers.sorted(by: { $0.key < $1.key }) {
            let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedValue.isEmpty, !trimmedValue.contains("\n"), !trimmedValue.contains("\r") else { continue }
            switch key.trimmingCharacters(in: .whitespaces).lowercased() {
            case "user-agent":
                options.append(":http-user-agent=\(trimmedValue)")
            case "referer", "referrer":
                options.append(":http-referrer=\(trimmedValue)")
            default:
                continue
            }
        }
        return options
    }

    static func tracks(names: [Any], indexes: [Any]) -> [VLCTrack] {
        zip(names, indexes).enumerated().compactMap { offset, pair in
            guard let index = (pair.1 as? NSNumber)?.int32Value else { return nil }
            let rawName = (pair.0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let name = rawName.isEmpty ? "Track \(offset + 1)" : rawName
            return VLCTrack(id: index, name: name)
        }
    }
}

/// Owns a VLCMediaPlayer and republishes its state for SwiftUI.
@MainActor
final class VLCPlaybackSession: NSObject, ObservableObject {
    enum Event: Equatable {
        case ready
        case failed
        case ended
    }

    @Published private(set) var isPlaying = false
    @Published private(set) var positionSeconds: Double = 0
    @Published private(set) var durationSeconds: Double = 0
    @Published private(set) var isSeekable = false
    @Published private(set) var audioTracks: [VLCTrack] = []
    @Published private(set) var subtitleTracks: [VLCTrack] = []
    @Published private(set) var selectedAudioTrack: Int32 = -1
    @Published private(set) var selectedSubtitleTrack: Int32 = -1

    var onEvent: (@MainActor (Event) -> Void)?
    var onTimeChanged: (@MainActor () -> Void)?

    private let mediaPlayer = VLCMediaPlayer()
    private weak var drawableView: UIView?
    private var wantsPlayback = false
    private var hasStarted = false
    private var didReportReady = false
    private(set) var isClosed = false
    private(set) var scalingMode: VideoScalingMode = .fit
    /// Crop geometry last handed to VLC (nil = none), so layout passes don't re-set it needlessly.
    private var appliedCropGeometry: String?

    init(url: URL, headers: [String: String], startAt: Double?) {
        super.init()
        let media = VLCMedia(url: url)
        for option in VLCPlaybackSupport.mediaOptions(headers: headers, startAt: startAt) {
            media.addOption(option)
        }
        mediaPlayer.media = media
        mediaPlayer.delegate = self
    }

    var hasDrawable: Bool {
        drawableView != nil
    }

    /// Called by the video surface; playback only begins once a drawable exists.
    func attach(_ view: UIView) {
        guard !isClosed, drawableView !== view else { return }
        drawableView = view
        mediaPlayer.drawable = view
        applyScaling()
        startIfReady()
    }

    func setScalingMode(_ mode: VideoScalingMode) {
        guard !isClosed, mode != scalingMode else { return }
        scalingMode = mode
        applyScaling()
    }

    /// Called when the drawable's bounds change (rotation, safe-area or window changes).
    func drawableDidLayout() {
        applyScaling()
    }

    func play() {
        wantsPlayback = true
        startIfReady()
    }

    func togglePlayPause() {
        guard !isClosed, hasStarted else { return }
        if mediaPlayer.isPlaying {
            mediaPlayer.pause()
            isPlaying = false
        } else {
            mediaPlayer.play()
        }
    }

    func seek(to seconds: Double) {
        guard !isClosed, durationSeconds > 0, mediaPlayer.isSeekable, seconds.isFinite else { return }
        let clamped = min(max(seconds, 0), durationSeconds)
        mediaPlayer.position = Float(clamped / durationSeconds)
        positionSeconds = clamped
    }

    func selectAudioTrack(_ id: Int32) {
        guard !isClosed else { return }
        mediaPlayer.currentAudioTrackIndex = id
        refreshTracks()
    }

    func selectSubtitleTrack(_ id: Int32) {
        guard !isClosed else { return }
        mediaPlayer.currentVideoSubTitleIndex = id
        refreshTracks()
    }

    func refreshTracks() {
        guard !isClosed else { return }
        audioTracks = VLCPlaybackSupport.tracks(names: mediaPlayer.audioTrackNames, indexes: mediaPlayer.audioTrackIndexes)
        subtitleTracks = VLCPlaybackSupport.tracks(names: mediaPlayer.videoSubTitlesNames, indexes: mediaPlayer.videoSubTitlesIndexes)
        selectedAudioTrack = mediaPlayer.currentAudioTrackIndex
        selectedSubtitleTrack = mediaPlayer.currentVideoSubTitleIndex
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        onEvent = nil
        onTimeChanged = nil
        mediaPlayer.delegate = nil
        if hasStarted {
            mediaPlayer.stop()
        }
        mediaPlayer.drawable = nil
        mediaPlayer.media = nil
        drawableView = nil
        isPlaying = false
    }

    /// Fit: no crop and the default aspect ratio. Fill: crop the decoded frame to the drawable's
    /// aspect ratio so VLC's fit covers the whole view. `force` re-sends the crop, e.g. after VLC
    /// (re)creates its video output.
    private func applyScaling(force: Bool = false) {
        guard !isClosed, let view = drawableView else { return }
        let crop = VideoScalingGeometry.cropGeometry(mode: scalingMode, viewSize: view.bounds.size)
        guard force || crop != appliedCropGeometry else { return }
        appliedCropGeometry = crop
        if let crop {
            crop.withCString { mediaPlayer.videoCropGeometry = UnsafeMutablePointer(mutating: $0) }
        } else {
            mediaPlayer.videoCropGeometry = nil
            mediaPlayer.videoAspectRatio = nil
        }
    }

    private func startIfReady() {
        guard wantsPlayback, !hasStarted, !isClosed, drawableView != nil else { return }
        hasStarted = true
        mediaPlayer.play()
    }

    private func updateTimes() {
        if let milliseconds = mediaPlayer.time.value?.doubleValue, milliseconds.isFinite, milliseconds >= 0 {
            positionSeconds = milliseconds / 1000
        }
        if let milliseconds = mediaPlayer.media?.length.value?.doubleValue, milliseconds.isFinite, milliseconds > 0 {
            durationSeconds = milliseconds / 1000
        }
        isSeekable = mediaPlayer.isSeekable
    }

    private func reportReadyIfNeeded() {
        guard !didReportReady else { return }
        didReportReady = true
        refreshTracks()
        onEvent?(.ready)
    }

    fileprivate func handleStateChange() {
        guard !isClosed else { return }
        switch mediaPlayer.state {
        case .playing:
            isPlaying = true
            updateTimes()
            applyScaling(force: scalingMode == .fill)
            reportReadyIfNeeded()
        case .paused:
            isPlaying = false
        case .error:
            isPlaying = false
            onEvent?(.failed)
        case .ended:
            isPlaying = false
            updateTimes()
            onEvent?(.ended)
        case .stopped:
            isPlaying = false
        default:
            // Opening, buffering and elementary-stream additions: track lists may have changed.
            if didReportReady {
                refreshTracks()
            }
        }
    }

    fileprivate func handleTimeChange() {
        guard !isClosed else { return }
        updateTimes()
        if positionSeconds > 0 {
            reportReadyIfNeeded()
        }
        if didReportReady, audioTracks.isEmpty, subtitleTracks.isEmpty {
            refreshTracks()
        }
        onTimeChanged?()
    }
}

extension VLCPlaybackSession: VLCMediaPlayerDelegate {
    nonisolated func mediaPlayerStateChanged(_ aNotification: Notification) {
        Task { @MainActor [weak self] in
            self?.handleStateChange()
        }
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        Task { @MainActor [weak self] in
            self?.handleTimeChange()
        }
    }
}
