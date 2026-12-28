import SwiftUI

struct LibraryView: View {
    @Binding var path: [AppRoute]

    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Library")
                    .font(.largeTitle.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, Theme.horizontalPadding)
                    .padding(.top, 12)
                    .accessibilityAddTraits(.isHeader)

                if model.libraryItems.isEmpty {
                    EmptyStateView(
                        systemImage: "bookmark",
                        title: "Your library is empty",
                        message: "Tap + Library on any title to save it here."
                    )
                    .padding(.top, 80)
                    .accessibilityIdentifier("library.empty")
                } else {
                    PosterGrid(items: model.libraryItems, identifierPrefix: "library.item") { item in
                        path.append(.title(item))
                    }
                    .padding(.horizontal, Theme.horizontalPadding)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("library.grid")
                }
            }
            .padding(.bottom, Theme.dockClearance)
        }
        .scrollIndicators(.hidden)
        .background(Theme.canvas)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("library.view")
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            model.refreshLibrary()
        }
    }
}

struct EmptyStateView: View {
    let systemImage: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Theme.secondaryText)
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 32)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    let model = AppModel.preview()
    return NavigationStack {
        LibraryView(path: .constant([]))
    }
    .environmentObject(model)
}
