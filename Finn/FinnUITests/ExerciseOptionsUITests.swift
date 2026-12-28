import XCTest

final class ExerciseOptionsUITests: XCTestCase {
    @MainActor
    func testSoundPreviewsKeepOptionsResponsive() {
        let app = XCUIApplication()
        app.launchArguments = ["-finn-ui-demo", "-finn-open", "options"]
        app.launch()
        let picker = app.buttons["options.soundFeedback"]
        XCTAssertTrue(picker.waitForExistence(timeout: 12))
        for style in ["Soft", "Bright", "Off"] {
            picker.tap()
            let choice = app.buttons[style].firstMatch
            XCTAssertTrue(choice.waitForExistence(timeout: 5))
            let start = Date()
            choice.tap()
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            XCTAssertTrue(picker.label.contains(style) || picker.staticTexts[style].exists,
                          "Missing selected sound \(style) in \(picker.debugDescription)")
            XCTAssertLessThan(Date().timeIntervalSince(start), 12, "Audio blocked the Options screen")
        }
    }

    @MainActor
    private func auditRecognitionOptions(_ app: XCUIApplication) throws {
        try app.performAccessibilityAudit(for: [
            .sufficientElementDescription, .dynamicType, .hitRegion, .textClipped, .trait,
        ]) { issue in
            print("Options audit: \(issue.compactDescription) \(issue.element?.label ?? "unknown")")
            return false
        }
    }

    @MainActor
    func testOptionsExplainAngleRulesAndTurnThemOnByDefault() throws {
        let app = XCUIApplication()
        app.launchArguments.append("-finn-ui-demo")
        app.launch()
        app.openWorkoutTab()
        app.openFromHome("Options")
        XCTAssertTrue(app.navigationBars["Options"].waitForExistence(timeout: 5))
        let toggle = app.switches["options.recogniseExercise"]
        app.reveal(toggle)
        XCTAssertTrue(app.staticTexts["Estimates from joint angles; uses your selection when uncertain."]
            .exists)
        XCTAssertTrue(toggle.exists)
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertFalse(app.switches["options.useTrainedModel"].exists)
        try auditRecognitionOptions(app)
    }

    @MainActor
    func testExercisePickerChangesSetupGuidance() {
        let app = XCUIApplication()
        app.launchArguments.append("-finn-ui-demo")
        app.launch()
        app.openWorkoutTab()
        let squat = app.buttons["Squat"]
        XCTAssertTrue(squat.waitForExistence(timeout: 5))
        XCTAssertTrue(squat.isSelected)
        XCTAssertTrue(squat.isHittable, "The selected exercise must be visible on first launch")
        let pushUp = app.buttons["Push-up"]
        pushUp.tap()
        XCTAssertTrue(pushUp.isSelected)
        XCTAssertFalse(squat.isSelected)
        XCTAssertTrue(app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "On the floor or a low step")
        ).firstMatch.exists)
        app.buttons["Start a set"].tap()
        XCTAssertTrue(app.staticTexts["Checking shoulder and hand visibility"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testDemoPushUpCanBeMeasuredWithoutPerformingOne() {
        let app = XCUIApplication()
        app.launchArguments.append("-finn-ui-demo")
        app.launch()
        app.openWorkoutTab()
        app.buttons["Push-up"].tap()
        app.buttons["Start a set"].tap()
        app.buttons["Start set"].tap()
        let stop = app.buttons["Stop set"]
        XCTAssertTrue(stop.waitForExistence(timeout: 6))
        Thread.sleep(forTimeInterval: 4)
        stop.tap()
        XCTAssertTrue(app.staticTexts["6 measured reps"].waitForExistence(timeout: 5))
        // the demo's last two reps also raise the hips above the body line: a form fault seen on two
        // reps comes before the change in elbow bend (15 October)
        let observation = app.staticTexts.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Your hips rose above your body line in rep 5 and rep 6"
        ))
        .firstMatch
        XCTAssertTrue(observation.waitForExistence(timeout: 5), app.debugDescription)
    }

    @MainActor
    func testDemoLungeAndDeadliftProduceMeasuredSets() {
        continueAfterFailure = false
        for exercise in ["Static lunge", "Stiff-leg deadlift"] {
            let app = XCUIApplication()
            app.launchArguments = ["-finn-ui-demo"]
            app.launch()
            app.openWorkoutTab()
            XCTAssertTrue(app.staticTexts["debug.demoInput"].waitForExistence(timeout: 5))
            app.buttons[exercise].tap()
            app.buttons["Start a set"].tap()
            // The sheet can expose Start before the presentation has finished.
            let start = app.buttons["Start set"]
            XCTAssertTrue(start.wait(for: \.isHittable, toEqual: true, timeout: 8), exercise)
            XCTAssertTrue(start.isEnabled, exercise)
            start.tap()
            let stop = app.buttons["Stop set"]
            XCTAssertTrue(stop.waitForExistence(timeout: 8), exercise)
            // A loaded simulator can still be resolving an earlier snapshot as the count changes.
            let six = app.descendants(matching: .any).matching(identifier: "capture.liveReps")
                .matching(NSPredicate(format: "value == %@", "6")).firstMatch
            XCTAssertTrue(six.waitForExistence(timeout: 30), "\(exercise) \(app.debugDescription)")
            stop.tap()
            XCTAssertTrue(app.staticTexts["6 measured reps"].waitForExistence(timeout: 5), exercise)
            app.terminate()
        }
    }

    @MainActor
    func testDemoMissingWristRefusesPushUpWithoutInventingReps() {
        let app = XCUIApplication()
        app.launchArguments += ["-finn-ui-demo", "-finn-ui-demo-missing-wrist"]
        app.launch()
        app.openWorkoutTab()
        app.buttons["Push-up"].tap()
        app.buttons["Start a set"].tap()
        app.buttons["Start set"].tap()
        let stop = app.buttons["Stop set"]
        XCTAssertTrue(stop.waitForExistence(timeout: 6))
        Thread.sleep(forTimeInterval: 4)
        stop.tap()
        XCTAssertTrue(app.staticTexts["Couldn’t assess this set"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "wrist was hardest to see"
        )).firstMatch.exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "Finn counted"
        )).firstMatch.exists, "A push-up with hidden wrists is not evidence of a squat set")
        XCTAssertFalse(app.staticTexts["6 measured reps"].exists)
    }

    @MainActor
    func testTrainedModelSwitchUsesDemoClassifierAndReportsIt() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-finn-ui-demo", "-finn-ui-demo-recognition"]
        app.launch()
        app.openWorkoutTab()
        app.openFromHome("Options")
        app.reveal(app.switches["options.recogniseExercise"])
        XCTAssertEqual(app.switches["options.recogniseExercise"].value as? String, "1")
        let toggle = app.switches["options.useTrainedModel"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.switches.firstMatch.tap()
        XCTAssertEqual(toggle.value as? String, "1")
        try auditRecognitionOptions(app)
        app.goBack()
        // Options opens from the Workout tab's root: setup is one Launch workout away
        app.launchWorkoutIfNeeded()
        XCTAssertTrue(app.buttons["Start a set"].waitForExistence(timeout: 5))

        app.buttons["Start a set"].tap()
        app.buttons["Start set"].tap()
        let stop = app.buttons["Stop set"]
        XCTAssertTrue(stop.waitForExistence(timeout: 6))
        Thread.sleep(forTimeInterval: 4)
        stop.tap()
        XCTAssertTrue(app.staticTexts["Set reviewed"].waitForExistence(timeout: 5))
        XCTAssertFalse(
            app.staticTexts["result.recognition"].exists,
            "Matching the selected exercise needs no repeated confirmation"
        )
        XCTAssertTrue(app.staticTexts["Squat"].exists)
    }
}
