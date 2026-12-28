import SwiftUI
import UIKit

/// The UIView VLC renders into.
struct VLCVideoSurface: UIViewRepresentable {
    let session: VLCPlaybackSession

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        view.clipsToBounds = true
        view.isUserInteractionEnabled = false
        session.attach(view)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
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

            if session.audioTracks.count > 1 {
                trackMenu(
                    systemImage: "speaker.wave.2.fill",
                    label: "Audio track",
                    identifier: "player.vlc.audio",
                    tracks: session.audioTracks,
                    selected: session.selectedAudioTrack
                ) { session.selectAudioTrack($0) }
            }
            if session.subtitleTracks.count > 1 {
                trackMenu(
                    systemImage: "captions.bubble.fill",
                    label: "Subtitles",
                    identifier: "player.vlc.subtitles",
                    tracks: session.subtitleTracks,
                    selected: session.selectedSubtitleTrack
                ) { session.selectSubtitleTrack($0) }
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

    private func trackMenu(
        systemImage: String,
        label: String,
        identifier: String,
        tracks: [VLCTrack],
        selected: Int32,
        select: @escaping (Int32) -> Void
    ) -> some View {
        Menu {
            ForEach(tracks) { track in
                Button {
                    select(track.id)
                    registerInteraction()
                } label: {
                    if track.id == selected {
                        Label(track.name, systemImage: "checkmark")
                    } else {
                        Text(track.name)
                    }
                }
            }
        } label: {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .contentShape(Circle())
                .liquidGlass(in: Circle())
        }
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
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
        guard !Task.isCancelled, controlsVisible, session.isPlaying, !isScrubbing, !isLoading else { return }
        withAnimation(.easeOut(duration: 0.3)) { controlsVisible = false }
    }
}
