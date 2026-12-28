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
    private let scalingButton = UIButton(type: .system)
    private static let scalingButtonSize: CGFloat = 40

    init(player: AVPlayer) {
        super.init(nibName: nil, bundle: nil)
        playerController.player = player
        playerController.showsPlaybackControls = true
        playerController.allowsPictureInPicturePlayback = false
        // Same persisted Fit/Fill preference as the VLC player's toggle.
        playerController.videoGravity = VideoScalingMode.stored().videoGravity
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
        installScalingButton()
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
            self?.bringScalingButtonToFront()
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
        bringScalingButtonToFront()
        onPresentationFailed?()
    }

    // MARK: - Fit / Fill toggle

    /// AVPlayerViewController's `contentOverlayView` sits below its controls and gets no touches,
    /// so the toggle lives on the player's own view, above AVKit's subviews. It is small and sits
    /// on the trailing edge below AVKit's top bar, so it doesn't cover AVKit's controls.
    private func installScalingButton() {
        let button = scalingButton
        var config = UIButton.Configuration.plain()
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .body, scale: .default)
            .applying(UIImage.SymbolConfiguration(weight: .semibold))
        config.baseForegroundColor = .white
        config.contentInsets = .zero
        config.cornerStyle = .capsule
        config.background.customView = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        config.background.strokeColor = UIColor.white.withAlphaComponent(0.25)
        config.background.strokeWidth = 0.5
        button.configuration = config
        button.translatesAutoresizingMaskIntoConstraints = false
        button.accessibilityIdentifier = "player.av.scaling"
        button.addTarget(self, action: #selector(toggleScaling), for: .touchUpInside)

        let host = playerController.view!
        host.addSubview(button)
        let guide = host.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: Self.scalingButtonSize),
            button.heightAnchor.constraint(equalToConstant: Self.scalingButtonSize),
            button.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),
            button.topAnchor.constraint(equalTo: guide.topAnchor, constant: 64),
        ])
        updateScalingButton(for: VideoScalingMode.stored())
    }

    /// AVKit may add its control views after `viewDidLoad`; keep the toggle above them.
    private func bringScalingButtonToFront() {
        guard scalingButton.superview === playerController.view else { return }
        playerController.view.bringSubviewToFront(scalingButton)
    }

    @objc private func toggleScaling() {
        // Start from what's on screen: AVKit's own pinch / double-tap zoom can change it too.
        let current: VideoScalingMode = playerController.videoGravity == .resizeAspectFill ? .fill : .fit
        let mode = current.toggled
        UserDefaults.standard.set(mode.rawValue, forKey: VideoScalingMode.storageKey)
        playerController.videoGravity = mode.videoGravity
        updateScalingButton(for: mode)
    }

    private func updateScalingButton(for mode: VideoScalingMode) {
        scalingButton.configuration?.image = UIImage(systemName: mode.toggleSystemImage)
        scalingButton.accessibilityLabel = mode.toggleAccessibilityLabel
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

extension VideoScalingMode {
    var videoGravity: AVLayerVideoGravity {
        self == .fill ? .resizeAspectFill : .resizeAspect
    }
}
