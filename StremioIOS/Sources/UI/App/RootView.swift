import SwiftUI

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var lock: AppLock

    @Environment(\.scenePhase) var scenePhase

    @State var tab: AppTab = .home
    @State var homePath: [AppRoute] = []
    @State var explorePath: [AppRoute] = []
    @State var libraryPath: [AppRoute] = []
    @State var profilePath: [AppRoute] = []

    private var showsDock: Bool {
        switch tab {
        case .home: return homePath.isEmpty
        case .explore: return explorePath.isEmpty
        case .library: return libraryPath.isEmpty
        case .profile: return profilePath.isEmpty
        }
    }

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            switch tab {
            case .home:
                tabStack(path: $homePath) { HomeView(path: $homePath) }
            case .explore:
                tabStack(path: $explorePath) { ExploreView(path: $explorePath) }
            case .library:
                tabStack(path: $libraryPath) { LibraryView(path: $libraryPath) }
            case .profile:
                tabStack(path: $profilePath) { ProfileView(path: $profilePath) }
            }
        }
        .overlay(alignment: .bottom) {
            if showsDock {
                GlassTabDock(selection: $tab, onReselect: popToRoot)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 6)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: showsDock)
        .overlay {
            if lock.isLocked {
                LockScreenView(isAuthenticating: lock.isAuthenticating, onUnlock: lock.unlock)
            }
        }
        .fullScreenCover(item: $model.playerRequest, onDismiss: {
            OrientationLock.shared.restore()
            model.refreshProgress()
        }) { request in
            PlayerHost(request: request)
                .environmentObject(model)
        }
        .task {
            lock.unlock()
            await model.loadHomeIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                lock.lock(ifEnabled: model.settings.privacySettings.faceIDLock && !model.isUITesting)
            case .active:
                lock.unlock()
            default:
                break
            }
        }
        .preferredColorScheme(.dark)
    }

    private func tabStack<Content: View>(path: Binding<[AppRoute]>, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack(path: path) {
            content()
                .navigationDestination(for: AppRoute.self) { route in
                    destination(for: route)
                }
        }
    }

    @ViewBuilder
    private func destination(for route: AppRoute) -> some View {
        switch route {
        case .title(let item):
            TitleDetailView(item: item, app: model)
        case .rules:
            RulesSettingsView(settings: model.settings)
        }
    }

    private func popToRoot(_ tab: AppTab) {
        switch tab {
        case .home: homePath.removeAll()
        case .explore: explorePath.removeAll()
        case .library: libraryPath.removeAll()
        case .profile: profilePath.removeAll()
        }
    }
}

#Preview {
    let model = AppModel.preview()
    return RootView(lock: model.lock)
        .environmentObject(model)
}
