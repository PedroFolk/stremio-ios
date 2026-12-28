import SwiftUI

struct UpNextRail: View {
    let items: [WatchProgress]
    let onSelect: (WatchProgress) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Up Next")
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(items) { progress in
                        Button {
                            onSelect(progress)
                        } label: {
                            UpNextCard(progress: progress)
                                .frame(width: 260)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("upNext.card.\(progress.id)")
                    }
                }
                .padding(.horizontal, Theme.horizontalPadding)
            }
            .scrollIndicators(.hidden)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("upNext.rail")
        }
    }
}

#Preview {
    UpNextRail(items: SampleCatalog.seedProgress(now: Date())) { _ in }
        .background(Theme.canvas)
}
