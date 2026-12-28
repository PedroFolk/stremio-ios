import CoreGraphics
import XCTest
@testable import StremioIOS

final class VideoScalingTests: XCTestCase {
    func testFitNeverCrops() {
        XCTAssertNil(VideoScalingGeometry.cropGeometry(mode: .fit, viewSize: CGSize(width: 852, height: 393)))
    }

    func testFillCropsToScreenAspect() {
        // iPhone 15 landscape (852x393 pt, 2556x1179 px): both reduce to the same ratio.
        XCTAssertEqual(VideoScalingGeometry.cropGeometry(mode: .fill, viewSize: CGSize(width: 852, height: 393)), "284:131")
        XCTAssertEqual(VideoScalingGeometry.cropGeometry(mode: .fill, viewSize: CGSize(width: 2556, height: 1179)), "284:131")
        XCTAssertEqual(VideoScalingGeometry.cropGeometry(mode: .fill, viewSize: CGSize(width: 1920, height: 1080)), "16:9")
        XCTAssertEqual(VideoScalingGeometry.cropGeometry(mode: .fill, viewSize: CGSize(width: 1024, height: 768)), "4:3")
        XCTAssertEqual(VideoScalingGeometry.cropGeometry(mode: .fill, viewSize: CGSize(width: 393.4, height: 852.2)), "131:284")
    }

    func testFillIgnoresDegenerateSizes() {
        for size in [CGSize.zero, CGSize(width: 0.4, height: 300), CGSize(width: 300, height: 0),
                     CGSize(width: CGFloat.infinity, height: 300), CGSize(width: CGFloat.nan, height: 300)] {
            XCTAssertNil(VideoScalingGeometry.cropGeometry(mode: .fill, viewSize: size), "\(size)")
        }
    }

    func testModeToggleAndPersistence() throws {
        XCTAssertEqual(VideoScalingMode.fit.toggled, .fill)
        XCTAssertEqual(VideoScalingMode.fill.toggled, .fit)
        XCTAssertNotEqual(VideoScalingMode.fit.toggleSystemImage, VideoScalingMode.fill.toggleSystemImage)

        let suite = "video-scaling-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertEqual(VideoScalingMode.stored(in: defaults), .fit)
        defaults.set("fill", forKey: VideoScalingMode.storageKey)
        XCTAssertEqual(VideoScalingMode.stored(in: defaults), .fill)
        defaults.set("bogus", forKey: VideoScalingMode.storageKey)
        XCTAssertEqual(VideoScalingMode.stored(in: defaults), .fit)
    }
}
