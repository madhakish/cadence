import XCTest

final class PlateFaceProofTests: XCTestCase {
    func testCustomPlatesKeepBothUnitsAtAccessibilitySizes() {
        continueAfterFailure = false
        for category in ["UICTContentSizeCategoryL", "UICTContentSizeCategoryAccessibilityXXXL"] {
            let app = XCUIApplication()
            app.launchArguments = ["--visual-proof", "--plate-proof=astra-custom-faces",
                                   "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                                   "-UIPreferredContentSizeCategoryName", category]
            app.launch()
            let calculator = app.buttons["plate-calculator-button"].firstMatch
            XCTAssertTrue(calculator.waitForExistence(timeout: 15))
            calculator.tap()
            let reverse = app.segmentedControls.buttons["On the bar"]
            XCTAssertTrue(reverse.waitForExistence(timeout: 5))
            reverse.tap()
            let denominations = category == "UICTContentSizeCategoryL" ? ["1.13 lb", "1.125 lb", "1.125 kg"] : ["1.125 lb", "1.125 kg"]
            for denomination in denominations {
                let plate = app.steppers.matching(NSPredicate(format: "label CONTAINS %@", denomination)).firstMatch
                // SwiftUI exposes the Stepper as a group. Its Increment
                // button receives taps, including when the group is not hittable.
                let increment = plate.buttons["Increment"]
                for _ in 0..<16 where !increment.isHittable {
                    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.70))
                    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.45))
                    start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
                }
                XCTAssertTrue(increment.isHittable, "The custom denomination’s adjustment is reachable in the reverse rack")
                XCTAssertGreaterThanOrEqual(plate.frame.minX, app.windows.firstMatch.frame.minX)
                XCTAssertLessThanOrEqual(plate.frame.maxX, app.windows.firstMatch.frame.maxX)
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.name = "astra-plate-face-\(denomination.replacingOccurrences(of: " ", with: "-"))-\(category)"
                shot.lifetime = .keepAlways
                add(shot)
                if category == "UICTContentSizeCategoryL" { increment.tap() }
            }
            if category == "UICTContentSizeCategoryL" {
                let inspect = app.descendants(matching: .any)["expand-loaded-bar"].firstMatch
                for _ in 0..<8 where !inspect.isHittable { app.swipeDown() }
                XCTAssertTrue(inspect.isHittable)
                inspect.tap()
                let artwork = app.descendants(matching: .any)["barbell-inspection-artwork"].firstMatch
                let toggle = app.buttons["barbell-explode-toggle"]
                XCTAssertTrue(toggle.waitForExistence(timeout: 5))
                for state in ["Assembled", "Exploded"] {
                    XCTAssertEqual(toggle.value as? String, state)
                    for side in ["left", "right"] {
                        for (index, denomination) in denominations.enumerated() {
                            let plate = artwork.staticTexts["barbell-plate-\(side)-\(index)"]
                            XCTAssertTrue(plate.exists)
                            XCTAssertTrue(plate.label.hasPrefix("\(denomination) plate"), plate.label)
                        }
                        XCTAssertFalse(artwork.staticTexts["barbell-plate-\(side)-3"].exists)
                    }
                    if state == "Assembled" { toggle.tap() }
                }
            }
            app.terminate()
        }
    }
}
