import SwiftUI

struct ExploreView: View {
    @Binding var path: [AppRoute]

    @EnvironmentObject var model: AppModel
    @FocusState var isFieldFocused: Bool
    @State var isShowingFilters = false

    private var trimmedQuery: String {
        model.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var source: [CatalogItem] {
        ExploreFilterEngine.searchSource(query: trimmedQuery, remote: model.searchResults, local: model.trending)
    }

    var body: some View {
        let source = self.source
        let results = ExploreFilterEngine.apply(model.exploreFilter, to: source)

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                    .padding(.horizontal, Theme.horizontalPadding)
                    .padding(.top, 12)

                SearchField(
                    text: $model.searchQuery,
                    isFocused: $isFieldFocused,
                    placeholder: "Search movies, series, genres..."
                )
                .padding(.horizontal, Theme.horizontalPadding)

                Picker("Type", selection: $model.exploreFilter.mediaType) {
                    ForEach(ExploreMediaType.allCases) { type in
                        Text(type.title).tag(type)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, Theme.horizontalPadding)
                .accessibilityIdentifier("explore.segment")

                genrePills(source: source)

                summary(count: results.count)
                    .padding(.horizontal, Theme.horizontalPadding)

                content(source: source, results: results)
            }
            .padding(.bottom, Theme.dockClearance)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.canvas)
        .toolbar(.hidden, for: .navigationBar)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("explore.view")
        .sheet(isPresented: $isShowingFilters) {
            ExploreFiltersSheet(filter: $model.exploreFilter, resultCount: results.count)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
                .glassSheetBackground()
        }
        .task {
            if model.trending.isEmpty && !model.isLoadingHome {
                await model.loadHomeIfNeeded()
            }
        }
    }

    private var header: some View {
        let count = model.exploreFilter.activeFilterCount
        return HStack(alignment: .center) {
            Text("Explore")
                .font(.largeTitle.bold())
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            Button {
                isShowingFilters = true
            } label: {
                Label(count > 0 ? "Filters (\(count))" : "Filters", systemImage: "line.3.horizontal.decrease")
            }
            .buttonStyle(ExploreChipStyle(isSelected: count > 0, usesGlass: true))
            .accessibilityIdentifier("explore.filters")
        }
    }

    private func genrePills(source: [CatalogItem]) -> some View {
        let selected = model.exploreFilter.genre
        let genres = ExploreFilterEngine.genres(in: source, selected: selected)
        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(genres, id: \.self) { genre in
                    let isAll = genre == ExploreFilterEngine.allGenresLabel
                    let isOn = isAll ? selected == nil : selected.map { ExploreFilterEngine.isSameGenre($0, genre) } ?? false
                    Button(genre) {
                        model.exploreFilter.genre = isAll ? nil : genre
                    }
                    .buttonStyle(ExploreChipStyle(isSelected: isOn, usesGlass: false))
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                    .accessibilityIdentifier("explore.genre.\(genre)")
                }
            }
            .padding(.horizontal, Theme.horizontalPadding)
        }
        .scrollIndicators(.hidden)
    }

    private func summary(count: Int) -> some View {
        let filter = model.exploreFilter
        return HStack(spacing: 8) {
            Text(summaryText(count: count, sort: filter.sort))
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
                .accessibilityIdentifier("explore.count")
            if model.isSearching && !trimmedQuery.isEmpty && count > 0 {
                ProgressView()
                    .controlSize(.mini)
                    .tint(Theme.secondaryText)
            }
            Spacer(minLength: 8)
            if filter.hasActiveSelection {
                Button("Clear") {
                    model.exploreFilter.reset()
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(ExploreFiltersSheet.accent)
                .buttonStyle(.plain)
                .accessibilityIdentifier("explore.clear")
            }
        }
    }

    private func summaryText(count: Int, sort: ExploreSort) -> String {
        let base = "\(count) \(count == 1 ? "title" : "titles")"
        return sort == .trending ? base : "\(base) · Sorted by \(sort.title)"
    }

    @ViewBuilder
    private func content(source: [CatalogItem], results: [CatalogItem]) -> some View {
        if source.isEmpty && (trimmedQuery.isEmpty ? model.isLoadingHome : model.isSearching) {
            ProgressView()
                .tint(.white)
                .frame(maxWidth: .infinity)
                .padding(.top, 60)
        } else if source.isEmpty && !trimmedQuery.isEmpty {
            EmptyStateView(
                systemImage: "film.stack",
                title: "No results",
                message: "Nothing matched “\(trimmedQuery)”."
            )
            .padding(.top, 40)
        } else if results.isEmpty {
            Text("No titles match these filters.")
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
                .accessibilityIdentifier("explore.empty")
        } else {
            ExplorePosterGrid(items: results, identifierPrefix: "search.item") { item in
                isFieldFocused = false
                path.append(.title(item))
            }
            .padding(.horizontal, Theme.horizontalPadding)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("search.results")
        }
    }
}

struct ExplorePosterGrid: View {
    let items: [CatalogItem]
    let identifierPrefix: String
    let onSelect: (CatalogItem) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: 3)

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            ForEach(items) { item in
                Button {
                    onSelect(item)
                } label: {
                    ExplorePosterTile(item: item)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("\(identifierPrefix).\(item.id)")
            }
        }
    }
}

struct ExplorePosterTile: View {
    let item: CatalogItem

    private var metaLine: String? {
        var parts: [String] = []
        if let year = item.year {
            parts.append(String(year))
        }
        if let rating = ExploreFilterEngine.rating(of: item) {
            parts.append("★ " + String(format: "%.1f", rating))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        ArtworkView(url: item.posterURL, seed: item.id)
            .aspectRatio(Theme.posterAspect, contentMode: .fit)
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.4),
                        .init(color: .black.opacity(0.8), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    if let metaLine {
                        Text(metaLine)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.white.opacity(0.62))
                            .lineLimit(1)
                    }
                    Text(item.name)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 10)
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.posterRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.posterRadius, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 1)
            }
            .contentShape(Rectangle())
    }
}

struct ExploreChipStyle: ButtonStyle {
    let isSelected: Bool
    var usesGlass = false

    func makeBody(configuration: Configuration) -> some View {
        chip(configuration.label)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }

    @ViewBuilder
    private func chip(_ label: Configuration.Label) -> some View {
        let styled = label
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(isSelected ? Theme.onPrimary : Color.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .contentShape(Capsule())
        if isSelected {
            styled.background(Theme.primary, in: Capsule())
        } else if usesGlass {
            styled.liquidGlass(in: Capsule())
        } else {
            styled
                .background(Theme.surface, in: Capsule())
                .overlay {
                    Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1)
                }
        }
    }
}

#Preview {
    let model = AppModel.preview()
    return NavigationStack {
        ExploreView(path: .constant([]))
    }
    .environmentObject(model)
    .task { await model.loadHomeIfNeeded() }
}
