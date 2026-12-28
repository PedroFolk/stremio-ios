import AVKit
import SwiftUI

struct PlayerView: UIViewControllerRepresentable {
    let player: AVPlayer
    let onClose: () -> Void
    let onPresentationFailed: () -> Void

    func makeUIViewController(context: Context) -> PlayerContainerViewController {
        let controller = PlayerContainerViewController(player: player)
        controller.onClose = onClose
        controller.onPresentationFailed = onPresentationFailed
        return controller
    }

    func updateUIViewController(_ controller: PlayerContainerViewController, context: Context) {
        controller.onClose = onClose
        controller.onPresentationFailed = onPresentationFailed
        controller.update(player: player)
    }

    static func dismantleUIViewController(_ controller: PlayerContainerViewController, coordinator: ()) {
        controller.tearDown()
    }
}

final class PlayerContainerViewController: UIViewController, AVPlayerViewControllerDelegate {
    var onClose: (() -> Void)?
    var onPresentationFailed: (() -> Void)?

    let playerController = AVPlayerViewController()

    private var hasPresented = false
    private var isPresenting = false
    private var isTornDown = false
    private var didClose = false
    private var presentAttempts = 0

    init(player: AVPlayer) {
        super.init(nibName: nil, bundle: nil)
        playerController.player = player
        playerController.showsPlaybackControls = true
        playerController.allowsPictureInPicturePlayback = false
        playerController.videoGravity = .resizeAspect
        playerController.modalPresentationStyle = .overFullScreen
        playerController.delegate = self
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        playerController.view.backgroundColor = .black
        if let overlay = playerController.contentOverlayView {
            let observer = WindowObserverView(frame: overlay.bounds)
            observer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            observer.isUserInteractionEnabled = false
            observer.onLeaveWindow = { [weak self] in
                guard let self, self.hasPresented, self.playerController.presentingViewController == nil else { return }
                self.close()
            }
            overlay.addSubview(observer)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        presentPlayerIfNeeded()
    }

    func update(player: AVPlayer) {
        if playerController.player !== player {
            playerController.player = player
        }
    }

    func tearDown() {
        isTornDown = true
        if playerController.parent === self {
            playerController.willMove(toParent: nil)
            playerController.view.removeFromSuperview()
            playerController.removeFromParent()
        } else if playerController.presentingViewController != nil {
            playerController.dismiss(animated: false)
        }
        playerController.player = nil
    }

    private func presentPlayerIfNeeded() {
        guard !hasPresented, !isPresenting, !isTornDown, !didClose, playerController.parent == nil, view.window != nil else { return }
        if let coordinator = transitionCoordinator {
            coordinator.animate(alongsideTransition: nil) { [weak self] _ in
                self?.presentPlayerIfNeeded()
            }
            return
        }
        isPresenting = true
        present(playerController, animated: false) { [weak self] in
            self?.isPresenting = false
            self?.hasPresented = true
        }
        if playerController.presentingViewController == nil {
            isPresenting = false
            presentAttempts += 1
            guard presentAttempts < 10 else {
                embedInline()
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.presentPlayerIfNeeded()
            }
        }
    }

    private func embedInline() {
        guard playerController.parent == nil else { return }
        addChild(playerController)
        playerController.view.frame = view.bounds
        playerController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(playerController.view)
        playerController.didMove(toParent: self)
        onPresentationFailed?()
    }

    private func close() {
        guard !isTornDown, !didClose else { return }
        didClose = true
        onClose?()
    }

    func playerViewController(
        _ playerViewController: AVPlayerViewController,
        willEndFullScreenPresentationWithAnimationCoordinator coordinator: UIViewControllerTransitionCoordinator
    ) {
        // In the inline fallback the player is embedded as a child; exiting AVKit's own
        // fullscreen there just returns to the inline view and must not close the player.
        guard playerController.parent !== self else { return }
        coordinator.animate(alongsideTransition: nil) { [weak self] context in
            guard !context.isCancelled else { return }
            self?.close()
        }
    }
}

final class WindowObserverView: UIView {
    var onLeaveWindow: (() -> Void)?

    private var hasBeenInWindow = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            hasBeenInWindow = true
        } else if hasBeenInWindow {
            onLeaveWindow?()
        }
    }
}
