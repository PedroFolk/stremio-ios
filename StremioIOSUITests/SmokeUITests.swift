import XCTest

final class SmokeUITests: XCTestCase {
    private var app: XCUIApplication!

    private let timeout: TimeInterval = 10
    private let seriesID = "tt11280740"
    private let movieID = "tt15239678"

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        requireElement("home.hero")
    }

    override func tearDownWithError() throws {
        app = nil
    }

    func testHomeShowsAllSections() {
        requireElement("home.smartPlay")
        requireElement("home.details")
        requireElement("upNext.rail")
        requireElement("rules.button")
        requireElement("tab.home")
        requireElement("tab.explore")
        requireElement("tab.library")
        requireElement("tab.profile")
        attachScreenshot("01-Home")
        XCTAssertTrue(scrollTo("trending.grid").exists)
        XCTAssertTrue(scrollTo("trending.item.\(movieID)").exists)
        attachScreenshot("02-Home-Trending")
        assertForeground()
    }

    func testSeriesDetailSwitchSourceSheetAndBack() {
        requireElement("home.details").tap()
        requireElement("detail.smartPlay")
        let switchButton = requireElement("detail.switchSource")
        XCTAssertTrue(switchButton.label.hasPrefix("Switch ("), "Unexpected label: \(switchButton.label)")
        requireElement("detail.seasons")
        requireElement("detail.episodes")
        attachScreenshot("03-Title-Detail-Series")

        switchButton.tap()
        requireElement("source.sheet")
        attachScreenshot("04-Switch-Source-Sheet")
        requireElement("source.done").tap()
        waitForDisappearance(element("source.sheet"))

        requireElement("detail.back").tap()
        requireElement("home.hero")
        assertForeground()
    }

    func testMovieDetailFromTrending() {
        let poster = scrollTo("trending.item.\(movieID)")
        XCTAssertTrue(poster.exists)
        poster.tap()
        requireElement("detail.smartPlay")
        let switchButton = requireElement("detail.switchSource")
        XCTAssertTrue(switchButton.label.hasPrefix("Switch ("), "Unexpected label: \(switchButton.label)")
        XCTAssertFalse(element("detail.seasons").exists)
        attachScreenshot("05-Title-Detail-Movie")
        requireElement("detail.back").tap()
        requireElement("home.hero")
        assertForeground()
    }

    func testRulesAndPrivacyBannerReactsToToggle() {
        requireElement("rules.button").tap()
        requireElement("settings.form")
        let banner = requireElement("settings.privacyBanner")
        XCTAssertTrue(banner.label.hasPrefix("Protected"), "Unexpected banner: \(banner.label)")
        attachScreenshot("06-Rules-Privacy")

        let toggle = scrollTo("settings.zeroP2P")
        XCTAssertTrue(toggle.exists)
        let before = toggle.value as? String
        toggle.tap()
        if toggle.value as? String == before {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        }
        XCTAssertNotEqual(toggle.value as? String, before)

        let reduced = scrollBackTo("settings.privacyBanner")
        XCTAssertTrue(waitForLabel(of: reduced, prefix: "Reduced protection"), "Banner did not change: \(reduced.label)")
        XCTAssertTrue(reduced.label.contains("Zero-P2P off"))
        attachScreenshot("07-Rules-Privacy-Reduced")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        requireElement("home.hero")
        assertForeground()
    }

    func testLibraryAndSearchTabsAreReachable() {
        requireElement("tab.library").tap()
        requireElement("library.view")
        attachScreenshot("08-Library")

        requireElement("tab.explore").tap()
        let field = requireElement("search.field")
        field.tap()
        field.typeText("Sev")
        field.typeText("\n")
        requireElement("search.results")
        requireElement("search.item.\(seriesID)")
        attachScreenshot("09-Explore-Search")

        let result = scrollTo("search.item.\(seriesID)")
        XCTAssertTrue(result.exists)
        result.tap()
        requireElement("detail.smartPlay")
        waitForDisappearance(element("tab.explore"))

        requireElement("detail.back").tap()
        requireElement("search.field")
        requireElement("tab.explore")

        requireElement("tab.home").tap()
        requireElement("home.hero")
        assertForeground()
    }

    func testProfileTabOpensRulesWithDockHidden() {
        requireElement("tab.profile").tap()
        requireElement("profile.view")
        attachScreenshot("11-Profile")

        let rules = scrollTo("profile.rules")
        XCTAssertTrue(rules.exists)
        rules.tap()
        requireElement("settings.form")
        waitForDisappearance(element("tab.profile"))

        app.navigationBars.buttons.element(boundBy: 0).tap()
        requireElement("profile.view")
        requireElement("tab.profile")

        requireElement("tab.home").tap()
        requireElement("home.hero")
        assertForeground()
    }

    func testHomeDetailHidesDockAndBackRestoresIt() {
        requireElement("home.details").tap()
        requireElement("detail.smartPlay")
        waitForDisappearance(element("tab.home"))
        requireElement("detail.back").tap()
        requireElement("home.hero")
        requireElement("tab.home")
        assertForeground()
    }

    func testSmartPlayPresentsStubPlayerWithoutNetwork() {
        requireElement("home.smartPlay").tap()
        requireElement("player.view", timeout: 15)
        attachScreenshot("10-Player")
        requireElement("player.close").tap()
        waitForDisappearance(element("player.view"))
        requireElement("home.hero")
        assertForeground()
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @discardableResult
    private func requireElement(_ identifier: String, timeout: TimeInterval? = nil, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let target = element(identifier)
        XCTAssertTrue(target.waitForExistence(timeout: timeout ?? self.timeout), "Missing element \(identifier)", file: file, line: line)
        return target
    }

    private func scrollTo(_ identifier: String, maxSwipes: Int = 8) -> XCUIElement {
        let target = element(identifier)
        _ = target.waitForExistence(timeout: 3)
        var swipes = 0
        while !(target.exists && target.isHittable) && swipes < maxSwipes {
            app.swipeUp()
            swipes += 1
        }
        _ = target.waitForExistence(timeout: timeout)
        nudgeAboveDock(target)
        return target
    }

    private func nudgeAboveDock(_ target: XCUIElement) {
        var attempts = 0
        while target.exists && target.frame.maxY > app.frame.maxY - 160 && attempts < 3 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
            start.press(forDuration: 0.05, thenDragTo: end)
            attempts += 1
        }
    }

    private func scrollBackTo(_ identifier: String, maxSwipes: Int = 8) -> XCUIElement {
        let target = element(identifier)
        var swipes = 0
        while !(target.exists && target.isHittable) && swipes < maxSwipes {
            app.swipeDown()
            swipes += 1
        }
        _ = target.waitForExistence(timeout: timeout)
        return target
    }

    private func waitForLabel(of target: XCUIElement, prefix: String) -> Bool {
        let predicate = NSPredicate(format: "label BEGINSWITH %@", prefix)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: target)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    private func waitForDisappearance(_ target: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: target)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: timeout), .completed, "Element still visible", file: file, line: line)
    }

    private func assertForeground(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(app.state, .runningForeground, "App left the foreground", file: file, line: line)
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
