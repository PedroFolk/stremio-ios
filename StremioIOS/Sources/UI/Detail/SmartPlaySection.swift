import SwiftUI

struct SmartPlaySection: View {
    let phase: TitleDetailModel.StreamPhase
    let result: SmartPlayResult
    let label: String
    var noSourceReason: NoSourceReason = .noPlayable
    let onPlay: (StreamSource) -> Void
    let onSwitch: () -> Void
    let onRetry: () -> Void

    private var isLoading: Bool {
        phase != .loaded
    }

    /// Quality badge of the recommended source plus its peer count, when known.
    private var bestBadge: String? {
        let parts = [result.bestBadge, result.bestRanked?.peerLabel].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        if !isLoading, result.best == nil {
            NoSafeSourceView(
                reason: noSourceReason,
                onRetry: onRetry,
                onShowSources: result.ranked.isEmpty ? nil : onSwitch
            )
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    if let best = result.best {
                        onPlay(best)
                    }
                } label: {
                    HStack(spacing: 8) {
                        if isLoading {
                            ProgressView()
                                .tint(Theme.onPrimary)
                            Text("Finding best source…")
                        } else {
                            Image(systemName: "play.fill")
                            Text(label)
                        }
                    }
                }
                .buttonStyle(.primaryCTAFullWidth)
                .disabled(isLoading || result.best == nil)
                .accessibilityIdentifier("detail.smartPlay")

                HStack(spacing: 10) {
                    if let badge = bestBadge {
                        Label(badge, systemImage: "sparkles")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                            .accessibilityIdentifier("detail.sourceBadge")
                    }
                    Spacer(minLength: 8)
                    if !isLoading {
                        Button(action: onSwitch) {
                            Text("Switch (\(result.ranked.count))")
                        }
                        .buttonStyle(GlassPillButtonStyle(horizontalPadding: 14, verticalPadding: 8))
                        .accessibilityIdentifier("detail.switchSource")
                    }
                }
            }
        }
    }
}

struct NoSafeSourceView: View {
    var reason: NoSourceReason = .noPlayable
    let onRetry: () -> Void
    /// Shown when there are ranked sources the user can still pick by hand (e.g. all 0 peers).
    var onShowSources: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "shield.lefthalf.filled")
                    .foregroundStyle(Theme.safe)
                    .accessibilityHidden(true)
                Text(reason.title)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .accessibilityIdentifier("detail.noSourceTitle")
            }
            Text(reason.message)
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("detail.noSourceReason")
            HStack(spacing: 10) {
                Button("Try again", action: onRetry)
                    .buttonStyle(GlassPillButtonStyle(horizontalPadding: 14, verticalPadding: 8))
                    .accessibilityIdentifier("detail.retry")
                if let onShowSources {
                    Button("Show sources", action: onShowSources)
                        .buttonStyle(GlassPillButtonStyle(horizontalPadding: 14, verticalPadding: 8))
                        .accessibilityIdentifier("detail.switchSource")
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("detail.noSource")
    }
}

#Preview {
    VStack(spacing: 30) {
        SmartPlaySection(
            phase: .loaded,
            result: SmartPlayEngine.rank(SampleCatalog.streams(for: "tt15239678"), rules: .default, privacy: .default),
            label: "Play",
            onPlay: { _ in },
            onSwitch: {},
            onRetry: {}
        )
        SmartPlaySection(phase: .loaded, result: .empty, label: "Play", noSourceReason: .p2pBlocked, onPlay: { _ in }, onSwitch: {}, onRetry: {})
    }
    .padding()
    .background(Theme.canvas)
}
