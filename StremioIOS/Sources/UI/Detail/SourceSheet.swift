import SwiftUI

struct SourceSheet: View {
    let ranked: [RankedStream]
    let bestID: String?
    let onSelect: (StreamSource) -> Void

    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(ranked) { entry in
                        Button {
                            onSelect(entry.stream)
                        } label: {
                            SourceRow(entry: entry, isBest: entry.id == bestID)
                        }
                        .listRowBackground(Color.white.opacity(0.06))
                        .accessibilityIdentifier("source.row.\(entry.id)")
                    }
                } footer: {
                    Text("Ranked by your Smart Play rule. Sources blocked by HTTPS-only or Zero-P2P are hidden.")
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            .accessibilityIdentifier("source.sheet")
            .navigationTitle("Sources")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .accessibilityIdentifier("source.done")
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct SourceRow: View {
    let entry: RankedStream
    let isBest: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.badge.isEmpty ? "Unknown quality" : entry.badge)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                let detail = [entry.stream.addonName, entry.stream.name]
                    .compactMap { $0 }
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
                if !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
                if !entry.stream.displayText.isEmpty {
                    Text(entry.stream.displayText)
                        .font(.caption2)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            if isBest {
                Text("Best")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Theme.onPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Theme.primary, in: Capsule())
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

#Preview {
    Color.black
        .sheet(isPresented: .constant(true)) {
            let result = SmartPlayEngine.rank(SampleCatalog.streams(for: "tt15239678"), rules: .default, privacy: .default)
            SourceSheet(ranked: result.ranked, bestID: result.bestRanked?.id) { _ in }
                .presentationDetents([.medium, .large])
                .glassSheetBackground()
        }
}
