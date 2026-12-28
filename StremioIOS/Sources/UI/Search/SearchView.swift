import SwiftUI

struct SearchView: View {
    @Binding var path: [AppRoute]

    @EnvironmentObject var model: AppModel
    @FocusState var isFieldFocused: Bool

    private var trimmedQuery: String {
        model.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Search")
                    .font(.largeTitle.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, Theme.horizontalPadding)
                    .padding(.top, 12)
                    .accessibilityAddTraits(.isHeader)

                SearchField(text: $model.searchQuery, isFocused: $isFieldFocused)
                    .padding(.horizontal, Theme.horizontalPadding)

                content
            }
            .padding(.bottom, Theme.dockClearance)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.canvas)
        .toolbar(.hidden, for: .navigationBar)
    }

    @ViewBuilder
    private var content: some View {
        if trimmedQuery.isEmpty {
            EmptyStateView(
                systemImage: "magnifyingglass",
                title: "Search your add-ons",
                message: "Movies and series from every enabled add-on."
            )
            .padding(.top, 60)
        } else if model.isSearching && model.searchResults.isEmpty {
            ProgressView()
                .tint(.white)
                .frame(maxWidth: .infinity)
                .padding(.top, 60)
        } else if model.searchResults.isEmpty {
            EmptyStateView(
                systemImage: "film.stack",
                title: "No results",
                message: "Nothing matched “\(trimmedQuery)”."
            )
            .padding(.top, 60)
        } else {
            PosterGrid(items: model.searchResults, identifierPrefix: "search.item") { item in
                path.append(.title(item))
            }
            .padding(.horizontal, Theme.horizontalPadding)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("search.results")
        }
    }
}

struct SearchField: View {
    @Binding var text: String
    var isFocused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.secondaryText)
                .accessibilityHidden(true)
            TextField("Movies, series…", text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .foregroundStyle(.white)
                .focused(isFocused)
                .accessibilityIdentifier("search.field")
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.secondaryText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
                .accessibilityIdentifier("search.clear")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .liquidGlass(in: Capsule())
    }
}

#Preview {
    let model = AppModel.preview()
    return NavigationStack {
        SearchView(path: .constant([]))
    }
    .environmentObject(model)
}
