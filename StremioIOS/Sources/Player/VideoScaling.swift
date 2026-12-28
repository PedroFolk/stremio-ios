import CoreGraphics
import Foundation

/// How the video is scaled to the player. Shared by both engines and persisted in UserDefaults.
enum VideoScalingMode: String, CaseIterable {
    /// Keep the aspect ratio with the whole frame visible (bars where the shapes differ).
    case fit
    /// Keep the aspect ratio and cover the whole screen, cropping the overflow.
    case fill

    static let storageKey = "player.videoScalingMode"

    static func stored(in defaults: UserDefaults = .standard) -> VideoScalingMode {
        defaults.string(forKey: storageKey).flatMap(VideoScalingMode.init(rawValue:)) ?? .fit
    }

    var toggled: VideoScalingMode {
        self == .fit ? .fill : .fit
    }

    /// Icon for the toggle button, showing what tapping it does.
    var toggleSystemImage: String {
        self == .fit ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left"
    }

    var toggleAccessibilityLabel: String {
        self == .fit ? "Zoom to fill screen" : "Fit video to screen"
    }
}

/// Pure geometry for the scaling modes, free of VLCKit/AVKit so it is unit-testable.
enum VideoScalingGeometry {
    /// VLC crop geometry for `mode` in a drawable of `viewSize`.
    ///
    /// - Fit: nil (no crop; VLC fits the whole decoded frame).
    /// - Fill: the drawable's own aspect ratio as reduced "W:H" (e.g. "284:131" for an 852x393 pt
    ///   iPhone 15 in landscape). VLC then crops the centre of the decoded frame to the screen's
    ///   shape and fits that, so the picture covers the screen edge to edge.
    ///
    /// Returns nil for an empty or degenerate size so a half laid-out view never sets a bogus crop.
    static func cropGeometry(mode: VideoScalingMode, viewSize: CGSize) -> String? {
        guard mode == .fill,
              viewSize.width.isFinite, viewSize.height.isFinite,
              viewSize.width >= 1, viewSize.height >= 1,
              viewSize.width < 100_000, viewSize.height < 100_000 else {
            return nil
        }
        let width = Int(viewSize.width.rounded())
        let height = Int(viewSize.height.rounded())
        let divisor = greatestCommonDivisor(width, height)
        return "\(width / divisor):\(height / divisor)"
    }

    private static func greatestCommonDivisor(_ a: Int, _ b: Int) -> Int {
        var (x, y) = (abs(a), abs(b))
        while y != 0 {
            (x, y) = (y, x % y)
        }
        return max(x, 1)
    }
}
