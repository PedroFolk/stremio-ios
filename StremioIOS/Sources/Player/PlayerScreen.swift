import SwiftUI

struct PlayerScreen: View {
    @StateObject var controller: PlaybackController
    @State var showsFallbackClose = false

    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) var scenePhase

    init(
        request: PlayerRequest,
        store: ContinueWatchingStore,
        rules: SmartPlayRules,
        privacy: PrivacySettings,
        subtitles: SubtitlePreference? = nil
    ) {
        _controller = StateObject(
            wrappedValue: PlaybackController(request: request, store: store, rules: rules, privacy: privacy, subtitles: subtitles)
        )
    }

    private var isShowingPlayback: Bool {
        if case .failed = controller.state {
            return false
        }
        return true
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch controller.state {
            case .failed(let message, let externalURL):
                PlayerErrorView(request: controller.request, message: message, externalURL: externalURL) {
                    dismiss()
                }
            case .idle, .loading, .playing:
                PlayerView(player: controller.player) {
                    dismiss()
                } onPresentationFailed: {
                    showsFallbackClose = true
                }
                .ignoresSafeArea()
                if controller.state != .playing {
                    ProgressView()
                        .tint(.white)
                        .controlSize(.large)
                        .accessibilityIdentifier("player.loading")
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            if showsFallbackClose, isShowingPlayback {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.glassCircle)
                .accessibilityLabel("Close player")
                .accessibilityIdentifier("player.fallbackClose")
                .padding(16)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.view")
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .onAppear {
            OrientationLock.shared.lockLandscape()
            controller.start()
        }
        .onDisappear {
            controller.stop()
            OrientationLock.shared.restore()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                controller.saveProgress()
            }
        }
    }
}

struct PlayerErrorView: View {
    let request: PlayerRequest
    let message: String
    let externalURL: URL?
    let onClose: () -> Void

    @Environment(\.openURL) var openURL

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 44))
                .foregroundStyle(Theme.warning)
                .accessibilityHidden(true)
            Text("Can't play this source")
                .font(.title3.bold())
                .foregroundStyle(.white)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
                .accessibilityIdentifier("player.error")
            if let externalURL {
                HStack(spacing: 12) {
                    ForEach(ExternalPlayer.allCases) { external in
                        if let link = external.link(for: externalURL) {
                            Button("Open in \(external.displayName)") {
                                openURL(link)
                            }
                            .buttonStyle(.glassPill)
                            .accessibilityIdentifier("player.external.\(external.rawValue)")
                        }
                    }
                }
                .padding(.top, 4)
            }
            Button("Back to \(request.name)", action: onClose)
                .buttonStyle(.primaryCTA)
                .padding(.top, 8)
                .accessibilityIdentifier("player.errorClose")
        }
    }
}
