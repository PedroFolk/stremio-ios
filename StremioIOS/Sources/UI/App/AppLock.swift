import Foundation
import LocalAuthentication

@MainActor
final class AppLock: ObservableObject {
    @Published private(set) var isLocked: Bool
    @Published private(set) var isAuthenticating = false

    init(locked: Bool) {
        isLocked = locked
    }

    func lock(ifEnabled enabled: Bool) {
        guard enabled, !isAuthenticating else { return }
        isLocked = true
    }

    func release() {
        isLocked = false
    }

    func unlock() {
        guard isLocked, !isAuthenticating else { return }
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            isLocked = false
            return
        }
        isAuthenticating = true
        Task { [weak self] in
            let success = (try? await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: "Unlock Stremio and your add-on configuration."
            )) ?? false
            guard let self else { return }
            self.isAuthenticating = false
            if success {
                self.isLocked = false
            }
        }
    }
}
