import notify
import XCTest

/// Visual proof checks button geometry and attaches each screen to the result bundle. Skipped
/// unless the runner gets `CADENCE_WATCH_SCREENSHOTS=1` (pass it to xcodebuild
/// as `TEST_RUNNER_CADENCE_WATCH_SCREENSHOTS=1`), so CI's watch job pays nothing.
/// Pull the PNGs out with `xcrun xcresulttool export attachments`.
final class CadenceWatchScreenshotTests: XCTestCase {
    private var runningApp: XCUIApplication?

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CADENCE_WATCH_SCREENSHOTS"] == "1",
                          "captures run only on request")
    }

    override func tearDown() {
        if let app = runningApp {
            app.terminate()
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
            runningApp = nil
        }
        super.tearDown()
    }

    private func shoot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func assertControls(_ app: XCUIApplication, _ ids: [String],
                                file: StaticString = #filePath, line: UInt = #line) {
        let screen = app.windows.firstMatch.frame
        var frames = [CGRect]()
        for id in ids {
            let button = app.buttons[id]
            XCTAssertTrue(button.waitForExistence(timeout: 5), id, file: file, line: line)
            let bounds = button.frame
            XCTAssertGreaterThanOrEqual(min(bounds.width, bounds.height), 32, id, file: file, line: line)
            XCTAssertTrue(button.isHittable && screen.contains(bounds), "\(id) \(bounds) in \(screen)", file: file, line: line)
            XCTAssertFalse(frames.contains { $0.intersects(bounds) }, "\(id) overlaps another control", file: file, line: line)
            frames.append(bounds)
        }
    }

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        runningApp = app
        app.launch()
        XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 10))
        return app
    }

    /// Each capture is its own short launch: a long walk through every screen
    /// is one more chance for a busy simulator to drop the app mid-walk.
    private func startAndLogASet() -> XCUIApplication {
        let app = launch(["--watch-fixture"])
        app.buttons["start"].tap()
        XCTAssertTrue(app.buttons["done"].waitForExistence(timeout: 5))
        app.buttons["done"].tap()
        XCTAssertTrue(app.staticTexts["restTitle"].waitForExistence(timeout: 5))
        return app
    }

    /// Start, the set, the load sheet.
    func testCaptureStartSetAndLoad() {
        let app = launch(["--watch-fixture"])
        shoot("01-start")
        app.buttons["start"].tap()
        XCTAssertTrue(app.buttons["done"].waitForExistence(timeout: 5))
        assertControls(app, ["load", "done", "skipSet"])
        shoot("02-set")
        app.buttons["load"].tap()
        XCTAssertTrue(app.buttons["loadDone"].waitForExistence(timeout: 5))
        assertControls(app, ["−5", "+5", "loadDone", "dropLoad"])
        shoot("03-load-adjuster")
    }

    func testCaptureMetricSetAtLargeText() {
        let app = launch(["--watch-fixture", "--watch-fixture-metric", "--watch-fixture-large-text"])
        let start = app.buttons["start"]
        for _ in 0..<3 where !start.isHittable { app.swipeUp() }
        start.tap()
        assertControls(app, ["load", "done", "skipSet"])
        XCTAssertTrue(app.buttons["load"].label.contains("kg"))
        shoot("10-metric-large-text")
        app.buttons["load"].tap()
        assertControls(app, ["−5", "+5", "loadDone", "dropLoad"])
        let load = app.staticTexts["adjustedLoad"]
        XCTAssertEqual(load.label, "83.9 kg")
        XCTAssertGreaterThanOrEqual(load.frame.height, 24)
        XCTAssertTrue(app.windows.firstMatch.frame.contains(load.frame))
        let close = app.buttons["Close"].firstMatch
        if close.exists { XCTAssertFalse(close.frame.intersects(load.frame)) }
        XCTAssertLessThanOrEqual(load.frame.maxY, app.buttons["+5"].frame.minY)
        app.buttons["+5"].tap()
        XCTAssertEqual(load.label, "86.2 kg")
        shoot("14-metric-adjuster-large-text")
        app.buttons["loadDone"].tap()
        XCTAssertTrue(app.buttons["load"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["load"].label.hasPrefix("86.2 kg"))
    }

    func testCaptureExerciseListAndTimer() {
        let app = launch(["--watch-fixture"])
        app.buttons["start"].tap()
        XCTAssertTrue(app.buttons["done"].waitForExistence(timeout: 5))
        let plank = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Plank'")).firstMatch
        for _ in 0..<8 where !(plank.waitForExistence(timeout: 3) && plank.isHittable) { app.swipeUp() }
        XCTAssertTrue(plank.isHittable)
        shoot("11-exercises")
        plank.tap()
        let timer = app.buttons["startTimer"]
        for _ in 0..<8 where !(timer.waitForExistence(timeout: 3) && timer.isHittable) { app.swipeDown() }
        assertControls(app, ["startTimer", "skipSet"])
        timer.tap()
        assertControls(app, ["Stop", "skipSet"])
        shoot("12-hold")
    }

    /// Rest after a manual Done, its first screen and what scrolls below it.
    func testCaptureRest() {
        let app = startAndLogASet()
        shoot("04-rest")
        app.swipeUp()
        shoot("05-rest-scrolled")
    }

    /// The summary after one logged set.
    func testCaptureSummary() {
        let app = startAndLogASet()
        app.buttons["skipRest"].tap()
        let end = app.buttons["endWorkout"]
        for _ in 0..<8 where !(end.waitForExistence(timeout: 3) && end.isHittable) { app.swipeUp() }
        end.tap()
        XCTAssertTrue(app.buttons["End now"].waitForExistence(timeout: 5))
        app.buttons["End now"].tap()
        XCTAssertTrue(app.staticTexts["summarySets"].waitForExistence(timeout: 10))
        shoot("09-summary")
    }

    /// Confirm mode: the proposal on the rest screen, then on the set screen.
    func testCaptureADetectedSetWaitingForConfirm() {
        let app = launch(["--watch-fixture", "--watch-fixture-motion", "--watch-confirm-detected"])
        app.buttons["start"].tap()
        XCTAssertTrue(app.buttons["confirmDetected"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["restTitle"].label.contains("5 detected"))
        shoot("06-rest-proposal")
        app.buttons["skipRest"].tap()
        XCTAssertTrue(app.buttons["skipSet"].waitForExistence(timeout: 5))
        assertControls(app, ["load", "confirmDetected", "dismissDetected", "skipSet"])
        shoot("07-proposal-card")
    }

    /// A detected set that logged itself: rest offers "N reps · Edit".
    func testCaptureAnAutoLoggedSet() {
        let app = launch(["--watch-fixture", "--watch-fixture-motion", "--watch-fixture-phone-rest"])
        app.buttons["start"].tap()
        XCTAssertTrue(app.buttons["autoLogged"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["restTitle"].label.contains("5 logged"))
        shoot("08-rest-auto-logged")
        app.buttons["+30 s"].tap()
        XCTAssertEqual(app.buttons["autoLogged"].label, "5 reps · Edit")
        XCTAssertEqual(notify_post("com.madhakish.Cadence.watch-fixture.phone-rest"), 0)
        XCTAssertTrue(app.buttons["autoLogged"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["restTitle"].label, "Rest")
        XCTAssertTrue(app.buttons["skipRest"].isHittable)
        shoot("13-phone-rest")
    }
}
