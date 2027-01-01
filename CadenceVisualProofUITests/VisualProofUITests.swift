import XCTest

final class VisualProofUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = [
            "--visual-proof",
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"
        ]
        app.launch()
        XCTAssertTrue(element("home-screen").waitForExistence(timeout: 20))
    }

    func test01HomeAndAdHocWork() {
        capture("after-01-home-iphone")
        let heroPlate = element("barbell-plate-left-0")
        XCTAssertTrue(heroPlate.exists, "The default fixture's bar-total set should show a loaded bar")
        // The primary action is on the first screen, above the tab bar.
        assertOnFirstScreen(app.buttons["resume-session"])
        // The membership tag stays one tap from launch (product rule), as a
        // labelled header control rather than a full-width accent block.
        XCTAssertTrue(app.buttons["gym-tag"].isHittable)
        // The program's day list sits on the first screen, not under the tab bar.
        XCTAssertTrue(app.buttons["preview-program-day"].isHittable)

        let activity = app.buttons["activity-quick-log"]
        for _ in 0..<4 where !activity.isHittable { app.swipeUp() }
        XCTAssertTrue(activity.waitForExistence(timeout: 3))
        activity.tap()
        XCTAssertTrue(element("activity-log-screen").waitForExistence(timeout: 5))
        capture("after-02-ad-hoc-work-iphone")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(element("home-screen").waitForExistence(timeout: 5))

        // Discard is off the main flow (behind the hero's menu) but still
        // reachable, and still confirmed before anything is deleted.
        let resume = app.buttons["resume-session"]
        for _ in 0..<6 where !resume.isHittable { app.swipeDown() }
        XCTAssertFalse(app.buttons["Discard session"].exists, "discard must not sit beside Resume")
        app.buttons["session-actions"].tap()
        let discard = app.buttons["Discard session"].firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        discard.tap()
        let confirm = app.sheets.buttons["Discard session"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertTrue(resume.exists, "the menu alone deletes nothing")
        confirm.tap()
        XCTAssertTrue(resume.waitForNonExistence(timeout: 5))
        for _ in 0..<3 { app.swipeDown() }
        XCTAssertTrue(app.buttons["start-today"].isHittable)
        capture("after-01b-home-ready-iphone")

        app.terminate()
        let category = app.launchArguments.firstIndex(of: "-UIPreferredContentSizeCategoryName")!
        app.launchArguments[category + 1] = "UICTContentSizeCategoryAccessibilityXXXL"
        app.launch()
        XCTAssertTrue(element("home-screen").waitForExistence(timeout: 20))
        capture("after-01c-home-accessibility-iphone")
        // At the largest text size Resume still lands on the first screen
        // without a scroll; the hero's picture gives way, not the action.
        assertOnFirstScreen(app.buttons["resume-session"])
        let program = app.buttons["preview-program-day"]
        for _ in 0..<4 where !program.isHittable { app.swipeUp() }
        XCTAssertTrue(program.isHittable)
        capture("after-01d-home-accessibility-program-iphone")

        // A library edit must not relabel the already-open session. The
        // fixture gives its heaviest prescribed sets captured meanings that
        // differ from both the lighter sets and today's exercise definition.
        app.terminate()
        app.launchArguments[category + 1] = "UICTContentSizeCategoryL"
        app.launchArguments.append("--today-load-basis-proof")
        app.launch()
        XCTAssertTrue(element("home-screen").waitForExistence(timeout: 20))
        for (name, load) in [("Back Squat", "60 lb each"), ("Romanian Deadlift", "80 lb assistance")] {
            let row = app.buttons["today-session-lift-\(name)"]
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            XCTAssertTrue(row.label.contains(load), row.label)
            XCTAssertFalse(row.label.contains("Each side:"), row.label)
        }
        XCTAssertFalse(heroPlate.exists, "Neither displayed load is a total on the bar")
        capture("after-01e-home-captured-load-basis-iphone")

        // The next workout follows the library as it stands now. Only the
        // squat is back to a bar total once the captured session is gone.
        app.buttons["session-actions"].tap()
        app.buttons["Discard session"].firstMatch.tap()
        app.sheets.buttons["Discard session"].firstMatch.tap()
        XCTAssertTrue(app.buttons["start-today"].waitForExistence(timeout: 5))
        let plannedSquat = app.buttons["today-plan-lift-Back Squat"]
        let plannedDeadlift = app.buttons["today-plan-lift-Romanian Deadlift"]
        XCTAssertTrue(plannedSquat.exists && plannedDeadlift.exists)
        XCTAssertTrue(plannedSquat.label.contains("Each side:"), plannedSquat.label)
        XCTAssertFalse(plannedDeadlift.label.contains("Each side:"), plannedDeadlift.label)
        XCTAssertTrue(heroPlate.exists, "The squat's planned total should show its loaded bar")

        // Changing the available plates leaves the open session's captured
        // weight in place. The new stack needs its own visible total.
        app.terminate()
        app.launchArguments.removeAll { $0 == "--today-load-basis-proof" }
        app.launchArguments.append("--plate-proof=workout-rack-mismatch")
        app.launch()
        XCTAssertTrue(element("home-screen").waitForExistence(timeout: 20))
        let squat = app.buttons["today-session-lift-Back Squat"]
        revealRootListRows([squat])
        XCTAssertTrue(squat.label.contains("138.7 lb"), squat.label)
        XCTAssertTrue(squat.label.contains("Rack load 133.2 lb"), squat.label)
        XCTAssertTrue(squat.label.contains("20 kg"), squat.label)
        capture("after-01f-home-rack-load-iphone")
    }

    func test02CurrentSessionAndExactPlateStack() {
        app.buttons["resume-session"].tap()
        XCTAssertTrue(element("active-session-screen").waitForExistence(timeout: 8))
        // The next action is the thumb-zone Done for the set the hero shows,
        // not a mid-screen "CURRENT SET · NEXT ACTION" card (retired).
        let done = app.buttons["done-set"]
        XCTAssertTrue(done.waitForExistence(timeout: 3))
        XCTAssertEqual(done.label, "Done, working set 2 of 3")
        XCTAssertGreaterThanOrEqual(done.frame.height, 56, "Done is at least Theme.bigTap tall")
        capture("after-03-current-session-iphone")
        let inspect = app.buttons["expand-loaded-bar"].firstMatch
        let window = app.windows.firstMatch.frame
        let visible = CGRect(x: window.minX, y: window.minY + 100,
                             width: window.width, height: window.height - 220)
        for _ in 0..<5 where !visible.contains(inspect.frame) { app.swipeUp() }
        XCTAssertTrue(inspect.isHittable)
        XCTAssertTrue(visible.contains(inspect.frame))
        capture("after-03b-current-set-plates-iphone")

        // The fixture's squat is still catalogued as a barbell, but the last
        // working set snapshots 60 lb per implement. Its exercise pane must
        // present that recorded meaning without offering a whole-bar inspection.
        app.terminate()
        app.launchArguments.append("--today-load-basis-proof")
        app.launch()
        let resume = app.buttons["resume-session"]
        XCTAssertTrue(resume.waitForExistence(timeout: 8))
        resume.tap()
        let next = app.buttons["done-set"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        next.tap()
        XCTAssertTrue(app.staticTexts["SET 3 OF 3"].waitForExistence(timeout: 5))
        app.buttons["exercise-info-Back Squat"].tap()
        XCTAssertTrue(element("exercise-detail-screen").waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["60 lb each"].exists)
        XCTAssertFalse(app.buttons["expand-loaded-bar"].exists)

        app.terminate()
        app.launchArguments.removeAll { $0 == "--today-load-basis-proof" }
        app.launchArguments.append("--plate-proof=workout-custom-stack")
        app.launch()
        XCTAssertTrue(resume.waitForExistence(timeout: 8))
        resume.tap()
        XCTAssertTrue(element("active-session-screen").waitForExistence(timeout: 8))
        let bottomBar = element("session-bottom-bar")
        XCTAssertTrue(bottomBar.waitForExistence(timeout: 5))
        let top = app.navigationBars["Lower Forge"].frame.maxY
        let viewport = CGRect(x: window.minX, y: top, width: window.width,
                              height: bottomBar.frame.minY - top)
        // XCTest can report a button as hittable while the persistent workout
        // controls intercept a tap. Bring its entire frame above the bar.
        revealRootListRows([inspect], viewport: viewport)
        XCTAssertTrue(inspect.isHittable)
        capture("workout-custom-stack-in-session-iphone")
        inspect.tap()

        let artwork = element("barbell-inspection-artwork")
        let opened = artwork.waitForExistence(timeout: 5)
        if !opened { capture("workout-custom-stack-inspector-unavailable-iphone") }
        XCTAssertTrue(opened, "The workout's inspect button must open its loaded bar")
        let toggle = app.buttons["barbell-explode-toggle"]
        let denominations = ["20 kg", "1.125 kg", "1.125 lb"]
        for state in ["Assembled", "Exploded"] {
            assertInspectorState(state, button: toggle)
            XCTAssertTrue(artwork.label.contains("130.5 lb / 59.2 kg"), artwork.label)
            for side in ["left", "right"] {
                for (index, denomination) in denominations.enumerated() {
                    let plate = artwork.staticTexts["barbell-plate-\(side)-\(index)"]
                    XCTAssertTrue(plate.exists)
                    XCTAssertTrue(plate.label.hasPrefix("\(denomination) plate"), plate.label)
                }
                XCTAssertFalse(artwork.staticTexts["barbell-plate-\(side)-3"].exists)
            }
            let collars = artwork.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Collars, 2 lb")).firstMatch
            XCTAssertTrue(collars.exists)
            let totals = app.scrollViews.containing(.button, identifier: "barbell-explode-toggle").firstMatch
                .descendants(matching: .any).matching(identifier: "loadout-achieved-total")
            XCTAssertEqual(totals.count, 1, "One achieved total in either pose")
            XCTAssertTrue(app.staticTexts["Both sides"].firstMatch.exists, "The inventory names the count basis")
            capture("workout-custom-stack-\(state.lowercased())-iphone")
            if state == "Assembled" {
                let inspector = app.scrollViews.containing(.button, identifier: "barbell-explode-toggle").firstMatch
                let workoutBar = inspector.staticTexts["15 kg bar, 20 kg + 1.125 kg + 1.125 lb / side"]
                XCTAssertTrue(workoutBar.exists, "The inspector shows the selected bar and exact sleeve load")
                XCTAssertTrue(inspector.frame.intersection(window).contains(workoutBar.frame),
                              "The bar and sleeve readout fits inside the assembled inspector")
                capture("workout-custom-stack-bar-and-plates-iphone")
                toggle.tap()
            }
        }
        app.navigationBars["Back Squat"].buttons["Done"].tap()
        XCTAssertTrue(element("active-session-screen").waitForExistence(timeout: 5),
                      "Closing the bar inspector returns to the workout")
    }

    func test03ExercisePaneAndPreservedAnatomy() {
        app.buttons["resume-session"].tap()
        XCTAssertTrue(element("active-session-screen").waitForExistence(timeout: 8))
        app.buttons["exercise-info-Back Squat"].tap()
        XCTAssertTrue(element("exercise-detail-screen").waitForExistence(timeout: 6))
        capture("after-04-exercise-pane-iphone")

        // #184: tiers 2 and 3 open beneath tier 1, which does not move. The
        // list is scrolled back to its top before the frame is compared.
        let prescription = app.staticTexts["CURRENT PRESCRIPTION"]
        XCTAssertTrue(prescription.waitForExistence(timeout: 3))
        let tierOne = prescription.frame
        openDisclosure("Previous performance & programming")
        XCTAssertTrue(app.staticTexts["Last done"].waitForExistence(timeout: 3))
        openDisclosure("Muscles & relationship")
        for rotation in 1...4 {
            let reps = element("cycle-plan-reps-\(rotation)")
            XCTAssertTrue(reps.waitForExistence(timeout: 3))
            XCTAssertGreaterThanOrEqual(reps.frame.minX, 0)
            XCTAssertLessThanOrEqual(reps.frame.maxX, app.windows.firstMatch.frame.maxX,
                                     "Expanded programming prescriptions must fit the phone width")
        }
        capture("after-04b-exercise-pane-tiers-open-iphone")
        for _ in 0..<6 where !prescription.isHittable { app.swipeDown() }
        XCTAssertEqual(prescription.frame.origin.y, tierOne.origin.y, accuracy: 1,
                       "tier 1 moved when tiers 2 and 3 opened")

        let frontLabel = app.staticTexts["Front"]
        for _ in 0..<4 where !frontLabel.isHittable { app.swipeUp() }
        XCTAssertTrue(frontLabel.waitForExistence(timeout: 3))
        capture("after-05-anatomy-unselected-iphone")

        let quads = app.buttons["Quads, primary muscle"]
        for _ in 0..<4 where !quads.isHittable { app.swipeUp() }
        XCTAssertTrue(quads.waitForExistence(timeout: 3))
        quads.tap()
        for _ in 0..<4 where !frontLabel.isHittable { app.swipeDown() }
        XCTAssertTrue(frontLabel.isHittable)
        capture("after-06-anatomy-selected-iphone")
    }

    func test04PlateCalculatorHero() {
        app.buttons["Plate calculator"].tap()
        XCTAssertTrue(element("plate-calculator-screen").waitForExistence(timeout: 6))
        let target = app.textFields["plate-target"]
        XCTAssertTrue(target.waitForExistence(timeout: 3))
        target.tap()
        target.typeText("139")
        let keyboardDone = app.buttons["plate-target-done"]
        XCTAssertTrue(keyboardDone.waitForExistence(timeout: 3))
        keyboardDone.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
        let achieved = element("loadout-achieved-total")
        XCTAssertTrue(achieved.isHittable,
                      "The achieved load must be readable before scrolling past the equipment stage")
        XCTAssertTrue(achieved.label.contains("from 139 lb, minus"), achieved.label)
        XCTAssertFalse(app.staticTexts["Tap to inspect"].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Difference:")).firstMatch.exists)
        capture("after-07-plate-calculator-iphone")

        let inspect = element("expand-loaded-bar")
        for _ in 0..<3 where !inspect.isHittable { app.swipeUp() }
        XCTAssertTrue(inspect.isHittable)
        inspect.tap()
        XCTAssertTrue(app.navigationBars["Loaded bar"].waitForExistence(timeout: 5))
        let toggle = app.buttons["barbell-explode-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 3))
        assertInspectorState("Assembled", button: toggle)
        // The calculator beneath this sheet has its own accessible bar.
        // Both photographic poses expose those same physical plate children.
        let artwork = element("barbell-inspection-artwork")
        let frame = artwork.frame
        XCTAssertEqual(frame.width / frame.height, 1672.0 / 941.0, accuracy: 0.03,
                       "The assembled camera must fit the photograph without stretching its border.")
        let firstLeft = artwork.staticTexts["barbell-plate-left-0"]
        XCTAssertTrue(firstLeft.waitForExistence(timeout: 3))
        XCTAssertTrue(firstLeft.label.contains("plate, 1 from inside, left side"), firstLeft.label)
        XCTAssertTrue(firstLeft.label.contains("kg"), "a kg plate on the lb proof bar keeps its unit")
        XCTAssertTrue(artwork.staticTexts["barbell-plate-right-0"].exists)
        capture("barbell-assembled-iphone")
        toggle.tap()
        assertInspectorState("Exploded", button: toggle)
        capture("barbell-exploded-iphone")
        XCTAssertFalse(app.buttons["barbell-reset-view"].exists, "inspection has exactly two authored views")
        XCTAssertFalse(app.segmentedControls["barbell-backdrop"].exists)
        toggle.tap()
        assertInspectorState("Assembled", button: toggle)

        app.navigationBars["Loaded bar"].buttons["Done"].tap()
        let window = app.windows.firstMatch.frame
        let top = app.navigationBars["Plates"].frame.maxY
        let calculatorViewport = CGRect(x: window.minX, y: top, width: window.width,
                                        height: window.maxY - top)
        // A fling can pass a lazy row between checks at 375 pt.
        func tapCalculatorRow(_ row: XCUIElement, scrollingBy distance: CGFloat) {
            for _ in 0..<12 {
                if row.isHittable && calculatorViewport.contains(row.frame) { break }
                scrollRootList(by: distance, viewport: calculatorViewport)
            }
            let visible = row.isHittable && calculatorViewport.contains(row.frame)
            if !visible { capture("calculator-control-unreachable") }
            XCTAssertTrue(visible, "Calculator control \(row) at \(row.frame) must fit inside \(calculatorViewport)")
            row.tap()
        }
        let equipment = app.buttons["Equipment & loading"]
        tapCalculatorRow(equipment, scrollingBy: -100)
        let bumper = app.segmentedControls.buttons["Bumper"]
        tapCalculatorRow(bumper, scrollingBy: -100)
        XCTAssertTrue(bumper.isSelected, "The calculator must switch to bumpers")
        tapCalculatorRow(inspect, scrollingBy: 100)
        XCTAssertTrue(toggle.waitForExistence(timeout: 3))
        toggle.tap()
        assertInspectorState("Exploded", button: toggle)
        capture("barbell-bumper-exploded-iphone")

        app.navigationBars["Loaded bar"].buttons["Done"].tap()
        let reference = app.buttons["Plate reference"]
        tapCalculatorRow(reference, scrollingBy: -100)
        let pounds = app.segmentedControls.buttons["Pounds"]
        tapCalculatorRow(pounds, scrollingBy: -100)
        XCTAssertTrue(pounds.isSelected, "The reference must switch to pounds")
        let firstPlate = element("plate-reference-55-lb")
        for _ in 0..<8 {
            if firstPlate.isHittable && calculatorViewport.contains(firstPlate.frame) { break }
            scrollRootList(by: -100, viewport: calculatorViewport)
        }
        XCTAssertTrue(firstPlate.isHittable && calculatorViewport.contains(firstPlate.frame))
        XCTAssertTrue(firstPlate.label.contains("55 lb"))
        capture("after-07b-astra-pound-plate-reference-iphone")
        verifyLargeTextInspectorFraming()
    }

    /// Kept in test04 so the existing visual-proof workflow executes both
    /// the geometric regression and the real inspector at maximum text size.
    private func verifyLargeTextInspectorFraming() {
        app.terminate()
        app.launchArguments = ["--visual-proof", "--render-lab", "--studio-framing-proof",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let done = app.staticTexts["render-lab-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 90), "Production studio projection checks must finish")
        XCTAssertEqual(done.label, "render-lab-done", "A plate left the viewport or caption reserve")
        let toggle = app.buttons["barbell-explode-toggle"]
        for _ in 0..<5 where !toggle.isHittable { app.swipeUp() }
        XCTAssertTrue(toggle.isHittable)
        let artwork = element("barbell-inspection-artwork")
        let assembledHeight = artwork.frame.height
        toggle.tap()
        assertInspectorState("Exploded", button: toggle)
        let grows = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            artwork.frame.height > assembledHeight * 1.5
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [grows], timeout: 5), .completed,
                       "The canvas must grow vertically as well as horizontally with its captions")
        for _ in 0..<5 where artwork.frame.minY < app.windows.firstMatch.frame.minY + 80 { app.swipeDown() }
        capture("barbell-long-stack-accessibility-top-iphone")
        app.swipeLeft()
        capture("barbell-long-stack-accessibility-scrolled-iphone")
        for _ in 0..<5 where !toggle.isHittable { app.swipeUp() }
        XCTAssertTrue(toggle.isHittable, "The assembled/exploded control remains reachable at large text")
        capture("barbell-long-stack-accessibility-captions-iphone")
    }

    /// #196: the floating plate button must never sit on top of a control.
    /// Every tab root is scrolled to its end, then every hittable control's
    /// frame is checked against the button's. The reserved band
    /// (plateCalculatorClearance on each root list) is what makes this hold
    /// at large text too. The active session is a cover with its own bottom
    /// bar and no floating button, which the test states rather than
    /// measures. Failures accumulate so one run reports every surface.
    func test08PlateButtonNeverCoversContent() {
        continueAfterFailure = true
        let plate = app.buttons["Plate calculator"]
        XCTAssertTrue(plate.waitForExistence(timeout: 5))
        for tab in ["Settings", "History", "Program", "Body", "Today"] {
            app.tabBars.buttons[tab].tap()
            assertPlateButtonClearsTabs()
            assertScrolledEndClearsPlateButton(tab.lowercased(), button: plate)
        }
        // Today was just scrolled to its end; bring the resume card back.
        let resume = app.buttons["resume-session"]
        for _ in 0..<6 where !resume.isHittable { app.swipeDown() }
        XCTAssertTrue(resume.isHittable)
        resume.tap()
        XCTAssertTrue(element("active-session-screen").waitForExistence(timeout: 8))
        for _ in 0..<6 { app.swipeUp() }
        capture("after-11-session-end-clears-plate-button-iphone")
        XCTAssertFalse(plate.isHittable, "the session cover has no floating plate button; its bottom bar owns that band")
    }

    /// Exists, hittable and wholly above the tab bar, without any scrolling.
    private func assertOnFirstScreen(_ control: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(control.waitForExistence(timeout: 5), "\(control) never materialised", file: file, line: line)
        XCTAssertTrue(control.isHittable, "\(control) is not hittable", file: file, line: line)
        let tabBar = app.tabBars.firstMatch.frame
        XCTAssertLessThanOrEqual(control.frame.maxY, tabBar.minY,
                                 "\(control.frame) ends under the tab bar at \(tabBar.minY)", file: file, line: line)
    }

    private func assertScrolledEndClearsPlateButton(_ surface: String, button plate: XCUIElement) {
        for _ in 0..<6 { app.swipeUp() }
        // Capture BEFORE asserting so the artifact shows the state that was
        // judged, pass or fail.
        capture("after-11-\(surface)-end-clears-plate-button-iphone")
        let button = plate.frame
        let queries = [app.buttons, app.cells, app.switches, app.textFields, app.segmentedControls, app.staticTexts]
        for query in queries {
            for control in query.allElementsBoundByIndex
            where control.isHittable && control.label != "Plate calculator" && !control.frame.isEmpty {
                XCTAssertFalse(control.frame.intersects(button),
                               "\(surface): '\(control.label)' \(control.frame) sits under the plate calculator button \(button)")
            }
        }
    }

    func test09WorkoutPreviewInspection() {
        let preview = app.buttons["preview-program-day"]
        revealRootListRows([preview])
        XCTAssertTrue(preview.isHittable)
        preview.tap()
        XCTAssertTrue(element("workout-preview-screen").waitForExistence(timeout: 5))
        capture("barbell-workout-preview-iphone")
        let inspect = app.buttons["expand-loaded-bar"].firstMatch
        for _ in 0..<5 where !inspect.isHittable { app.swipeUp() }
        XCTAssertTrue(inspect.isHittable)
        inspect.tap()
        XCTAssertTrue(app.buttons["barbell-explode-toggle"].waitForExistence(timeout: 3))
        capture("barbell-workout-preview-inspection-iphone")
    }

    func test10PlankCountdownAndLog() {
        app.terminate()
        app.launchArguments += ["--hold-timer-proof", "--hold-short-proof"]
        app.launch()
        XCTAssertTrue(app.buttons["resume-session"].waitForExistence(timeout: 20))
        app.buttons["resume-session"].tap()
        let start = app.buttons["start-hold-timer"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        allowHoldNotificationsIfPrompted()
        let log = app.buttons["hold-timer-log"]
        XCTAssertTrue(log.waitForExistence(timeout: 10))
        XCTAssertEqual(element("hold-timer-status").label, "HOLD COMPLETE")
        XCTAssertEqual(element("hold-timer-clock").value as? String, "3 seconds")
        capture("plank-target-complete-iphone")
        log.tap()
        XCTAssertTrue(app.navigationBars["Hold timer"].waitForNonExistence(timeout: 5))
    }

    func test11PlankTimerAtAccessibilityTextSize() {
        app.terminate()
        app.launchArguments += ["--hold-timer-proof",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.buttons["resume-session"].waitForExistence(timeout: 20))
        app.buttons["resume-session"].tap()
        let start = app.buttons["start-hold-timer"].firstMatch
        for _ in 0..<6 where !start.isHittable { app.swipeUp() }
        capture("plank-start-accessibility-iphone")
        XCTAssertTrue(start.isHittable)
        start.tap()
        allowHoldNotificationsIfPrompted()
        let stop = app.buttons["hold-timer-stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        capture("plank-countdown-accessibility-iphone")
        for _ in 0..<3 where !stop.isHittable { app.swipeUp() }
        stop.tap()
        XCTAssertEqual(element("hold-timer-status").label, "STOPPED")
        app.navigationBars["Hold timer"].buttons["Close"].tap()
        app.buttons["Discard attempt"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5), "Discard keeps the set planned")
    }

    /// The thumb-zone Done and the hero at the largest accessibility size:
    /// Done stays reachable and labelled, and logging from it still works.
    func test22SessionDoneAtAccessibilityTextSize() {
        app.terminate()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.buttons["resume-session"].waitForExistence(timeout: 20))
        app.buttons["resume-session"].tap()
        XCTAssertTrue(element("active-session-screen").waitForExistence(timeout: 8))
        capture("after-22-session-done-accessibility-iphone")
        let done = app.buttons["done-set"]
        XCTAssertTrue(done.waitForExistence(timeout: 3))
        XCTAssertTrue(done.isHittable)
        done.tap()
        assertReceiptVisible()
        capture("after-22-session-logged-accessibility-iphone")
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        XCTAssertEqual(done.label, "Done, working set 3 of 3")
    }

    /// One box per prescription: the fixture's squat (two warmups, then a
    /// 3-set working prescription with set 1 done) plans each warmup in its
    /// own box and the work as ONE box with three markers. A marker opens
    /// that one set's editor; "Edit sets" lists every set, one row each.
    /// The plan sits below the cockpit; on main the same capture shows the
    /// old "Show full set plan" rows.
    func test23GroupedSetPlanAndEditor() {
        for (size, suffix) in [("UICTContentSizeCategoryAccessibilityXXXL", "-accessibility"), ("UICTContentSizeCategoryL", "")] {
            app.terminate()
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", size]
            app.launch()
            XCTAssertTrue(app.buttons["resume-session"].waitForExistence(timeout: 20))
            app.buttons["resume-session"].tap()
            XCTAssertTrue(element("active-session-screen").waitForExistence(timeout: 8))
            let working = element("active-set-group")
            if suffix.isEmpty {
                // A fling can scroll the first warmup out of the lazy List
                // before the working group stops under the pinned header.
                let window = app.windows.firstMatch.frame
                let top = app.navigationBars["Lower Forge"].frame.maxY + 80
                let viewport = CGRect(x: window.minX, y: top, width: window.width,
                                      height: element("session-bottom-bar").frame.minY - top)
                let warmups = (1...2).map { app.buttons["Warmup \($0) of 2, done"].firstMatch }
                revealRootListRows(warmups + [working], viewport: viewport)
            } else {
                for _ in 0..<8 where !working.isHittable { app.swipeUp() }
                // The group can be hittable with its edit button behind the pinned name.
                let top = app.buttons["exercise-info-Back Squat"].frame.maxY + 8
                let viewport = CGRect(x: 0, y: top, width: app.windows.firstMatch.frame.width,
                                      height: element("session-bottom-bar").frame.minY - top)
                let edit = working.buttons["Edit sets"]
                revealRootListRows([edit], viewport: viewport)
                XCTAssertTrue(edit.isHittable)
            }
            capture("after-23-set-plan-expanded\(suffix)-iphone")
            if !suffix.isEmpty { continue }

            XCTAssertTrue(working.waitForExistence(timeout: 3))
            XCTAssertEqual(working.label, "Working sets, 3 by 6 at 138.7 lb, 1 of 3 done")
            let markers = working.buttons.matching(identifier: "set-marker")
            XCTAssertEqual(markers.count, 3, "one marker per working set, in one box")
            XCTAssertEqual(markers.element(boundBy: 1).label, "Set 2 of 3, current")
            // Two ramping warmups keep a box each (different loads).
            XCTAssertTrue(app.buttons["Warmup 1 of 2, done"].firstMatch.exists)
            XCTAssertTrue(app.buttons["Warmup 2 of 2, done"].firstMatch.exists)

            markers.element(boundBy: 2).tap()
            let editor = app.navigationBars["Set"]
            XCTAssertTrue(editor.waitForExistence(timeout: 5), "a marker opens that one set's editor")
            capture("after-23-set-editor-from-marker-iphone")
            editor.buttons["Done"].tap()
            XCTAssertTrue(editor.waitForNonExistence(timeout: 5))

            let edit = working.buttons["Edit sets"]
            XCTAssertTrue(edit.waitForExistence(timeout: 5))
            edit.tap()
            XCTAssertTrue(element("set-plan-editor").waitForExistence(timeout: 5))
            XCTAssertEqual(app.buttons.matching(identifier: "Set status").count, 5,
                           "the editor lists every set, warmups included, one row each")
            capture("after-23-set-plan-editor-iphone")
        }
    }

    private func allowHoldNotificationsIfPrompted() {
        for owner in [app!, XCUIApplication(bundleIdentifier: "com.apple.springboard")] {
            let allow = owner.alerts.buttons["Allow"].firstMatch
            if allow.waitForExistence(timeout: 2) { allow.tap(); return }
        }
    }

    func test05SettingsAndHistory() {
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(element("settings-screen").waitForExistence(timeout: 5))
        capture("after-09-settings-iphone")
        openDisclosure("Rest & training behavior")
        let duration = app.buttons["Squat & deadlift mains"]
        XCTAssertTrue(duration.waitForExistence(timeout: 3))
        let visible = panIntoView(duration)
        capture("after-settings-rest-iphone")
        XCTAssertEqual(duration.value as? String, "5 minutes")
        duration.tap()
        let readout = element("duration-readout")
        XCTAssertTrue(readout.waitForExistence(timeout: 5))
        XCTAssertEqual(readout.value as? String, "5 minutes")
        XCTAssertTrue(app.buttons["5 minutes"].isSelected, "the stored rest is the lit preset")
        XCTAssertFalse(app.buttons["2 minutes"].isSelected)
        XCTAssertTrue(element("duration-zero").exists)
        capture("after-duration-picker-iphone")
        app.buttons["Add 15 seconds"].tap()
        XCTAssertEqual(readout.value as? String, "5 minutes, 15 seconds")
        XCTAssertFalse(app.buttons["5 minutes"].isSelected)
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        XCTAssertEqual(duration.value as? String, "5 minutes", "Cancel writes nothing")
        assertExactDurationEntry(duration)

        let sound = app.switches["Completion sound"]
        panIntoView(sound)
        XCTAssertTrue(sound.isHittable)
        XCTAssertTrue(visible.contains(sound.frame), "The complete audio switch must be clear of the tab bar")
        capture("after-settings-audio-iphone")

        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(element("history-screen").waitForExistence(timeout: 5))
        app.segmentedControls.buttons["Log"].tap()
        let activitySummary = app.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH 'Ad-hoc work ·'")
        ).firstMatch
        XCTAssertTrue(activitySummary.waitForExistence(timeout: 5))
        capture("after-10-history-ad-hoc-iphone")

        let activityRow = app.staticTexts["Wood Splitting"].firstMatch
        XCTAssertTrue(activityRow.waitForExistence(timeout: 3))
        activityRow.swipeLeft()
        let delete = app.buttons["Delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 3))
        delete.tap()
        let deleteConfirmation = app.buttons["Delete activity"]
        XCTAssertTrue(deleteConfirmation.waitForExistence(timeout: 3))
        let cancel = app.buttons["Cancel"]
        if cancel.waitForExistence(timeout: 1) {
            cancel.tap()
        } else {
            let dismissRegion = element("PopoverDismissRegion")
            XCTAssertTrue(dismissRegion.waitForExistence(timeout: 3))
            dismissRegion.tap()
        }
        XCTAssertTrue(deleteConfirmation.waitForNonExistence(timeout: 3))
        XCTAssertTrue(activitySummary.waitForExistence(timeout: 3), "cancelling keeps the banked activity")

        // The duration editor at the largest text size: the figure scales
        // down instead of clipping and the presets drop to two columns.
        app.terminate()
        app.launchArguments[app.launchArguments.count - 1] = "UICTContentSizeCategoryAccessibilityXXXL"
        app.launch()
        XCTAssertTrue(element("home-screen").waitForExistence(timeout: 20))
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(element("settings-screen").waitForExistence(timeout: 5))
        // openDisclosure's full swipes overshoot 300-point group labels at
        // this size; short pans walk the list down to each target instead.
        let group = app.staticTexts["Rest & training behavior"]
        panUntilHittable(group)
        group.tap()
        let largeDuration = app.buttons["Squat & deadlift mains"]
        panUntilHittable(largeDuration)
        panIntoView(largeDuration)
        largeDuration.tap()
        XCTAssertTrue(element("duration-readout").waitForExistence(timeout: 5))
        capture("duration-editor-accessibility-iphone")
        let zero = element("duration-zero")
        for _ in 0..<4 where !zero.isHittable { app.swipeUp() }
        XCTAssertTrue(zero.isHittable, "the Off choice is reachable at accessibility sizes")
        let exact = app.staticTexts["Enter exact duration"]
        panIntoView(exact)
        exact.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        for component in ["hours", "minutes", "seconds"] {
            let field = app.textFields["duration-\(component)"]
            panUntilHittable(field)
            XCTAssertGreaterThanOrEqual(field.frame.minX, 0)
            XCTAssertLessThanOrEqual(field.frame.maxX, app.windows.firstMatch.frame.maxX,
                                     "Exact-entry fields must fit at accessibility sizes")
        }
        capture("duration-exact-entry-accessibility-iphone")
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
    }

    /// #372: presets are shortcuts; every second remains directly editable.
    private func assertExactDurationEntry(_ duration: XCUIElement) {
        duration.tap()
        openDisclosure("Enter exact duration")
        setDurationField("minutes", to: "1")
        setDurationField("seconds", to: "37")
        app.buttons["duration-keyboard-done"].tap()
        let readout = element("duration-readout")
        XCTAssertEqual(readout.value as? String, "1 minute, 37 seconds")
        capture("duration-exact-entry-iphone")
        app.navigationBars.buttons["Save"].firstMatch.tap()
        XCTAssertEqual(duration.value as? String, "1 minute, 37 seconds")

        duration.tap()
        XCTAssertEqual(readout.value as? String, "1 minute, 37 seconds", "Exact seconds survive reopening")
        app.buttons["Add 15 seconds"].tap()
        XCTAssertEqual(readout.value as? String, "1 minute, 45 seconds")
        openDisclosure("Enter exact duration")
        setDurationField("seconds", to: "37")
        XCTAssertEqual(readout.value as? String, "1 minute, 37 seconds", "Exact entry can restore a value after stepping")

        setDurationField("hours", to: "1")
        capture("duration-exact-entry-keyboard-iphone")
        setDurationField("minutes", to: "0")
        setDurationField("seconds", to: "1")
        XCTAssertFalse(app.navigationBars.buttons["Save"].firstMatch.isEnabled, "60:01 cannot be saved")
        XCTAssertTrue(element("duration-entry-error").exists)
        setDurationField("seconds", to: "0")
        XCTAssertTrue(app.navigationBars.buttons["Save"].firstMatch.isEnabled, "60:00 remains valid")

        setDurationField("hours", to: "0")
        setDurationField("seconds", to: "90")
        XCTAssertEqual(readout.value as? String, "1 minute, 30 seconds", "Extra seconds normalize through the existing parser")
        setDurationField("seconds", to: "0")
        XCTAssertEqual(readout.value as? String, "Off", "Exact zero keeps the caller's zero meaning")
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        XCTAssertEqual(duration.value as? String, "1 minute, 37 seconds", "Cancel discards exact-entry edits too")
    }

    private func setDurationField(_ component: String, to value: String) {
        let field = app.textFields["duration-\(component)"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        panUntilHittable(field)
        let old = field.value as? String ?? ""
        // Exercise the padded part of the 44 pt target as well as the text.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        guard app.buttons["duration-keyboard-done"].waitForExistence(timeout: 5) else {
            XCTFail("Tapping the padded \(component) field did not open the number pad")
            return
        }
        // With a software keyboard the number pad, then the floating Done band
        // above it, covered the fields: you typed blind and taps on the other
        // fields went nowhere. isHittable ignores that band, so compare frames.
        let done = app.buttons["duration-keyboard-done"]
        let revealed = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in field.isHittable && field.frame.maxY <= done.frame.minY },
            object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [revealed], timeout: 3), .completed,
                       "The focused \(component) field ends above the keyboard's Done band")
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + value)
        XCTAssertEqual(field.value as? String, value, "Exact-entry typing must replace the complete component")
    }

    private func panUntilHittable(_ target: XCUIElement) {
        // `for … where` filters passes; it never stops, so it re-snapshotted
        // the hierarchy 24 times per call even once the target was reachable.
        // At 11 exact-entry fields a run, one bad snapshot ("Activation point
        // invalid") failed a field that had been hittable for 3 s (#418).
        var pans = 0
        while pans < 24 && !(target.exists && target.isHittable) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
            start.press(forDuration: 0.01, thenDragTo: end)
            pans += 1
        }
        XCTAssertTrue(target.isHittable, "\(target) scrolled into reach")
    }

    /// Pans a short list row into the band between navigation chrome and the
    /// tab bar; returns that band. Full-screen swipes bounce a short row
    /// across the viewport in a plain List, so pan about 130 points at a time.
    /// isHittable alone can be true for a partially obscured row.
    @discardableResult
    private func panIntoView(_ target: XCUIElement) -> CGRect {
        let window = app.windows.firstMatch.frame
        let visible = CGRect(x: window.minX, y: window.minY + 100,
                             width: window.width, height: window.height - 220)
        for _ in 0..<10 where !visible.contains(target.frame) {
            let above = target.frame.minY < visible.minY
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: above ? 0.45 : 0.65))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: above ? 0.60 : 0.50))
            start.press(forDuration: 0.01, thenDragTo: end)
        }
        XCTAssertTrue(visible.contains(target.frame))
        return visible
    }

    func test06ComplementaryTrainingFocusIsTruthful() {
        app.buttons["resume-session"].tap()
        XCTAssertTrue(element("active-session-screen").waitForExistence(timeout: 8))
        let complementary = app.buttons["exercise-info-Romanian Deadlift"]
        for _ in 0..<8 where !complementary.isHittable { app.swipeUp() }
        XCTAssertTrue(complementary.waitForExistence(timeout: 4))
        complementary.tap()
        XCTAssertTrue(element("exercise-detail-screen").waitForExistence(timeout: 6))
        // The relationship is tier 3 context: one expand, never in the prescription.
        openDisclosure("Muscles & relationship")
        let focus = element("training-focus-context")
        XCTAssertTrue(focus.waitForExistence(timeout: 3))
        XCTAssertEqual(focus.label, "Complementary lift · Hypertrophy focus")
        XCTAssertFalse(app.staticTexts["Target 2–3 reps left. Adjust the next set if the load misses that range."].exists)
    }

    func test07FinalSetAdvancesToNextAuthoredExercise() {
        app.buttons["resume-session"].tap()
        XCTAssertTrue(element("active-session-screen").waitForExistence(timeout: 8))
        XCTAssertTrue(element("current-exercise-Back Squat").waitForExistence(timeout: 3))

        // The proof fixture starts on squat work set 2 of 3. Resolve both;
        // focus must move to the next authored lift without another tap.
        // Logged from the thumb-zone Done; a receipt briefly holds the slot.
        for ordinal in 2...3 {
            let done = app.buttons["done-set"]
            XCTAssertTrue(done.waitForExistence(timeout: 5))
            XCTAssertEqual(done.label, "Done, working set \(ordinal) of 3")
            done.tap()
        }
        XCTAssertTrue(element("current-exercise-Romanian Deadlift").waitForExistence(timeout: 5))
        XCTAssertFalse(element("current-exercise-Back Squat").exists)
    }

    /// Xcode's accessibility audit over the surfaces a lifter touches most.
    /// Every issue on a surface is collected and reported together, so one
    /// run names the whole list instead of the first unlabeled control (#61).
    func test12AccessibilityAudit() throws {
        // Captures pin one text size for comparisons. The audit must be able
        // to vary the system preference, so remove that override for this test.
        app.terminate()
        let category = try XCTUnwrap(app.launchArguments.firstIndex(of: "-UIPreferredContentSizeCategoryName"))
        app.launchArguments.removeSubrange(category...(category + 1))
        app.launch()
        XCTAssertTrue(element("home-screen").waitForExistence(timeout: 20))
        continueAfterFailure = true
        try auditSurface("today")

        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(element("settings-screen").waitForExistence(timeout: 5))
        try auditSurface("settings")

        app.tabBars.buttons["Today"].tap()
        XCTAssertTrue(element("home-screen").waitForExistence(timeout: 5))
        app.buttons["resume-session"].tap()
        XCTAssertTrue(element("active-session-screen").waitForExistence(timeout: 8))
        try auditSurface("current-session", separateChecks: true)

        // The session is a full-screen cover with no floating button; a fresh
        // launch lands on Today, where the calculator is one tap away.
        app.launch()
        XCTAssertTrue(element("home-screen").waitForExistence(timeout: 20))
        let calculator = app.buttons["Plate calculator"]
        XCTAssertTrue(calculator.waitForExistence(timeout: 3))
        calculator.tap()
        XCTAssertTrue(element("plate-calculator-screen").waitForExistence(timeout: 6))
        try auditSurface("plate-calculator")
    }

    private func auditSurface(_ name: String, separateChecks: Bool = false) throws {
        var issues: [String] = []
        var advisories: [String] = []
        // Judged against the app's surface, not system chrome or artwork:
        // - contrast under the translucent tab bar / floating plate button
        //   measures chrome (the first device run flagged exactly those);
        // - contrast of a plate badge measures the photographic plate face
        //   behind it, not the badge's own ink/fill pair;
        // - hit-region findings on non-interactive nodes (static text, a
        //   progress bar, plain containers) are not tap targets;
        // - clipping is left out because SwiftUI Labels audit as clipped
        //   while the captures show them intact;
        // - Dynamic Type findings remain raw advisories, except plate-target;
        //   neither a passing audit nor screenshots establish full AA.
        var chrome = [app.tabBars.firstMatch.frame, app.buttons["Plate calculator"].frame]
        // The logger's bottom bar is the same kind of translucent chrome:
        // rows scrolled under it measure the bar's material, not the page.
        // Its own controls (Done, Skip, rest) are still audited in full.
        let sessionBar = app.descendants(matching: .any)["session-bottom-bar"]
        var barOwn: [CGRect] = []
        if sessionBar.exists {
            chrome.append(sessionBar.frame)
            barOwn = sessionBar.descendants(matching: .any).allElementsBoundByIndex.map(\.frame)
        }
        let underChrome = { (frame: CGRect) in
            !barOwn.contains(frame) && chrome.contains(where: { $0.intersects(frame) })
        }
        let nonInteractive: [XCUIElement.ElementType] = [.staticText, .other, .progressIndicator, .image]
        let types: [XCUIAccessibilityAuditType] = [
            .sufficientElementDescription, .hitRegion, .contrast, .dynamicType,
            .trait, .elementDetection,
        ]
        let recordIssue: (XCUIAccessibilityAuditIssue) -> Bool = { issue in
            let element = issue.element
            let identifier = element?.identifier ?? ""
            if issue.auditType == .contrast, let frame = element?.frame,
               underChrome(frame) || identifier.hasPrefix("barbell-plate-") {
                return true
            }
            if issue.auditType == .hitRegion, let element, nonInteractive.contains(element.elementType) {
                return true
            }
            // A control half-scrolled under chrome is small only until the
            // list moves; the audit measures the visible sliver.
            if issue.auditType == .hitRegion, let frame = element?.frame, underChrome(frame) {
                return true
            }
            let line = "\(issue.auditType): \(issue.detailedDescription) — \(element.map { "\($0)" } ?? "(no element)")"
            // A finding with no element names nothing a fix could target; it
            // is recorded with the advisories rather than failing the surface.
            if issue.auditType == .dynamicType && identifier == "plate-target" {
                issues.append(line) // #238: the calculator input must scale.
            } else if issue.auditType == .dynamicType || element == nil {
                advisories.append(line)
            } else {
                issues.append(line)
            }
            return true // keep collecting; the assertion below reports the full list
        }
        // XCTest can time out auditing the entire workout in one call.
        // Run every check under its own audit deadline on that screen.
        let groups = separateChecks ? types : [types.reduce(into: []) { $0.formUnion($1) }]
        for group in groups {
            print("Accessibility audit on \(name), types \(group.rawValue)")
            try app.performAccessibilityAudit(for: group, recordIssue)
        }
        capture("after-12-audit-\(name)-iphone")
        if !advisories.isEmpty {
            let note = XCTAttachment(string: advisories.joined(separator: "\n"))
            note.name = "dynamic-type-advisories-\(name)"
            note.lifetime = .keepAlways
            add(note)
            print("Dynamic Type advisories on \(name):\n" + advisories.joined(separator: "\n"))
        }
        XCTAssertTrue(issues.isEmpty,
                      "\(name) failed the accessibility audit:\n" + issues.joined(separator: "\n"))
    }

    /// #185: completing a set must not move the dominant block. The set track
    /// and the current-set hero keep their frames; only their content
    /// advances to the next set.
    func test13SetCompletionKeepsDominantBlockStill() {
        app.buttons["resume-session"].tap()
        XCTAssertTrue(element("active-session-screen").waitForExistence(timeout: 8))
        // The set markers (circles above the hero) replaced the separate track.
        let track = element("current-exercise-Back Squat")
        let hero = element("current-set-hero")
        XCTAssertTrue(track.waitForExistence(timeout: 3))
        XCTAssertTrue(hero.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["SET 2 OF 3"].exists)
        let trackBefore = track.frame
        let heroBefore = hero.frame
        capture("after-13-session-before-set-iphone")

        // Logged from the primary path: the bottom bar's Done.
        let done = app.buttons["done-set"]
        XCTAssertTrue(done.waitForExistence(timeout: 3))
        done.tap()
        // The receipt takes Done's slot briefly; the screenshot shows it.
        assertReceiptVisible()
        capture("after-13-session-after-set-iphone")
        XCTAssertTrue(app.staticTexts["SET 3 OF 3"].waitForExistence(timeout: 3))
        XCTAssertTrue(element("set-logged-stamp").waitForNonExistence(timeout: 5), "the receipt lapses on its own")
        XCTAssertEqual(done.label, "Done, working set 3 of 3")
        XCTAssertEqual(track.frame.origin.y, trackBefore.origin.y, accuracy: 0.5, "set track moved on completion")
        XCTAssertEqual(track.frame.height, trackBefore.height, accuracy: 0.5, "set track resized on completion")
        XCTAssertEqual(hero.frame.origin.y, heroBefore.origin.y, accuracy: 0.5, "current-set hero moved on completion")
        XCTAssertEqual(hero.frame.height, heroBefore.height, accuracy: 0.5, "current-set hero resized on completion")
    }

    /// #238: the editable load follows Dynamic Type without pushing its unit
    /// control offscreen or changing the entered value when units switch.
    func test14CalculatorTargetAtAccessibilityTextSize() {
        var standardHeight: CGFloat = 0
        for (category, name) in [
            ("UICTContentSizeCategoryL", "standard"),
            ("UICTContentSizeCategoryAccessibilityXXXL", "accessibility")
        ] {
            // setUp already launched the standard size and verified Home.
            if app.launchArguments.last != category {
                app.terminate()
                app.launchArguments[app.launchArguments.count - 1] = category
                app.launch()
                XCTAssertTrue(element("home-screen").waitForExistence(timeout: 20))
            }
            app.buttons["Plate calculator"].tap()
            XCTAssertTrue(element("plate-calculator-screen").waitForExistence(timeout: 6))
            let gym = app.staticTexts["Foundry Barbell"].firstMatch
            let mode = app.segmentedControls.buttons["Target"]
            XCTAssertTrue(gym.waitForExistence(timeout: 3))
            XCTAssertTrue(mode.isHittable)
            XCTAssertTrue(app.segmentedControls.buttons["On the bar"].isHittable)
            XCTAssertLessThanOrEqual(gym.frame.maxY, mode.frame.minY)
            if name == "accessibility" {
                capture("after-14-calculator-mode-accessibility-iphone")
            }
            let target = app.textFields["plate-target"]
            for _ in 0..<4 where !target.isHittable { app.swipeUp() }
            XCTAssertTrue(target.isHittable)
            target.tap()
            target.typeText("139")
            let done = app.buttons["plate-target-done"]
            XCTAssertTrue(done.waitForExistence(timeout: 6))
            done.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))

            let units = element("plate-target-unit")
            let window = app.windows.firstMatch.frame
            let top = app.navigationBars["Plates"].frame.maxY
            let inputViewport = CGRect(x: window.minX, y: top, width: window.width,
                                       height: window.maxY - top - 34)
            let inputRow = app.cells.containing(.textField, identifier: "plate-target").firstMatch
            revealRootListRows([inputRow], viewport: inputViewport)
            // A partly covered field can still be hittable.
            let requestedHeader = app.staticTexts["Requested target"].firstMatch
            XCTAssertTrue(requestedHeader.exists)
            for _ in 0..<6 where target.frame.minY < max(top, requestedHeader.frame.maxY + 8) {
                scrollRootList(by: 80, viewport: inputViewport)
            }
            XCTAssertGreaterThanOrEqual(target.frame.minY, requestedHeader.frame.maxY + 8)
            let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: target)
            XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 6), .completed,
                           "the target must be tappable once the keyboard has closed; field \(target.frame), row \(inputRow.frame), viewport \(inputViewport)")
            XCTAssertTrue(units.buttons["lb"].isHittable)
            XCTAssertTrue(units.buttons["kg"].isHittable)
            XCTAssertTrue(units.buttons["lb"].isSelected)
            XCTAssertTrue(app.windows.firstMatch.frame.contains(target.frame))
            XCTAssertEqual(target.value as? String, "139")
            if name == "standard" {
                standardHeight = target.frame.height
            } else {
                XCTAssertGreaterThan(target.frame.height, standardHeight * 1.25,
                                     "the target must grow with accessibility text size")
                XCTAssertGreaterThanOrEqual(units.frame.minY, target.frame.maxY,
                                           "units must flow below the enlarged input")
            }
            // The first row can scroll away. If it remains, a hittable
            // segment can still have its title hidden by a pinned gym name.
            if gym.exists && mode.exists {
                XCTAssertLessThanOrEqual(gym.frame.maxY, mode.frame.minY,
                                         "Gym name covers Target after keyboard dismissal")
            }
            capture("after-14-calculator-target-\(name)-iphone")
            units.buttons["kg"].tap()
            XCTAssertTrue(units.buttons["kg"].isSelected)
            XCTAssertEqual(target.value as? String, "139", "switching units preserves the entered number")
            let achieved = element("loadout-achieved-total")
            if name == "accessibility" {
                revealRootListRows([achieved], viewport: inputViewport)
                XCTAssertTrue(achieved.label.contains("Achieved total, bar included"))
                capture("after-14-calculator-achieved-accessibility-iphone")
            }
            // [INV-CALCULATOR-KEEPS-TARGET-UNIT]
            XCTAssertTrue(achieved.label.contains("from 139 kg,"),
                          "The requested unit must survive scrolling to the result: \(achieved.label)")
        }
    }

    /// Scrolls a DisclosureGroup's label into the window and taps it. XCUI
    /// never reports SwiftUI disclosure labels as hittable, so the tap goes
    /// through a coordinate once the label's frame sits inside the window.
    private func openDisclosure(_ label: String) {
        let text = app.staticTexts[label]
        // List rows are lazy: a label far below the fold does not exist in
        // the hierarchy until the list scrolls near it.
        for _ in 0..<8 where !text.exists { app.swipeUp() }
        XCTAssertTrue(text.waitForExistence(timeout: 3), "\(label) is on this screen")
        let window = app.windows.firstMatch.frame.insetBy(dx: 0, dy: 120)
        for _ in 0..<6 where !window.contains(text.frame) { app.swipeUp() }
        XCTAssertTrue(window.contains(text.frame), "\(label) scrolled into view")
        text.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    private func assertInspectorState(_ expected: String, button: XCUIElement) {
        // Wait for the actual accessible state after one tap; no second tap
        // or test retry can mask a non-working toggle.
        let state = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [state], timeout: 3), .completed,
                       "Inspector must reach \(expected) after one action")
        XCTAssertEqual(button.value as? String, expected)
    }

    /// #55: the loaded-bar inspection under each shipped plate theme. The
    /// proof seed reads `--plate-theme=<id>` and puts it on the fixture gym,
    /// so every relaunch shows the same 139 lb target in a different theme:
    /// both authored views, captured for the owner's visual judgement.
    func test15PlateThemesLoadedBar() {
        for theme in ["iwfCompetition", "iwfTraining", "ipfCalibrated", "ipfCalibratedGloss",
                      "lbColourBumpers", "lbBlackIron", "lbGreyHammertone", "lbMachinedSteel",
                      "blackBumpersBand", "cadenceHouse"] {
            app.terminate()
            app.launchArguments.removeAll { $0.hasPrefix("--plate-theme=") }
            app.launchArguments.append("--plate-theme=\(theme)")
            app.launch()
            XCTAssertTrue(element("home-screen").waitForExistence(timeout: 20))
            app.buttons["Plate calculator"].tap()
            XCTAssertTrue(element("plate-calculator-screen").waitForExistence(timeout: 6))
            let target = app.textFields["plate-target"]
            XCTAssertTrue(target.waitForExistence(timeout: 3))
            target.tap()
            target.typeText("139")
            let done = app.buttons["plate-target-done"]
            XCTAssertTrue(done.waitForExistence(timeout: 3))
            done.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
            let inspect = element("expand-loaded-bar")
            for _ in 0..<3 where !inspect.isHittable { app.swipeUp() }
            XCTAssertTrue(inspect.isHittable)
            inspect.tap()
            XCTAssertTrue(app.navigationBars["Loaded bar"].waitForExistence(timeout: 5))
            let toggle = app.buttons["barbell-explode-toggle"]
            XCTAssertTrue(toggle.waitForExistence(timeout: 3))
            assertInspectorState("Assembled", button: toggle)
            capture("after-15-theme-\(theme)-assembled-iphone")
            toggle.tap()
            assertInspectorState("Exploded", button: toggle)
            capture("after-15-theme-\(theme)-exploded-iphone")
            app.buttons["Done"].tap()
        }
    }

    func test16FavoritesInLibraryAndSessionPicker() {
        openExerciseLibrary()
        XCTAssertTrue(element("exercise-search").waitForExistence(timeout: 3))
        XCTAssertTrue(element("exercise-search").isHittable, "Search must be visible on arrival, without a pull-down gesture")
        capture("favorites-01-library-empty-iphone")
        openDisclosure("Main")
        capture("favorites-library-category-iphone")
        openDisclosure("Main")

        let search = element("exercise-search")
        for _ in 0..<3 where !search.isHittable { app.swipeDown() }
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        search.tap(); search.typeText("Back Squat")
        let submitSearch = app.buttons["exercise-search-done"]
        XCTAssertTrue(submitSearch.waitForExistence(timeout: 5))
        submitSearch.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Submitting search must leave the results unobstructed")
        let add = app.buttons["Add Back Squat to Favorites"].firstMatch
        revealRootListRows([add])
        XCTAssertTrue(add.isHittable, "The library favorite button must accept a tap")
        add.tap()
        let remove = app.buttons["Remove Back Squat from Favorites"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        XCTAssertEqual(remove.value as? String, "Favorite")
        XCTAssertTrue(app.navigationBars["Library"].exists, "Starring must not open or select the lift")
        let movement = app.buttons["exercise-movement-filter"]
        let equipment = app.buttons["exercise-equipment-filter"]
        revealRootListRows([movement, equipment])
        capture("favorites-02-library-filtered-iphone")

        movement.tap()
        let squat = app.buttons["Squat"].firstMatch
        XCTAssertTrue(squat.waitForExistence(timeout: 5), "Movement must open its menu")
        squat.tap()
        equipment.tap(); app.buttons["barbell"].firstMatch.tap()
        capture("favorites-library-composed-iphone")
        equipment.tap(); app.buttons["dumbbell"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'No exercises match.'"))
            .firstMatch.waitForExistence(timeout: 3))
        capture("favorites-library-no-results-iphone")
        app.buttons["Clear filters"].firstMatch.tap()

        let cancelSearch = app.buttons["Cancel"].firstMatch
        if cancelSearch.exists { cancelSearch.tap() }
        capture("favorites-03-library-starred-iphone")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.tabBars.buttons["Today"].tap()
        app.buttons["resume-session"].tap()
        XCTAssertTrue(element("active-session-screen").waitForExistence(timeout: 8))
        let addExercise = app.buttons["Add exercise"]
        for _ in 0..<14 where !addExercise.isHittable { app.swipeUp() }
        XCTAssertTrue(addExercise.waitForExistence(timeout: 3))
        addExercise.tap()
        XCTAssertTrue(app.navigationBars["Add exercise"].waitForExistence(timeout: 5))
        XCTAssertTrue(element("exercise-search").waitForExistence(timeout: 3))
        XCTAssertTrue(element("exercise-search").isHittable, "The shared picker must also open with visible search")
        let pickerFavorite = app.buttons["Remove Back Squat from Favorites"].firstMatch
        XCTAssertTrue(pickerFavorite.waitForExistence(timeout: 5), "The same saved shortcut appears in the session picker")
        capture("favorites-04-session-picker-iphone")
        app.swipeUp()
        XCTAssertTrue(element("exercise-search").isHittable, "Search should stay reachable while browsing")
        app.swipeDown()
        XCTAssertTrue(pickerFavorite.waitForExistence(timeout: 5))
        let select = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Back Squat' AND NOT label CONTAINS 'settings'")).firstMatch
        XCTAssertTrue(select.exists)
        select.tap()
        XCTAssertTrue(app.navigationBars["Add exercise"].waitForNonExistence(timeout: 5))
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    /// An action inside a presented confirmation, by label. When it is
    /// missing, both element trees go to the job log so the run says how
    /// the actions are exposed instead of only that one was not found.
    private func sheetButton(_ sheet: XCUIElement, _ label: String) -> XCUIElement {
        let scoped = sheet.descendants(matching: .button)[label].firstMatch
        if scoped.waitForExistence(timeout: 3) { return scoped }
        print("delete-sheet-tree-\(label.lowercased()):\n\(sheet.debugDescription)")
        print("delete-app-tree-\(label.lowercased()):\n\(app.debugDescription)")
        return app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// Cancel a confirmation the way its presentation offers: an action
    /// sheet has a Cancel button; a popover (the 430 pt capture) has only
    /// its destructive action and dismisses on a tap outside its frame.
    private func dismissConfirmation(_ sheet: XCUIElement) {
        let cancel = sheet.descendants(matching: .button)["Cancel"].firstMatch
        if cancel.waitForExistence(timeout: 2) { cancel.tap(); return }
        let appWide = app.buttons["Cancel"].firstMatch
        if appWide.exists { appWide.tap(); return }
        // Above the popover when there is room, else below: the 375 pt
        // popover sits at the bottom, where a point clamped into the window
        // would land on its Delete button.
        let frame = sheet.frame
        let window = app.windows.firstMatch.frame
        let y = frame.minY - 60 > window.minY + 100 ? frame.minY - 60 : frame.maxY + 60
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: window.midX, dy: y)).tap()
    }

    /// Scroll until `element` is realized and inside the window. Lazy Form
    /// rows do not exist until they scroll on, and a label inside a combined
    /// row (a picker's title) is never hittable even when it is on screen,
    /// so hittability cannot judge visibility; the frame can.
    private func scrollUntilVisible(_ element: XCUIElement, drags: Int = 16) -> Bool {
        let window = app.windows.firstMatch.frame
        let visible = window.insetBy(dx: 0, dy: 100)
        for _ in 0..<drags {
            if element.exists, visible.contains(element.frame) { return true }
            // No momentum: a swipeUp fling carried the row past the inset
            // window on every attempt at 375 pt; a slow third-of-a-screen
            // drag lands it. The press starts on the left, over labels.
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.7))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.4))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        return element.exists && visible.contains(element.frame)
    }

    /// The root List ends above the opaque 72 pt calculator band. XCTest
    /// can report a row below that band as hittable; use its whole frame.
    private var rootListViewport: CGRect {
        let window = app.windows.firstMatch.frame
        let top = app.navigationBars.firstMatch.frame.maxY
        let bottom = app.tabBars.firstMatch.frame.minY - 72
        return CGRect(x: window.minX, y: top, width: window.width, height: bottom - top)
    }

    private func revealRootListRows(_ rows: [XCUIElement], viewport suppliedViewport: CGRect? = nil) {
        // SwiftUI List creates cells lazily. Reach the last requested row
        // before measuring the union, then move by the actual overflow.
        for _ in 0..<20 where !rows.allSatisfy({ $0.exists }) {
            scrollRootList(by: -100, viewport: suppliedViewport)
        }
        XCTAssertTrue(rows.allSatisfy { $0.exists }, "All requested rows exist")
        for _ in 0..<20 {
            let frame = rows.dropFirst().reduce(rows[0].frame) { $0.union($1.frame) }
            let viewport = suppliedViewport ?? rootListViewport
            if viewport.contains(frame) { break }
            XCTAssertLessThanOrEqual(frame.height, viewport.height,
                                     "The complete requested content must fit above the calculator band")
            let delta = frame.minY < viewport.minY
                ? viewport.minY - frame.minY + 4
                : viewport.maxY - frame.maxY - 4
            // A 64 pt drag oscillates across both edges when the group
            // leaves less than 64 pt of spare room. Aim for the center.
            let distance = viewport.height - frame.height < 64
                ? max(28, min(80, abs(viewport.midY - frame.midY)))
                : max(64, min(80, abs(delta)))
            scrollRootList(by: delta < 0 ? -distance : distance, viewport: suppliedViewport)
        }
        for row in rows {
            let viewport = suppliedViewport ?? rootListViewport
            XCTAssertTrue(viewport.contains(row.frame),
                          "Complete row \(row.label) \(row.frame) must fit in \(viewport)")
        }
    }

    private func scrollRootList(by delta: CGFloat, viewport suppliedViewport: CGRect? = nil) {
        let viewport = suppliedViewport ?? rootListViewport
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: viewport.midX, dy: viewport.midY))
        let end = origin.withOffset(CGVector(dx: viewport.midX, dy: viewport.midY + delta))
        // No momentum: a flung 80pt drag carried a 362pt row ~280pt on the
        // 375pt device, overshooting its 438pt viewport in both directions.
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    private func openExerciseLibrary() {
        app.tabBars.buttons["Settings"].tap()
        let programming = app.staticTexts["Programming & library"]
        revealRootListRows([programming])
        programming.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let library = app.buttons["Exercise library"]
        revealRootListRows([library])
        XCTAssertTrue(library.isHittable)
        library.tap()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 5))
    }

    func test17FavoritesAtAccessibilityTextSize() {
        app.terminate()
        app.launchArguments[app.launchArguments.count - 1] = "UICTContentSizeCategoryAccessibilityXXXL"
        app.launch()
        XCTAssertTrue(element("home-screen").waitForExistence(timeout: 20))
        openExerciseLibrary()
        let search = element("exercise-search")
        for _ in 0..<4 where !search.isHittable { app.swipeDown() }
        XCTAssertTrue(search.isHittable)
        search.tap(); search.typeText("Back Squat")
        let submitSearch = app.buttons["exercise-search-done"]
        XCTAssertTrue(submitSearch.waitForExistence(timeout: 5))
        submitSearch.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Submitting search must leave the results unobstructed")
        XCTAssertTrue(app.windows.firstMatch.frame.contains(search.frame))
        capture("favorites-accessibility-search-iphone")
        for (id, value) in [("exercise-movement-filter", "All movements"),
                            ("exercise-equipment-filter", "All equipment")] {
            let filter = app.buttons[id]
            XCTAssertTrue(filter.waitForExistence(timeout: 3))
            XCTAssertEqual(filter.value as? String, value)
            revealRootListRows([filter])
            XCTAssertTrue(filter.isHittable)
            capture("favorites-accessibility-\(id)-iphone")
        }
        let star = app.buttons["Add Back Squat to Favorites"].firstMatch
        revealRootListRows([star])
        XCTAssertTrue(star.isHittable)
        XCTAssertGreaterThanOrEqual(star.frame.width, 44)
        XCTAssertGreaterThanOrEqual(star.frame.height, 44)
        XCTAssertTrue(app.windows.firstMatch.frame.contains(star.frame))
        star.tap()
        XCTAssertTrue(app.buttons["Remove Back Squat from Favorites"].firstMatch.waitForExistence(timeout: 5))
        // A reachable star alone does not prove the lift name/metadata are
        // clear of navigation chrome. Retain the entire favorite row.
        // Starring adds a second Back Squat row, in Favorites, and List rows
        // are lazy: firstMatch named whichever copy was on screen and the
        // reveal chased it. Return to the top so it names the Favorites row.
        // At this size that row starts below the fold and is not built yet;
        // the reveal scrolls down in short steps and asserts it exists.
        for _ in 0..<12 where !search.exists || !search.isHittable {
            app.swipeDown(velocity: .fast)
        }
        XCTAssertTrue(search.isHittable)
        let favorite = app.cells.containing(.button, identifier: "Remove Back Squat from Favorites").firstMatch
        revealRootListRows([favorite])
        capture("favorites-accessibility-iphone")
        let title = app.staticTexts["Favorites"].firstMatch
        if title.exists {
            XCTAssertLessThanOrEqual(title.frame.maxY, favorite.frame.minY + 1,
                                     "The Favorites header covers the first exercise")
        }
        XCTAssertTrue(favorite.buttons["Remove Back Squat from Favorites"].firstMatch.isHittable)
    }

    func test18DP1CalculatorStates() {
        CalculatorProofCases.run(in: self)
        // Light single-disc loads expose shaft/sleeve and bore alignment that
        // a tall stack can hide. Use only the synthetic pound-denominated rack.
        for (target, plate) in [("95", "25 lb"), ("115", "35 lb")] {
            app.terminate()
            app.launchArguments = ["--visual-proof", "--plate-proof=lb-exact",
                "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
            app.launch()
            XCTAssertTrue(element("home-screen").waitForExistence(timeout: 20))
            app.buttons["Plate calculator"].tap()
            let field = app.textFields["plate-target"]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap(); field.typeText(target)
            app.buttons["plate-target-done"].tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
            let window = app.windows.firstMatch.frame
            let top = app.navigationBars["Plates"].frame.maxY
            let viewport = CGRect(x: window.minX, y: top, width: window.width,
                                  height: window.maxY - top - 34)
            let stage = app.cells.containing(.button, identifier: "expand-loaded-bar").firstMatch
            revealRootListRows([stage], viewport: viewport)
            let calculator = element("plate-calculator-screen")
            for side in ["left", "right"] {
                let disc = calculator.staticTexts["barbell-plate-\(side)-0"]
                XCTAssertTrue(disc.waitForExistence(timeout: 3))
                XCTAssertTrue(disc.label.contains(plate), "The visible plate must match the solved denomination")
                XCTAssertFalse(calculator.staticTexts["barbell-plate-\(side)-1"].exists)
            }
            capture("after-calculator-single-\(plate.replacingOccurrences(of: " ", with: "-"))-iphone")
        }
    }

    func test20EquipmentContextAndEmptyStates() {
        app.terminate()
        app.launchArguments += ["--equipment-empty-proof"]
        app.launch()
        XCTAssertTrue(element("home-screen").waitForExistence(timeout: 20))
        app.tabBars.buttons["Program"].tap()
        XCTAssertTrue(app.staticTexts["No program"].waitForExistence(timeout: 5))
        revealRootListRows([app.cells.containing(.staticText, identifier: "No program").firstMatch])
        capture("equipment-program-empty-iphone")

        openExerciseLibrary()
        let categories = ["Main", "Accessory", "Conditioning"].map {
            app.cells.containing(.staticText, identifier: $0).firstMatch
        }
        revealRootListRows(categories)
        capture("equipment-categories-iphone")

        let search = element("exercise-search")
        for _ in 0..<8 where !search.isHittable { app.swipeDown() }
        XCTAssertTrue(search.isHittable)
        search.tap(); search.typeText("Synthetic unlogged accessory")
        let submit = app.buttons["exercise-search-done"]
        XCTAssertTrue(submit.waitForExistence(timeout: 5)); submit.tap()
        let lift = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Synthetic unlogged accessory'")).firstMatch
        revealRootListRows([lift])
        XCTAssertTrue(lift.isHittable); lift.tap()
        XCTAssertTrue(element("exercise-detail-screen").waitForExistence(timeout: 5))
        let programming = app.staticTexts["Previous performance & programming"]
        revealRootListRows([programming])
        programming.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let empty = app.staticTexts["No sessions yet."]
        let emptyRow = app.cells.containing(.staticText, identifier: "No sessions yet.").firstMatch
        revealRootListRows([emptyRow])
        XCTAssertTrue(empty.isHittable)
        capture("equipment-exercise-empty-iphone")
    }

    /// The Program tab's "Edit program" row is the only way into the
    /// whole-program editor on iOS (#307). Prove the tap opens it for the
    /// seeded program and for a blank one, and that back and reopen work.
    func test21EditProgramRowOpensEditor() {
        app.tabBars.buttons["Program"].tap()
        XCTAssertTrue(app.navigationBars["Program"].waitForExistence(timeout: 5))
        let rows = app.descendants(matching: .any).matching(identifier: "edit-program")
        let populated = rows.firstMatch
        for _ in 0..<10 where !populated.isHittable { app.swipeUp() }
        XCTAssertTrue(populated.isHittable, "each program section ends with its editor row")
        populated.tap()
        XCTAssertTrue(app.navigationBars["Foundry Hypertrophy"].waitForExistence(timeout: 5),
                      "the row pushes the whole-program editor")
        let nextDay = element("next-day-picker")
        XCTAssertTrue(scrollUntilVisible(nextDay), "the schedule position is on screen in the editor")
        capture("after-21-edit-program-populated-iphone")
        // The acceptance is a usable control, not a visible label: open the
        // picker, choose the day, and come back to the editor.
        XCTAssertTrue(nextDay.isHittable, "the Next day control can be activated")
        nextDay.tap()
        let choice = app.buttons["Lower Forge"].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 3), "the Next day picker opens its day choices")
        capture("after-21-next-day-choices-iphone")
        choice.tap()
        XCTAssertTrue(choice.waitForNonExistence(timeout: 3), "choosing a day closes the picker")
        XCTAssertTrue(app.navigationBars["Foundry Hypertrophy"].exists, "and returns to the editor")
        app.navigationBars.buttons["Program"].tap()
        XCTAssertTrue(app.navigationBars["Program"].waitForExistence(timeout: 5))
        for _ in 0..<10 where !populated.isHittable { app.swipeUp() }
        populated.tap()
        XCTAssertTrue(app.navigationBars["Foundry Hypertrophy"].waitForExistence(timeout: 5), "reopening works")
        app.navigationBars.buttons["Program"].tap()
        XCTAssertTrue(app.navigationBars["Program"].waitForExistence(timeout: 5))

        // A blank program has no day cards, so this row is its only editor.
        app.navigationBars["Program"].buttons["Add program"].tap()
        let blankButton = app.buttons["Blank program"]
        XCTAssertTrue(blankButton.waitForExistence(timeout: 5))
        blankButton.tap()
        let blank = rows.element(boundBy: 1)
        XCTAssertTrue(scrollUntilVisible(blank), "the new program gets its own editor row")
        XCTAssertTrue(blank.isHittable)
        blank.tap()
        XCTAssertTrue(app.navigationBars["Program 2"].waitForExistence(timeout: 5), "a blank program opens its editor")
        let addDay = app.buttons["Add day"]
        XCTAssertTrue(scrollUntilVisible(addDay), "days can be added to a blank program")
        capture("after-21-edit-program-blank-iphone")

        // Deleting a program is confirmed, never one tap: cancel keeps it,
        // back and reopen keep it, confirming removes it.
        let deleteRow = app.buttons["Delete program"]
        for _ in 0..<12 where !deleteRow.isHittable { app.swipeUp() }
        XCTAssertTrue(deleteRow.isHittable)
        deleteRow.tap()
        // The confirmation is an action sheet. Give its presentation a real
        // budget and capture BEFORE asserting, so the artifact shows the
        // state that was judged whether the sheet is there or not.
        let sheet = app.sheets.firstMatch
        let asked = sheet.waitForExistence(timeout: 5)
        capture("after-21-delete-program-asks-iphone")
        XCTAssertTrue(asked, "deleting a program asks first")
        XCTAssertTrue(sheetButton(sheet, "Delete").exists, "the confirmation offers Delete")
        dismissConfirmation(sheet)
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 3), "cancelling dismisses the confirmation")
        XCTAssertTrue(app.navigationBars["Program 2"].waitForExistence(timeout: 3), "cancel keeps the editor open")
        app.navigationBars.buttons["Program"].tap()
        XCTAssertTrue(app.navigationBars["Program"].waitForExistence(timeout: 5))
        for _ in 0..<10 where !blank.isHittable { app.swipeUp() }
        XCTAssertTrue(blank.isHittable, "cancel kept the program")
        blank.tap()
        XCTAssertTrue(app.navigationBars["Program 2"].waitForExistence(timeout: 5), "back and reopen keep the program")
        for _ in 0..<12 where !deleteRow.isHittable { app.swipeUp() }
        deleteRow.tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "deleting a program asks first, every time")
        let confirm = sheetButton(sheet, "Delete")
        capture("after-21-delete-program-confirmation-iphone")
        XCTAssertTrue(confirm.exists, "the confirmation offers Delete")
        confirm.tap()
        XCTAssertTrue(app.navigationBars["Program"].waitForExistence(timeout: 5),
                      "confirming deletes the program and returns to the Program tab")
        XCTAssertTrue(blank.waitForNonExistence(timeout: 5), "the blank program's row is gone")
        XCTAssertTrue(populated.exists, "the seeded program keeps its row")
    }

    /// The gorilla Today tab "drops back to the main screen and what you're
    /// doing". With nothing timed it lands on Today, never in a session that
    /// was only opened. Once the workout clock runs, it reopens the live
    /// session from another tab and from Today itself (a second tap on the
    /// selected tab must still reach the app).
    func test24TodayTabReturnsToLiveWorkout() {
        let today = app.tabBars.buttons["Today"]
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        assertPlateButtonClearsTabs()
        capture("after-24-tab-bar-today-iphone")

        app.tabBars.buttons["Program"].tap()
        capture("after-24-tab-bar-unselected-iphone")
        today.tap()
        XCTAssertTrue(today.isSelected)
        XCTAssertTrue(element("home-screen").waitForExistence(timeout: 5))
        XCTAssertFalse(element("active-session-screen").exists, "an open but unstarted session is not in progress")

        app.buttons["resume-session"].tap()
        XCTAssertTrue(element("active-session-screen").waitForExistence(timeout: 8))
        let start = app.buttons["Start workout clock"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        capture("after-24-live-session-iphone")
        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(element("home-screen").waitForExistence(timeout: 5))

        app.tabBars.buttons["History"].tap()
        today.tap()
        XCTAssertTrue(element("active-session-screen").waitForExistence(timeout: 8),
                      "Today reopens the timed workout from another tab")
        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(element("home-screen").waitForExistence(timeout: 5))

        today.tap()
        XCTAssertTrue(element("active-session-screen").waitForExistence(timeout: 8),
                      "a second tap on Today reopens the timed workout too")

        // Leave no running clock or Live Activity behind on a shared simulator.
        app.buttons["Workout and session controls"].firstMatch.tap()
        let reset = app.buttons["Reset to not started"].firstMatch
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        reset.tap()
        app.buttons["Back"].firstMatch.tap()
        app.tabBars.buttons["Program"].tap()
        today.tap()
        XCTAssertTrue(element("home-screen").waitForExistence(timeout: 5))
        XCTAssertFalse(element("active-session-screen").waitForExistence(timeout: 2),
                       "with the clock reset the session is no longer in progress")
    }

    /// The tab bar keeps its size at accessibility text sizes (the system
    /// shows the large content viewer on a long press instead), so the mark
    /// and the plate button must still sit clear of each other there.
    func test25TabBarAtAccessibilityTextSize() {
        app.terminate()
        app.launchArguments[app.launchArguments.count - 1] = "UICTContentSizeCategoryAccessibilityXXXL"
        app.launch()
        XCTAssertTrue(element("home-screen").waitForExistence(timeout: 20))
        let today = app.tabBars.buttons["Today"]
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        capture("after-25-tab-bar-accessibility-iphone")
        let resume = app.buttons["resume-session"]
        assertOnFirstScreen(resume)
        XCTAssertLessThanOrEqual(resume.frame.maxY, rootListViewport.maxY,
                                 "Resume must fit above the calculator band before scrolling")
        XCTAssertGreaterThanOrEqual(today.frame.height, 44)
        XCTAssertGreaterThanOrEqual(today.frame.width, 44)
        XCTAssertFalse(today.frame.intersects(app.buttons["Plate calculator"].frame),
                       "the Today mark and the plate button never overlap")
        assertPlateButtonClearsTabs()
    }

    func test26BodyHistoryAndSettingsAtAccessibilityTextSize() {
        app.terminate()
        app.launchArguments[app.launchArguments.count - 1] = "UICTContentSizeCategoryAccessibilityXXXL"
        app.launchArguments.append("--body-proof")
        app.launch()
        XCTAssertTrue(element("home-screen").waitForExistence(timeout: 20))

        app.tabBars.buttons["Body"].tap()
        let weight = element("latest-bodyweight")
        revealRootListRows([weight])
        XCTAssertTrue(weight.label.contains("181.5") && weight.label.contains("16.5"), weight.label)
        capture("after-26-body-accessibility-iphone")
        let log = app.buttons["Log weight"]
        revealRootListRows([log])
        log.tap()
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        XCTAssertTrue(cancel.isHittable)
        capture("after-26-weight-entry-accessibility-iphone")
        cancel.tap()

        app.tabBars.buttons["History"].tap()
        // The picker and list inherit history-screen. Check the button's
        // spoken label, including the selected mode.
        assertOnFirstScreen(app.buttons["View, Rotations"])
        assertPlateButtonClearsTabs()
        capture("after-26-history-accessibility-iphone")
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(element("settings-screen").waitForExistence(timeout: 5))
        assertPlateButtonClearsTabs()
        capture("after-26-settings-accessibility-iphone")
    }

    private func assertReceiptVisible(file: StaticString = #filePath, line: UInt = #line) {
        // The receipt lasts 2.4 s from the tap. Check immediately on return
        // from tap() before XCTest adds a second for its first scheduled probe.
        let receipt = element("set-logged-stamp")
        XCTAssertTrue(receipt.exists || receipt.waitForExistence(timeout: 2), file: file, line: line)
    }

    private func assertPlateButtonClearsTabs() {
        let plate = app.buttons["Plate calculator"]
        XCTAssertTrue(plate.isHittable)
        XCTAssertGreaterThanOrEqual(plate.frame.width, 44)
        XCTAssertGreaterThanOrEqual(plate.frame.height, 44)
        for tab in app.tabBars.buttons.allElementsBoundByIndex {
            XCTAssertFalse(tab.frame.intersects(plate.frame),
                           "Calculator \(plate.frame) overlaps \(tab.label) \(tab.frame)")
        }
    }

    /// Changing the theme rebuilds the tab tree under `.id(theme)`. A rest
    /// that was counting down must still be counting when the lifter comes
    /// back, not an idle Rest button that waits for the next trip through
    /// the background to remember what it was doing.
    func test27RestCountdownSurvivesThemeChange() throws {
        app.buttons["resume-session"].tap()
        XCTAssertTrue(element("active-session-screen").waitForExistence(timeout: 8))
        let idleRest = element("session-bottom-bar").buttons
            .matching(NSPredicate(format: "label BEGINSWITH 'Rest '")).firstMatch
        XCTAssertTrue(idleRest.waitForExistence(timeout: 5))
        idleRest.tap()
        allowHoldNotificationsIfPrompted()
        let countdown = app.buttons["Edit remaining rest"]
        XCTAssertTrue(countdown.waitForExistence(timeout: 5))
        let started = try XCTUnwrap(restSeconds(countdown))

        // The logger is a full-screen cover with no tab bar; Back keeps the
        // open session and its rest, as a lifter leaving it would.
        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(element("home-screen").waitForExistence(timeout: 10))
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(element("settings-screen").waitForExistence(timeout: 10))
        openDisclosure("Appearance & accessibility")
        let titanium = app.buttons["Titanium"]
        panUntilHittable(titanium)
        panIntoView(titanium)
        titanium.tap()
        // Saved means Settings reads it back: the row is selected, or the
        // rebuilt list folded the group and its summary names the new theme.
        // A missed tap must not pass as a timer that survived.
        let saved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            titanium.exists ? titanium.isSelected : self.app.staticTexts["Titanium"].exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [saved], timeout: 10), .completed, "Settings shows Titanium as the theme")
        capture("after-27-theme-changed-settings-iphone")

        app.tabBars.buttons["Today"].tap()
        XCTAssertTrue(element("home-screen").waitForExistence(timeout: 10))
        app.buttons["resume-session"].tap()
        XCTAssertTrue(element("active-session-screen").waitForExistence(timeout: 8))
        let survived = countdown.waitForExistence(timeout: 5)
        capture("after-27-rest-after-theme-change-iphone")
        // [INV-THEME-CHANGE-KEEPS-TIMERS]
        XCTAssertTrue(survived, "the rest countdown survives a theme change (idle Rest button shown: \(idleRest.exists))")
        let resumed = try XCTUnwrap(restSeconds(countdown))
        XCTAssertLessThan(resumed, started, "the same rest kept running; it did not restart")
        let ticked = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value != %@", countdown.value as? String ?? ""), object: countdown)
        XCTAssertEqual(XCTWaiter.wait(for: [ticked], timeout: 5), .completed, "the countdown is still ticking")
        let later = try XCTUnwrap(restSeconds(countdown))
        XCTAssertLessThan(later, resumed, "the countdown runs down")

        // Leave no rest, notification or Live Activity behind on a shared simulator.
        app.buttons["Skip rest"].tap()
        XCTAssertTrue(countdown.waitForNonExistence(timeout: 5))
    }

    /// The rest countdown's spoken value, "m:ss", in seconds.
    private func restSeconds(_ countdown: XCUIElement) -> Int? {
        guard let shown = countdown.value as? String else { return nil }
        let parts = shown.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return parts[0] * 60 + parts[1]
    }

    /// App palettes are distinct from the ten equipment themes. Retain both
    /// the primary task index and load-entry canvas under every saved palette.
    func test19AppThemeCanvases() {
        for (theme, label) in [("carbon", "Foundry"), ("memento", "Heritage Gold"),
                               ("titanium", "Titanium"), ("slate", "Slate"), ("system", "System")] {
            app.terminate()
            app.launchArguments.removeAll { $0.hasPrefix("--app-theme=") }
            app.launchArguments.append("--app-theme=\(theme)")
            app.launch()
            XCTAssertTrue(element("home-screen").waitForExistence(timeout: 20))
            // Five cold relaunches on a slow runner: a launch used its whole
            // 20s and the Settings tab then missed a 5s wait (#177 follow-up).
            // Screens get the launch budget, elements half of it.
            app.tabBars.buttons["Settings"].tap()
            XCTAssertTrue(element("settings-screen").waitForExistence(timeout: 20))
            XCTAssertTrue(app.staticTexts[label].firstMatch.waitForExistence(timeout: 10))
            capture("after-19-app-theme-\(theme)-settings-iphone")
            app.buttons["Plate calculator"].tap()
            let target = app.textFields["plate-target"]
            XCTAssertTrue(target.waitForExistence(timeout: 10))
            XCTAssertTrue(target.isHittable)
            target.tap()
            let done = app.buttons["plate-target-done"]
            XCTAssertTrue(done.waitForExistence(timeout: 10))
            target.typeText("139")
            XCTAssertTrue(done.isHittable)
            done.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10))
            capture("after-19-app-theme-\(theme)-calculator-iphone")
        }
    }

    func test28DeveloperModeCapturesCalculatorIssueAndClears() {
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(element("settings-screen").waitForExistence(timeout: 10))
        let open = element("diagnostics-open")
        revealRootListRows([open])
        open.tap()
        let start = element("diagnostics-start")
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(element("diagnostics-mark").exists)
        start.tap()
        XCTAssertTrue(element("diagnostics-stop").waitForExistence(timeout: 5))

        app.buttons["plate-calculator-button"].firstMatch.tap()
        let reverse = app.segmentedControls.buttons["On the bar"]
        XCTAssertTrue(reverse.waitForExistence(timeout: 5))
        reverse.tap()
        let bar = app.navigationBars["Plates"]
        bar.buttons["diagnostics-mark"].tap()
        bar.swipeDown()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
        element("diagnostics-stop").tap()
        element("diagnostics-review").tap()
        let report = element("diagnostics-report")
        XCTAssertTrue(report.waitForExistence(timeout: 5))
        XCTAssertTrue(report.label.contains("On the bar selected"))
        XCTAssertTrue(report.label.contains("Issue marked"))
        capture("developer-mode-report-iphone")
        app.navigationBars["Diagnostic report"].buttons.firstMatch.tap()
        app.buttons["Clear recording"].tap()
        app.buttons["Delete recording"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(element("diagnostics-review").exists)
    }

    private func capture(_ name: String) {
        // XCTest can finish a tap before a disclosure's painted transition.
        // The earlier proof caught ghosted rows; settle only the screenshot,
        // beyond the 260 ms authored cut and the platform navigation animation.
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        let frame = app.windows.firstMatch.frame
        let geometry = XCTAttachment(string: "window: \(frame.width) x \(frame.height) pt\nlaunchArguments: \(app.launchArguments.joined(separator: " "))")
        geometry.name = "\(name)-geometry"
        geometry.lifetime = .keepAlways
        add(geometry)
    }
}
