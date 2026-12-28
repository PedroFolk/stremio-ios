import UIKit
import XCTest
@testable import StremioIOS

@MainActor
final class OrientationLockTests: XCTestCase {
    private var requests: [UIInterfaceOrientationMask] = []

    private func makeLock(defaultMask: UIInterfaceOrientationMask = .allButUpsideDown) -> OrientationLock {
        requests = []
        return OrientationLock(defaultMask: defaultMask) { [weak self] orientations in
            self?.requests.append(orientations)
        }
    }

    func testDefaultMaskMatchesDeviceIdiom() {
        XCTAssertEqual(OrientationLock.defaultMask(for: .phone), .allButUpsideDown)
        XCTAssertEqual(OrientationLock.defaultMask(for: .pad), .all)
    }

    func testStartsUnlockedWithDefaultMask() {
        let lock = makeLock()
        XCTAssertEqual(lock.mode, .free)
        XCTAssertEqual(lock.mask, .allButUpsideDown)
        XCTAssertTrue(requests.isEmpty)
    }

    func testLockLandscapeThenRestore() {
        let lock = makeLock()
        lock.lockLandscape()
        XCTAssertEqual(lock.mode, .landscape)
        XCTAssertEqual(lock.mask, .landscape)
        XCTAssertEqual(requests, [.landscape])

        lock.restore()
        XCTAssertEqual(lock.mode, .free)
        XCTAssertEqual(lock.mask, .allButUpsideDown)
        XCTAssertEqual(requests, [.landscape, .allButUpsideDown])
    }

    func testLockAndRestoreAreIdempotent() {
        let lock = makeLock()
        lock.restore()
        XCTAssertTrue(requests.isEmpty)

        lock.lockLandscape()
        lock.lockLandscape()
        XCTAssertEqual(requests, [.landscape])

        lock.restore()
        lock.restore()
        XCTAssertEqual(requests, [.landscape, .allButUpsideDown])
        XCTAssertEqual(lock.mask, .allButUpsideDown)
    }

    func testPureMappings() {
        XCTAssertEqual(OrientationLock.mask(for: .free, defaultMask: .all), .all)
        XCTAssertEqual(OrientationLock.mask(for: .landscape, defaultMask: .all), .landscape)
        XCTAssertEqual(OrientationLock.requestedOrientations(for: .landscape, defaultMask: .all), .landscape)
        XCTAssertEqual(OrientationLock.requestedOrientations(for: .free, defaultMask: .allButUpsideDown), .allButUpsideDown)
        XCTAssertEqual(OrientationLock.requestedOrientations(for: .free, defaultMask: .all), .all)
        XCTAssertEqual(OrientationLock.requestedOrientations(for: .free, defaultMask: .landscapeLeft), .landscapeLeft)
    }

    func testSharedLockIsUnlockedByDefault() {
        XCTAssertEqual(OrientationLock.shared.mode, .free)
        XCTAssertEqual(OrientationLock.shared.mask, OrientationLock.shared.defaultMask)
    }
}
