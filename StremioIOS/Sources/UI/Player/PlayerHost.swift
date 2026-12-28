import SwiftUI

struct PlayerHost: View {
    let request: PlayerRequest

    @EnvironmentObject var model: AppModel

    var body: some View {
        if model.isUITesting {
            PlaceholderPlayerView(request: request)
        } else {
            PlayerScreen(
                request: request,
                store: model.continueWatching,
                rules: model.settings.smartPlayRules,
                privacy: model.settings.privacySettings,
                credentials: model.settings.proxyCredentials,
                subtitles: model.settings.defaultSubtitles,
                onProgressSaved: { [model = self.model] progress, force in
                    model.progressSaved(progress, forcePush: force)
                }
            )
        }
    }
}

struct PlaceholderPlayerView: View {
    let request: PlayerRequest

    @Environment(\.dismiss) var dismiss

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "play.rectangle.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(.white.opacity(0.9))
                    .accessibilityHidden(true)
                Text(request.name)
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                if let label = request.episodeLabel {
                    Text(label)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                }
                Text(request.stream.displayText)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }
        }
        .overlay(alignment: .topLeading) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.glassCircle)
            .accessibilityLabel("Close player")
            .accessibilityIdentifier("player.close")
            .padding(16)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.view")
        .preferredColorScheme(.dark)
    }
}

#Preview {
    PlayerHost(
        request: PlayerRequest(
            metaId: SampleCatalog.severance.id,
            type: "series",
            name: "Severance",
            poster: nil,
            background: nil,
            videoId: "tt11280740:2:4",
            season: 2,
            episode: 4,
            stream: SampleCatalog.streams(for: "tt11280740:2:4")[1]
        )
    )
    .environmentObject(AppModel.preview())
}
