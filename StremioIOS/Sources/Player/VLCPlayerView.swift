import SwiftUI
import UIKit

/// The view VLC renders into. It always fills its container, keeps VLC's own video subviews
/// sized to it, and reports bounds changes so the scaling mode can be re-applied.
final class VLCDrawableView: UIView {
    var onBoundsChange: (@MainActor () -> Void)?

    private var lastBoundsSize: CGSize = .zero

    override func didAddSubview(_ subview: UIView) {
        super.didAddSubview(subview)
        subview.frame = bounds
        subview.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != lastBoundsSize else { return }
        lastBoundsSize = bounds.size
        onBoundsChange?()
    }
}

struct VLCVideoSurface: UIViewRepresentable {
    let session: VLCPlaybackSession

    func makeUIView(context: Context) -> VLCDrawableView {
        let view = VLCDrawableView()
        view.backgroundColor = .black
        view.clipsToBounds = true
        view.isUserInteractionEnabled = false
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        connect(view)
        return view
    }

    func updateUIView(_ view: VLCDrawableView, context: Context) {
        connect(view)
    }

    private func connect(_ view: VLCDrawableView) {
        let session = self.session
        view.onBoundsChange = { [weak session] in session?.drawableDidLayout() }
        session.attach(view)
    }
}

/// VLC playback with a SwiftUI controls overlay (play/pause, seek, times, tracks, close).
struct VLCPlayerView: View {
    @ObservedObject var session: VLCPlaybackSession
    let title: String
    let isLoading: Bool
    let onClose: () -> Void

    @State private var controlsVisible = true
    @State private var interaction = 0
    @State private var isScrubbing = false
    @State private var scrubPosition: Double = 0
    @State private var trackPicker: TrackPickerKind?
    @AppStorage(VideoScalingMode.storageKey) private var scalingMode: VideoScalingMode = .fit

    static let autoHideDelay: Duration = .seconds(3)

    init(session: VLCPlaybackSession, title: String, isLoading: Bool, onClose: @escaping () -> Void) {
        self.session = session
        self.title = title
        self.isLoading = isLoading
        self.onClose = onClose
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VLCVideoSurface(session: session)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            Color.clear
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .onTapGesture { toggleControls() }
            if isLoading {
                ProgressView()
                    .tint(.white)
                    .controlSize(.large)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("player.loading")
            }
            if controlsVisible {
                controls
                    .transition(.opacity)
            }
            if let trackPicker {
                trackPickerOverlay(trackPicker)
                    .transition(.opacity)
            }
        }
        .onAppear {
            session.setScalingMode(scalingMode)
        }
        .onChange(of: scalingMode) { _, mode in
            session.setScalingMode(mode)
        }
        .task(id: interaction) {
            await autoHideControls()
        }
        .onChange(of: session.isPlaying) { _, playing in
            if playing {
                interaction += 1
            } else {
                showControls()
            }
        }
        .onChange(of: session.positionSeconds) { _, position in
            if !isScrubbing {
                scrubPosition = position
            }
        }
        .accessibilityIdentifier("player.vlc")
    }

    private var controls: some View {
        VStack(spacing: 0) {
            topBar
            Spacer(minLength: 0)
            if !isLoading {
                Button {
                    session.togglePlayPause()
                    registerInteraction()
                } label: {
                    Image(systemName: session.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 30, weight: .semibold))
                }
                .buttonStyle(GlassCircleButtonStyle(size: 72))
                .accessibilityLabel(session.isPlaying ? "Pause" : "Play")
                .accessibilityIdentifier("player.vlc.playPause")
            }
            Spacer(minLength: 0)
            bottomBar
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background {
            LinearGradient(
                colors: [Color.black.opacity(0.65), .clear, .clear, Color.black.opacity(0.7)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button(action: onClose) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.glassCircle)
            .accessibilityLabel("Close player")
            .accessibilityIdentifier("player.close")

            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
                .lineLimit(1)

            Spacer(minLength: 8)

            Button {
                scalingMode = scalingMode.toggled
                registerInteraction()
            } label: {
                Image(systemName: scalingMode.toggleSystemImage)
            }
            .buttonStyle(.glassCircle)
            .accessibilityLabel(scalingMode.toggleAccessibilityLabel)
            .accessibilityIdentifier("player.vlc.scaling")

            if session.audioTracks.count > 1 {
                trackButton(.audio)
            }
            if session.subtitleTracks.count > 1 {
                trackButton(.subtitles)
            }
        }
    }

    private var bottomBar: some View {
        let duration = session.durationSeconds
        let position = isScrubbing ? scrubPosition : session.positionSeconds
        return HStack(spacing: 12) {
            Text(PlaybackTimeFormatter.string(from: position))
                .accessibilityIdentifier("player.vlc.elapsed")
            Slider(
                value: Binding(
                    get: { isScrubbing ? scrubPosition : session.positionSeconds },
                    set: { scrubPosition = $0 }
                ),
                in: 0...max(duration, 1),
                onEditingChanged: { editing in
                    if editing {
                        isScrubbing = true
                    } else {
                        session.seek(to: scrubPosition)
                        isScrubbing = false
                    }
                    registerInteraction()
                }
            )
            .tint(.white)
            .disabled(!session.isSeekable || duration <= 0)
            .accessibilityLabel("Playback position")
            .accessibilityIdentifier("player.vlc.seek")
            Text(PlaybackTimeFormatter.remainingString(position: position, duration: duration))
                .accessibilityIdentifier("player.vlc.remaining")
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.white)
    }

    private func trackButton(_ kind: TrackPickerKind) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.2)) { trackPicker = kind }
        } label: {
            Image(systemName: kind.systemImage)
        }
        .buttonStyle(.glassCircle)
        .accessibilityLabel(kind.title)
        .accessibilityIdentifier(kind.identifier)
    }

    private func trackPickerOverlay(_ kind: TrackPickerKind) -> some View {
        let isAudio = kind == .audio
        return TrackPickerOverlay(
            title: kind.title,
            tracks: isAudio ? session.audioTracks : session.subtitleTracks,
            selected: isAudio ? session.selectedAudioTrack : session.selectedSubtitleTrack,
            identifier: kind.identifier,
            onSelect: { id in
                if isAudio {
                    session.selectAudioTrack(id)
                } else {
                    session.selectSubtitleTrack(id)
                }
                closeTrackPicker()
            },
            onDismiss: closeTrackPicker
        )
    }

    private func closeTrackPicker() {
        withAnimation(.easeOut(duration: 0.2)) { trackPicker = nil }
        registerInteraction()
    }

    private func toggleControls() {
        if controlsVisible {
            withAnimation(.easeOut(duration: 0.2)) { controlsVisible = false }
        } else {
            showControls()
        }
    }

    private func showControls() {
        withAnimation(.easeOut(duration: 0.2)) { controlsVisible = true }
        interaction += 1
    }

    private func registerInteraction() {
        interaction += 1
    }

    private func autoHideControls() async {
        try? await Task.sleep(for: VLCPlayerView.autoHideDelay)
        guard !Task.isCancelled, controlsVisible, trackPicker == nil, session.isPlaying, !isScrubbing, !isLoading else { return }
        withAnimation(.easeOut(duration: 0.3)) { controlsVisible = false }
    }
}
