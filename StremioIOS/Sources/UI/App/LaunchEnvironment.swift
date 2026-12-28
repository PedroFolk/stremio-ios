import Foundation

struct LaunchEnvironment {
    static let uiTestingArgument = "--ui-testing"
    static let uiTestingSuite = "uitesting"
    static let seededDefaultAddonKey = "didSeedDefaultAddon"

    let isUITesting: Bool
    let defaults: UserDefaults
    let secureStore: SecureStore
    let storageDirectory: URL?

    static var current: LaunchEnvironment {
        ProcessInfo.processInfo.arguments.contains(uiTestingArgument) ? .uiTesting() : .live()
    }

    static func live() -> LaunchEnvironment {
        LaunchEnvironment(isUITesting: false, defaults: .standard, secureStore: KeychainStore(), storageDirectory: nil)
    }

    static func uiTesting() -> LaunchEnvironment {
        let defaults = UserDefaults(suiteName: uiTestingSuite) ?? .standard
        defaults.removePersistentDomain(forName: uiTestingSuite)
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("uitesting-\(UUID().uuidString)", isDirectory: true)
        return LaunchEnvironment(
            isUITesting: true,
            defaults: defaults,
            secureStore: InMemorySecureStore(),
            storageDirectory: directory
        )
    }
}
