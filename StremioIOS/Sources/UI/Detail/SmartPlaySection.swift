import SwiftUI

struct SmartPlaySection: View {
    let phase: TitleDetailModel.StreamPhase
    let result: SmartPlayResult
    let label: String
    let onPlay: (StreamSource) -> Void
    let onSwitch: () -> Void
    let onRetry: () -> Void

    private var isLoading: Bool {
        phase != .loaded
    }

    var body: some View {
        if !isLoading, result.best == nil {
            NoSafeSourceView(onRetry: onRetry)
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
                    if let badge = result.bestBadge, !badge.isEmpty {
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
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "shield.lefthalf.filled")
                    .foregroundStyle(Theme.safe)
                    .accessibilityHidden(true)
                Text("No safe source found")
                    .font(.headline)
                    .foregroundStyle(.white)
            }
            Text("None of the sources from your add-ons pass your current Smart Play and privacy rules. Try another episode, add an add-on, or review Rules & Privacy.")
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Button("Try again", action: onRetry)
                .buttonStyle(GlassPillButtonStyle(horizontalPadding: 14, verticalPadding: 8))
                .accessibilityIdentifier("detail.retry")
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
        SmartPlaySection(phase: .loaded, result: .empty, label: "Play", onPlay: { _ in }, onSwitch: {}, onRetry: {})
    }
    .padding()
    .background(Theme.canvas)
}
