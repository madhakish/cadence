import XCTest

/// The same DP-1 scenarios run against both real application revisions.
/// Fixture launch arguments configure inventory; visible controls exercise
/// the calculator. No result or artwork is supplied by the test.
enum CalculatorProofCases {
    private static func checkEmptyBar(_ app: XCUIApplication, test: XCTestCase) {
        let inspect = app.buttons["expand-loaded-bar"]
        XCTAssertTrue(inspect.waitForExistence(timeout: 5))
        XCTAssertEqual(inspect.label, "Inspect bar")
        for _ in 0..<3 where !inspect.isHittable { app.swipeUp() }
        XCTAssertTrue(inspect.isHittable)
        inspect.tap()
        let sheet = app.navigationBars["Loaded bar"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        let artwork = app.descendants(matching: .any)["barbell-inspection-artwork"].firstMatch
        XCTAssertTrue(artwork.waitForExistence(timeout: 5))
        XCTAssertTrue(artwork.label.hasPrefix("Assembled bar"), artwork.label)
        XCTAssertGreaterThan(artwork.frame.height, 0)
        XCTAssertFalse(app.buttons["barbell-explode-toggle"].exists)
        capture(test, "after-calculator-empty-bar-iphone")
        sheet.buttons["Done"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
    }

    static func run(in test: XCTestCase, legacy: Bool = false) {
        let app = XCUIApplication()
        for (scenario, target) in [("lb-exact", "135"), ("mixed", "139"),
                                   ("kg-change", "22.5"), ("unreachable", "200")] {
            app.terminate()
            app.launchArguments = ["--visual-proof", "--plate-proof=\(scenario)", "--plate-target=\(target)",
                "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
            app.launch()
            XCTAssertTrue(app.tabBars.buttons["Today"].waitForExistence(timeout: 20))
            app.buttons["Plate calculator"].tap()
            XCTAssertTrue(app.navigationBars["Plates"].waitForExistence(timeout: 6))
            if !legacy {
                let field = app.textFields["plate-target"]
                XCTAssertTrue(field.waitForExistence(timeout: 3))
                field.tap(); field.typeText(target)
                app.buttons["plate-target-done"].tap()
                XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
            }
            if scenario == "kg-change" { app.segmentedControls.buttons["kg"].tap() }
            let summary = app.staticTexts[legacy ? "Total on bar" : "ACHIEVED WITH BAR"].firstMatch
            for _ in 0..<4 where !summary.isHittable { app.swipeUp() }
            XCTAssertTrue(summary.isHittable)
            if scenario == "unreachable" {
                let warning = app.staticTexts["No available stack satisfies this loading policy; showing the closest load."]
                for _ in 0..<5 where !warning.isHittable { app.swipeUp() }
                XCTAssertTrue(warning.waitForExistence(timeout: 3))
                let window = app.windows.firstMatch.frame
                let visible = CGRect(x: window.minX, y: window.minY + 100,
                                     width: window.width, height: window.height - 200)
                for _ in 0..<5 where !visible.contains(warning.frame) { app.swipeUp() }
                XCTAssertTrue(visible.contains(warning.frame), "Unreachable proof must show the policy warning")
            }
            capture(test, "\(legacy ? "before" : "after")-calculator-\(scenario)-iphone")
            if scenario == "mixed" {
                for _ in 0..<4 where !app.segmentedControls.buttons["On the bar"].isHittable { app.swipeDown() }
                app.segmentedControls.buttons["On the bar"].tap()
                if !legacy { checkEmptyBar(app, test: test) }
                let count = app.steppers.matching(NSPredicate(format: "label CONTAINS '1.25' AND label CONTAINS 'kg'")).firstMatch
                // A SwiftUI Stepper can expose a non-hittable grouping
                // element even while its Increment button is on screen.
                let increment = count.buttons["Increment"]
                // A swipeUp fling can carry this lazy row from below the 375pt
                // viewport to above it between checks; drag slowly instead.
                for _ in 0..<16 where !increment.isHittable { dragUp(app) }
                XCTAssertTrue(increment.isHittable)
                increment.tap()
                for _ in 0..<5 where !app.segmentedControls.buttons["On the bar"].isHittable { app.swipeDown() }
                capture(test, "\(legacy ? "before" : "after")-calculator-reverse-iphone")
            }
        }
    }

    /// Scroll about a third of the screen with no momentum. The press starts
    /// on the left, over row labels, so it cannot tap a stepper button.
    private static func dragUp(_ app: XCUIApplication) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.7))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.4))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    private static func capture(_ test: XCTestCase, _ name: String) {
        // Retain the settled painted state, on both application revisions.
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways
        test.add(attachment)
    }
}
