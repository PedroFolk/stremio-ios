import AVFoundation
import Combine
import Foundation

@MainActor
final class PlaybackController: ObservableObject {
    enum State: Equatable {
        case idle
        case loading
        case playing
        case failed(message: String, externalURL: URL?)
    }

    @Published private(set) var state: State = .idle

    let player = AVPlayer()
    let request: PlayerRequest

    private let store: ContinueWatchingStore
    private let rules: SmartPlayRules
    private let privacy: PrivacySettings
    private let subtitlePreference: SubtitlePreference?
    private var source: PlaybackSource?
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var notificationTokens: [NSObjectProtocol] = []
    private var pendingResume: Double?
    private var didPrepareItem = false
    private var isStopped = false

    init(
        request: PlayerRequest,
        store: ContinueWatchingStore,
        rules: SmartPlayRules,
        privacy: PrivacySettings,
        subtitles: SubtitlePreference? = nil
    ) {
        self.request = request
        self.store = store
        self.rules = rules
        self.privacy = privacy
        self.subtitlePreference = subtitles
    }

    func start() {
        guard state == .idle else { return }
        isStopped = false
        let source: PlaybackSource
        do {
            source = try PlaybackPreflight.source(for: request.stream, privacy: privacy)
        } catch {
            state = .failed(message: PlaybackErrorMessage.message(for: error), externalURL: nil)
            return
        }
        self.source = source
        state = .loading
        configureAudioSession()

        let existing = store.progress(for: request.metaId)
        pendingResume = ResumePolicy.resumePosition(for: existing, videoId: request.videoId)

        let asset = AVURLAsset(url: source.url, options: source.assetOptions)
        let item = AVPlayerItem(asset: asset)
        observe(item)
        player.replaceCurrentItem(with: item)
        addTimeObserver()
    }

    func stop() {
        guard !isStopped else { return }
        saveProgress()
        isStopped = true
        player.pause()
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        statusObservation?.invalidate()
        statusObservation = nil
        for token in notificationTokens {
            NotificationCenter.default.removeObserver(token)
        }
        notificationTokens.removeAll()
        player.replaceCurrentItem(with: nil)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func saveProgress() {
        guard !isStopped, let item = player.currentItem, didPrepareItem else { return }
        let position = player.currentTime().seconds
        let duration = item.duration.seconds
        guard let progress = request.watchProgress(positionSeconds: position, durationSeconds: duration) else { return }
        store.upsert(progress)
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }

    private func observe(_ item: AVPlayerItem) {
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] observed, _ in
            let status = observed.status
            let error = observed.error
            Task { @MainActor in
                self?.handle(status: status, error: error)
            }
        }
        let center = NotificationCenter.default
        notificationTokens.append(
            center.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main) { [weak self] note in
                let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                MainActor.assumeIsolated {
                    self?.fail(with: error)
                }
            }
        )
        notificationTokens.append(
            center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.saveProgress()
                }
            }
        )
    }

    private func addTimeObserver() {
        let interval = CMTime(seconds: ResumePolicy.progressSaveInterval, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.saveProgress()
            }
        }
    }

    private func handle(status: AVPlayerItem.Status, error: Error?) {
        guard !isStopped else { return }
        switch status {
        case .readyToPlay:
            guard !didPrepareItem, let item = player.currentItem else { return }
            didPrepareItem = true
            state = .playing
            if let resume = pendingResume {
                pendingResume = nil
                player.seek(to: CMTime(seconds: resume, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            }
            player.play()
            Task { await applyPreferredTracks(to: item) }
        case .failed:
            fail(with: error)
        default:
            break
        }
    }

    private func fail(with error: Error?) {
        guard !isStopped else { return }
        saveProgress()
        player.pause()
        let message = PlaybackErrorMessage.message(for: error)
        var externalURL: URL?
        if PlaybackErrorMessage.isFormatProblem(error) || ExternalPlayer.isLikelyUnsupportedByAVPlayer(request.stream) {
            externalURL = source?.url
        }
        state = .failed(message: message, externalURL: externalURL)
    }

    private func applyPreferredTracks(to item: AVPlayerItem) async {
        let asset = item.asset
        let preferred = rules.preferredLanguages
        var audioLanguage: String?

        if let audioGroup = try? await asset.loadMediaSelectionGroup(for: .audible) {
            let options = audioGroup.options
            if let index = MediaTrackSelector.preferredIndex(languages: options.map(\.languageTag), preferred: preferred) {
                item.select(options[index], in: audioGroup)
                audioLanguage = options[index].languageTag
            } else {
                audioLanguage = item.currentMediaSelection.selectedMediaOption(in: audioGroup)?.languageTag
            }
        }

        guard !isStopped, let legibleGroup = try? await asset.loadMediaSelectionGroup(for: .legible) else { return }
        let subtitles = AVMediaSelectionGroup.mediaSelectionOptions(
            from: legibleGroup.options,
            withoutMediaCharacteristics: [.containsOnlyForcedSubtitles]
        )
        let subtitlePreferred = subtitlePreference?.languages ?? preferred
        if let language = MediaTrackSelector.subtitleLanguage(audioLanguage: audioLanguage, preferred: subtitlePreferred),
           let index = MediaTrackSelector.preferredIndex(languages: subtitles.map(\.languageTag), preferred: [language]) {
            item.select(subtitles[index], in: legibleGroup)
        } else if legibleGroup.allowsEmptySelection {
            item.select(nil, in: legibleGroup)
        }
    }
}

extension AVMediaSelectionOption {
    var languageTag: String? {
        extendedLanguageTag ?? locale?.identifier
    }
}
