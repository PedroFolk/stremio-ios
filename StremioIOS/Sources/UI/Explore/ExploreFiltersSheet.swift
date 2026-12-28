import SwiftUI

struct ExploreFiltersSheet: View {
    static let accent = Color(hex: 0x0A84FF)

    @Binding var filter: ExploreFilter
    let resultCount: Int

    @Environment(\.dismiss) var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Filters & Sort")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Reset") {
                        filter.reset()
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Self.accent)
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("explore.filters.reset")
                }

                section("Sort By") {
                    ExploreOptionRow(
                        options: ExploreSort.allCases,
                        selection: $filter.sort,
                        identifierPrefix: "explore.sort",
                        title: { $0.title }
                    )
                }

                section("Release Window") {
                    ExploreOptionRow(
                        options: ExploreReleaseWindow.allCases,
                        selection: $filter.releaseWindow,
                        identifierPrefix: "explore.release",
                        title: { $0.title }
                    )
                }

                section("Minimum IMDb Rating") {
                    ExploreOptionRow(
                        options: ExploreMinimumRating.allCases,
                        selection: $filter.minimumRating,
                        identifierPrefix: "explore.rating",
                        title: { $0.title }
                    )
                }

                Toggle(isOn: $filter.only4K) {
                    Text("4K Cached Sources Only")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                }
                .tint(Theme.safe)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                .accessibilityIdentifier("explore.only4K")
            }
            .padding(.horizontal, Theme.horizontalPadding)
            .padding(.top, 24)
            .padding(.bottom, 12)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) {
            Button {
                dismiss()
            } label: {
                Text("Show \(resultCount) \(resultCount == 1 ? "Title" : "Titles")")
            }
            .buttonStyle(.primaryCTAFullWidth)
            .padding(.horizontal, Theme.horizontalPadding)
            .padding(.top, 8)
            .padding(.bottom, 12)
            .accessibilityIdentifier("explore.filters.apply")
        }
        .accessibilityIdentifier("explore.filtersSheet")
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
            content()
        }
    }
}

struct ExploreOptionRow<Option: Hashable & Identifiable>: View {
    let options: [Option]
    @Binding var selection: Option
    let identifierPrefix: String
    let title: (Option) -> String

    var body: some View {
        HStack(spacing: 6) {
            ForEach(options) { option in
                let isOn = option == selection
                Button {
                    selection = option
                } label: {
                    Text(title(option))
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(isOn ? Theme.onPrimary : Color(hex: 0xD1D1D6))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .padding(.horizontal, 2)
                        .background(
                            isOn ? Theme.primary : Color(hex: 0x242426),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
                .accessibilityIdentifier("\(identifierPrefix).\(option.id)")
            }
        }
    }
}

#Preview {
    Color.black
        .sheet(isPresented: .constant(true)) {
            ExploreFiltersSheet(filter: .constant(ExploreFilter()), resultCount: 9)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
                .glassSheetBackground()
        }
}
