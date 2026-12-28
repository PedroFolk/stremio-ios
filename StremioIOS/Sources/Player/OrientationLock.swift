import UIKit

@MainActor
final class OrientationLock {
    enum Mode: Equatable {
        case free
        case landscape
    }

    static let shared = OrientationLock(
        defaultMask: OrientationLock.defaultMask(for: UIDevice.current.userInterfaceIdiom),
        apply: OrientationLock.applyToActiveScene
    )

    let defaultMask: UIInterfaceOrientationMask
    private(set) var mode: Mode = .free
    private let apply: (UIInterfaceOrientationMask) -> Void

    init(defaultMask: UIInterfaceOrientationMask, apply: @escaping (UIInterfaceOrientationMask) -> Void) {
        self.defaultMask = defaultMask
        self.apply = apply
    }

    var mask: UIInterfaceOrientationMask {
        OrientationLock.mask(for: mode, defaultMask: defaultMask)
    }

    func lockLandscape() {
        guard mode != .landscape else { return }
        mode = .landscape
        apply(OrientationLock.requestedOrientations(for: mode, defaultMask: defaultMask))
    }

    func restore() {
        guard mode != .free else { return }
        mode = .free
        apply(OrientationLock.requestedOrientations(for: mode, defaultMask: defaultMask))
    }

    static func defaultMask(for idiom: UIUserInterfaceIdiom) -> UIInterfaceOrientationMask {
        idiom == .pad ? .all : .allButUpsideDown
    }

    static func mask(for mode: Mode, defaultMask: UIInterfaceOrientationMask) -> UIInterfaceOrientationMask {
        switch mode {
        case .free: return defaultMask
        case .landscape: return .landscape
        }
    }

    static func requestedOrientations(for mode: Mode, defaultMask: UIInterfaceOrientationMask) -> UIInterfaceOrientationMask {
        switch mode {
        case .landscape: return .landscape
        // Restore to the full supported mask rather than forcing portrait, so iPad (and
        // iPhone held in landscape) isn't yanked to portrait after playback. The
        // supported-orientations mask then governs further rotation.
        case .free: return defaultMask
        }
    }

    private static func applyToActiveScene(_ orientations: UIInterfaceOrientationMask) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return }
        for window in scene.windows {
            var controller = window.rootViewController
            while let current = controller {
                current.setNeedsUpdateOfSupportedInterfaceOrientations()
                controller = current.presentedViewController
            }
        }
        scene.requestGeometryUpdate(UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: orientations)) { _ in }
    }
}
