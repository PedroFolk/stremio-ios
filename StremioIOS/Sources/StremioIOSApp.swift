import SwiftUI

@main
struct StremioIOSApp: App {
    @StateObject private var model = AppModel(environment: .current)

    var body: some Scene {
        WindowGroup {
            RootView(lock: model.lock)
                .environmentObject(model)
                .preferredColorScheme(.dark)
        }
    }
}
