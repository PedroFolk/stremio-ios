import AVFoundation
import Combine
import Foundation

@MainActor
final class PlaybackController: ObservableObject {
    enum State: Equatable {
        case idle
        /// Torrent only: waiting for the local engine to fetch metadata from peers.
        case connecting
        case loading
        case playing
        case failed(message: String, externalURL: URL?)
    }

    /// Notified after each local progress save; `force` is true when playback stops, ends
    /// or fails, so observers can bypass throttling and record the final position.
    typealias ProgressSaveHandler = @MainActor (_ progress: WatchProgress, _ force: Bool) -> Void

    static let connectingMessage = "Connecting to peers..."
    static let vlcFailureMessage = "This stream couldn't be opened. Try another source."

    @Published private(set) var state: State = .idle
    /// Engine for the current stream. Known up front for direct URLs; for torrents it is
    /// decided once the engine returns the local URL (nil while connecting).
    @Published private(set) var engine: PlayerEngine?
    @Published private(set) var vlcSession: VLCPlaybackSession?

    let player = AVPlayer()
    let request: PlayerRequest
    let isTorrent: Bool

    /// The in-flight torrent start, exposed for tests.
    private(set) var startTask: Task<Void, Never>?

    private let store: ContinueWatchingStore
    private let rules: SmartPlayRules
    private let privacy: PrivacySettings
    private let credentials: ProxyCredentials?
    private let torrentService: TorrentStreamServicing
    private let torrentLease: TorrentEngineLease
    private let subtitlePreference: SubtitlePreference?
    private let onProgressSaved: ProgressSaveHandler?
    private var source: PlaybackSource?
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var notificationTokens: [NSObjectProtocol] = []
    private var pendingResume: Double?
    private var didPrepareItem = false
    private var isStopped = false
    private var lastVLCProgressSave: Date?

    init(
        request: PlayerRequest,
        store: ContinueWatchingStore,
        rules: SmartPlayRules,
        privacy: PrivacySettings,
        credentials: ProxyCredentials? = nil,
        torrentService: TorrentStreamServicing = TorrentStreamService.shared,
        subtitles: SubtitlePreference? = nil,
        onProgressSaved: ProgressSaveHandler? = nil
    ) {
        self.request = request
        self.store = store
        self.rules = rules
        self.privacy = privacy
        self.credentials = credentials
        self.torrentService = torrentService
        self.torrentLease = TorrentEngineLease(service: torrentService)
        self.subtitlePreference = subtitles
        self.onProgressSaved = onProgressSaved
        let isTorrent = request.stream.needsTorrentEngine
        self.isTorrent = isTorrent
        if !isTorrent {
            engine = PlayerEngineSelector.engine(for: request.stream, resolvedURL: request.stream.playbackURL, isTorrent: false)
        }
    }

    func start() {
        guard state == .idle else { return }
        isStopped = false
        if isTorrent {
            startTorrent()
            return
        }
        let source: PlaybackSource
        do {
            source = try PlaybackPreflight.source(for: request.stream, privacy: privacy)
        } catch {
            state = .failed(message: PlaybackErrorMessage.message(for: error), externalURL: nil)
            return
        }
        begin(with: source)
    }

    func stop() {
        guard !isStopped else { return }
        saveProgress(isFinal: true)
        isStopped = true
        startTask?.cancel()
        startTask = nil
        torrentLease.end()
        vlcSession?.close()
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

    func saveProgress(isFinal: Bool = false) {
        guard !isStopped, didPrepareItem else { return }
        switch engine {
        case .vlcKit?:
            guard let session = vlcSession, !session.isClosed else { return }
            save(position: session.positionSeconds, duration: session.durationSeconds, isFinal: isFinal)
        case .avPlayer?, nil:
            guard let item = player.currentItem else { return }
            save(position: player.currentTime().seconds, duration: item.duration.seconds, isFinal: isFinal)
        }
    }

    private func save(position: Double, duration: Double, isFinal: Bool) {
        guard let progress = request.watchProgress(positionSeconds: position, durationSeconds: duration) else { return }
        store.upsert(progress)
        onProgressSaved?(progress, isFinal)
    }

    // MARK: - Torrent

    private func startTorrent() {
        let torrentRequest: TorrentStreamRequest
        do {
            torrentRequest = try TorrentStreamRequest.make(stream: request.stream, privacy: privacy, credentials: credentials)
        } catch {
            state = .failed(message: PlaybackErrorMessage.message(for: error), externalURL: nil)
            return
        }
        state = .connecting
        torrentLease.begin()
        let service = torrentService
        startTask = Task { [weak self] in
            do {
                let url = try await service.start(torrentRequest)
                guard let self else {
                    // The controller went away while connecting; don't leave the engine running.
                    service.stop()
                    return
                }
                self.torrentDidResolve(url)
            } catch {
                self?.torrentDidFail(error)
            }
        }
    }

    private func torrentDidResolve(_ url: URL) {
        startTask = nil
        guard !isStopped, !Task.isCancelled else {
            // The user closed while start was pending and the engine still produced a stream.
            torrentService.stop()
            return
        }
        let source: PlaybackSource
        do {
            source = try PlaybackPreflight.torrentSource(for: url, privacy: privacy)
        } catch {
            torrentLease.end()
            state = .failed(message: PlaybackErrorMessage.message(for: error), externalURL: nil)
            return
        }
        begin(with: source)
    }

    private func torrentDidFail(_ error: Error) {
        startTask = nil
        // After stop() the engine is already stopped and the failure is just the cancellation.
        guard !isStopped else { return }
        torrentLease.end()
        state = .failed(message: PlaybackErrorMessage.message(for: error), externalURL: nil)
    }

    // MARK: - Playback

    private func begin(with source: PlaybackSource) {
        self.source = source
        state = .loading
        configureAudioSession()

        let existing = store.progress(for: request.metaId)
        pendingResume = ResumePolicy.resumePosition(for: existing, videoId: request.videoId)

        let selected = PlayerEngineSelector.engine(for: request.stream, resolvedURL: source.url, isTorrent: isTorrent)
        engine = selected
        switch selected {
        case .avPlayer:
            startAVPlayer(with: source)
        case .vlcKit:
            startVLC(with: source)
        }
    }

    private func startAVPlayer(with source: PlaybackSource) {
        let asset = AVURLAsset(url: source.url, options: source.assetOptions)
        let item = AVPlayerItem(asset: asset)
        observe(item)
        player.replaceCurrentItem(with: item)
        addTimeObserver()
    }

    private func startVLC(with source: PlaybackSource) {
        let session = VLCPlaybackSession(url: source.url, headers: source.headers, startAt: pendingResume)
        pendingResume = nil
        session.onEvent = { [weak self] event in
            self?.handleVLC(event)
        }
        session.onTimeChanged = { [weak self] in
            self?.vlcTimeChanged()
        }
        vlcSession = session
        // Playback begins as soon as the video surface attaches its drawable.
        session.play()
    }

    private func handleVLC(_ event: VLCPlaybackSession.Event) {
        guard !isStopped else { return }
        switch event {
        case .ready:
            guard state == .loading else { return }
            didPrepareItem = true
            state = .playing
        case .failed:
            failVLC()
        case .ended:
            if let session = vlcSession, didPrepareItem {
                save(position: session.durationSeconds, duration: session.durationSeconds, isFinal: true)
            }
        }
    }

    private func vlcTimeChanged() {
        guard !isStopped, state == .playing else { return }
        let now = Date()
        if let last = lastVLCProgressSave, now.timeIntervalSince(last) < ResumePolicy.progressSaveInterval {
            return
        }
        lastVLCProgressSave = now
        saveProgress()
    }

    private func failVLC() {
        guard !isStopped else { return }
        if case .failed = state { return }
        saveProgress(isFinal: true)
        vlcSession?.close()
        torrentLease.end()
        state = .failed(message: PlaybackController.vlcFailureMessage, externalURL: isTorrent ? nil : source?.url)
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
                    self?.saveProgress(isFinal: true)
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
        saveProgress(isFinal: true)
        player.pause()
        let message = PlaybackErrorMessage.message(for: error)
        var externalURL: URL?
        if isTorrent {
            // The loopback URL dies with the engine; external players can't use it.
            torrentLease.end()
        } else if PlaybackErrorMessage.isFormatProblem(error) || ExternalPlayer.isLikelyUnsupportedByAVPlayer(request.stream) {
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

/// Tracks whether this player started the torrent engine, so it is stopped exactly once
/// on close/error, and also when the controller is deallocated without an explicit stop.
final class TorrentEngineLease {
    private let service: TorrentStreamServicing
    private(set) var isActive = false

    init(service: TorrentStreamServicing) {
        self.service = service
    }

    func begin() {
        isActive = true
    }

    func end() {
        guard isActive else { return }
        isActive = false
        service.stop()
    }

    deinit {
        if isActive {
            service.stop()
        }
    }
}

extension AVMediaSelectionOption {
    var languageTag: String? {
        extendedLanguageTag ?? locale?.identifier
    }
}
