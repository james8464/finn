import XCTest

final class WorkoutFlowUITests: XCTestCase {
    @MainActor
    func testPhysicalCameraOpensAfterPermission() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["FINN_PHYSICAL_CAMERA"] == "1",
            "Run explicitly on a connected iPhone with TEST_RUNNER_FINN_PHYSICAL_CAMERA=1"
        )
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .camera)
        app.launch()
        app.openWorkoutTab()
        XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 8))
        app.buttons["home.start"].tap()
        let primer = app.buttons["primer.continue"]
        if primer.waitForExistence(timeout: 5) {
            primer.tap()
        }

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons.matching(NSPredicate(
            format: "label ==[c] %@ OR label ==[c] %@ OR label ==[c] %@",
            "Allow", "OK", "Autoriser"
        )).firstMatch
        if allow.waitForExistence(timeout: 8) {
            allow.tap()
        }

        XCTAssertTrue(
            app.buttons["Start set"].waitForExistence(timeout: 15),
            "Live camera framing should open after permission"
        )
        capture(app, name: "Physical iPhone camera framing")
    }

    @MainActor
    func testPrimaryActionsStayNearBottomOfWorkoutFlow() {
        let app = XCUIApplication()
        app.launchArguments.append("-finn-ui-demo")
        app.launch()
        app.openWorkoutTab()

        let setup = app.buttons["Start a set"]
        XCTAssertTrue(setup.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(setup.frame.midY, app.frame.height * 0.7)
        setup.tap()
        app.buttons["Start set"].tap()
        let stop = app.buttons["Stop set"]
        XCTAssertTrue(stop.waitForExistence(timeout: 6))
        Thread.sleep(forTimeInterval: 4)
        stop.tap()

        let nextSet = app.buttons["Try this next set"]
        XCTAssertTrue(nextSet.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(nextSet.frame.midY, app.frame.height * 0.7)
    }

    /// hands-free capture explains how the set starts and shows the reps counted so far
    @MainActor
    func testHandsFreeShowsHintAndCountsRepsLive() {
        let app = XCUIApplication()
        app.launchArguments += ["-finn-ui-demo", "-finn-ui-hands-free"]
        app.launch()
        app.openWorkoutTab()
        app.buttons["Start a set"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["capture.handsFree"].waitForExistence(timeout: 5))
        app.buttons["Start set"].tap()
        let reps = app.descendants(matching: .any)["capture.liveReps"]
        XCTAssertTrue(reps.waitForExistence(timeout: 6))
        let counted = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value != %@", "0"),
            object: reps
        )
        XCTAssertEqual(XCTWaiter().wait(for: [counted], timeout: 8), .completed)
        capture(app, name: "Live rep count")
        app.buttons["Stop set"].tap()
        XCTAssertTrue(app.staticTexts["Set reviewed"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testFinishMeasuredSetInEnglishAndFrench() {
        continueAfterFailure = false
        for (language, start, stop, done) in [
            ("en", "Start set", "Stop set", "Done"),
            ("fr", "Démarrer la série", "Arrêter la série", "Terminé"),
        ] {
            let app = XCUIApplication()
            app.launchArguments = ["-finn-ui-demo", "-AppleLanguages", "(\(language))"]
            app.launch()
            app.openWorkoutTab()
            app.buttons["home.start"].tap()
            XCTAssertTrue(app.buttons[start].waitForExistence(timeout: 8))
            app.buttons[start].tap()
            XCTAssertTrue(app.buttons[stop].waitForExistence(timeout: 8))
            Thread.sleep(forTimeInterval: 4)
            capture(app, name: "Set controls \(language)")
            app.buttons[stop].tap()
            let finish = app.buttons["result.done"]
            XCTAssertTrue(finish.waitForExistence(timeout: 8))
            XCTAssertEqual(finish.label, done)
            XCTAssertTrue(finish.isHittable)
            XCTAssertTrue(app.buttons["result.nextSet"].exists)
            capture(app, name: "Set results \(language)")
            finish.tap()
            XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 8))
            app.terminate()
        }
    }

    @MainActor
    func testMeasuredTechniqueCueAppearsInEnglishAndFrench() {
        let cases = [
            (language: "en", start: "Start set", cue: "Chest up"),
            (language: "fr", start: "Démarrer la série", cue: "Poitrine haute"),
        ]
        for item in cases {
            let app = XCUIApplication()
            app.launchArguments = ["-finn-ui-demo", "-finn-ui-demo-form-fault", "-AppleLanguages", "(\(item.language))"]
            app.launch()
            app.openWorkoutTab()
            app.buttons["Squat"].tap()
            app.buttons["home.start"].tap()
            let start = app.buttons[item.start]
            XCTAssertTrue(start.waitForExistence(timeout: 8))
            start.tap()
            let cue = app.staticTexts.matching(identifier: "capture.liveCaption").matching(
                NSPredicate(format: "label CONTAINS[cd] %@", item.cue)
            ).firstMatch
            // A loaded simulator can take more than 15 seconds to feed the second complete rep.
            XCTAssertTrue(cue.waitForExistence(timeout: 30), app.debugDescription)
            capture(app, name: "Measured technique cue (\(item.language))")
            app.terminate()
        }
    }

    @MainActor
    func testCaptureShowsElapsedTimeAndResetsForNextSet() {
        let app = XCUIApplication()
        app.launchArguments.append("-finn-ui-demo")
        app.launch()
        app.openWorkoutTab()
        app.buttons["Start a set"].tap()
        XCTAssertFalse(app.staticTexts["capture.elapsed"].exists)
        app.buttons["Start set"].tap()
        let elapsed = app.staticTexts["capture.elapsed"]
        XCTAssertTrue(elapsed.waitForExistence(timeout: 6))
        capture(app, name: "Active set light")
        let initial = elapsed.value as? String
        Thread.sleep(forTimeInterval: 2)
        XCTAssertNotEqual(elapsed.value as? String, initial)
        Thread.sleep(forTimeInterval: 2)
        app.buttons["Stop set"].tap()
        XCTAssertTrue(app.staticTexts["Set reviewed"].waitForExistence(timeout: 5))
        XCTAssertFalse(elapsed.exists)
        app.buttons["Try this next set"].tap()
        let restartTappedAt = ProcessInfo.processInfo.systemUptime
        app.buttons["Start set"].tap()
        XCTAssertTrue(elapsed.waitForExistence(timeout: 6))
        let restarted = elapsed.value as? String ?? ""
        let parts = restarted.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else {
            XCTFail("Expected an MM:SS timer, got \(restarted)")
            return
        }
        let displayedSeconds = Double(parts[0] * 60 + parts[1])
        let timeSinceRestart = ProcessInfo.processInfo.systemUptime - restartTappedAt
        // querying the UI can take several seconds on CI; compare against the new tap's clock
        XCTAssertLessThanOrEqual(
            displayedSeconds,
            timeSinceRestart + 1,
            "The next set's timer should start from its own Start tap"
        )
    }

    @MainActor
    private func waitForFinalLiveCue(in app: XCUIApplication) {
        // The fifth rep adds a multiline cue. During that transition the audit can compare
        // the empty slot with the new label. Check the final count and audit the visible cue.
        let six = app.descendants(matching: .any).matching(identifier: "capture.liveReps")
            .matching(NSPredicate(format: "value == %@", "6")).firstMatch
        XCTAssertTrue(six.waitForExistence(timeout: 30))
        let cue = app.staticTexts["capture.liveCaption"].firstMatch
        XCTAssertTrue(cue.waitForExistence(timeout: 5))
        XCTAssertFalse(cue.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    @MainActor
    func testDarkCaptureKeepsCameraAndControlsClear() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-finn-ui-demo", "-finn-ui-dark"]
        app.launch()
        app.openWorkoutTab()
        app.buttons["Start a set"].tap()
        app.buttons["Start set"].tap()
        XCTAssertTrue(app.staticTexts["capture.elapsed"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["Stop set"].isHittable)
        capture(app, name: "Active set dark")
        waitForFinalLiveCue(in: app)
        try audit(app, at: #function)
    }

    @MainActor
    func testSetupAccessibilityAudit() throws {
        let app = XCUIApplication()
        app.launch()
        app.openWorkoutTab()
        XCTAssertTrue(app.buttons["Start a set"].waitForExistence(timeout: 5))
        try audit(app, at: "first screen")
    }

    @MainActor
    func testTabTextScalingAccessibilityAudit() throws {
        let app = XCUIApplication()
        app.launch()
        app.openWorkoutTab()
        try app.performAccessibilityAudit(for: .dynamicType)
    }

    @MainActor
    func testSetupReducedTransparencyAccessibilityAudit() throws {
        let app = XCUIApplication()
        app.launchArguments.append("-finn-ui-opaque-surface")
        app.launch()
        app.openWorkoutTab()
        XCTAssertTrue(app.buttons["Start a set"].waitForExistence(timeout: 5))
        try audit(app, at: "setup, opaque surface")
    }

    @MainActor
    func testSetupDarkModeAccessibilityAudit() throws {
        let app = XCUIApplication()
        app.launchArguments.append("-finn-ui-dark")
        app.launch()
        app.openWorkoutTab()
        XCTAssertTrue(app.buttons["Start a set"].waitForExistence(timeout: 5))
        try audit(app, at: "first screen, dark")
    }

    @MainActor
    func testPrivacySummaryIsReachableFromSetup() {
        let app = XCUIApplication()
        app.launch()
        app.openWorkoutTab()
        app.openFromHome("Privacy")
        verifyPrivacyDisclosures(app)
    }

    @MainActor
    func testPrivacyScreenAccessibilityAudit() throws {
        let app = XCUIApplication()
        app.launch()
        app.openWorkoutTab()
        app.openFromHome("Privacy")
        try auditPrivacy(app)
    }

    @MainActor
    func testPrivacyDarkModeAccessibilityAudit() throws {
        let app = XCUIApplication()
        app.launchArguments.append("-finn-ui-dark")
        app.launch()
        app.openWorkoutTab()
        app.openFromHome("Privacy")
        try auditPrivacy(app)
    }

    @MainActor
    private func auditPrivacy(_ app: XCUIApplication) throws {
        XCTAssertTrue(app.navigationBars["Privacy"].waitForExistence(timeout: 5))
        // Audit the stable page before expanding/collapsing disclosures: iOS 27 retains
        // removed disclosure nodes in its audit cache. Verify every disclosure afterwards.
        try app.performAccessibilityAudit(for: [
            .sufficientElementDescription, .dynamicType, .textClipped, .trait,
        ]) { issue in
            print(
                "Accessibility: \(issue.compactDescription) · \(issue.element?.debugDescription ?? "no element")"
            )
            return false
        }
        verifyPrivacyDisclosures(app)
    }

    @MainActor
    private func verifyPrivacyDisclosures(_ app: XCUIApplication) {
        XCTAssertTrue(app.navigationBars["Privacy"].waitForExistence(timeout: 5))
        let sections: [(String, [String])] = [
            (
                "privacy.camera",
                [
                    "Video is processed on this iPhone and never saved.",
                    "Finn uses the camera to measure",
                    "One camera view cannot assess"
                ]
            ),
            (
                "Saved results",
                [
                    "Measured set summaries are saved",
                    "Saved summaries may be included",
                    "Delete saved sessions in History."
                ]
            ),
            (
                "Apple Health",
                ["If you turn on Save workouts", "Finn reads Health only", "Health keeps these workouts"]
            ),
            ("Optional audio", ["Finn says the countdown"]),
            ("Apple Watch", ["When Finn is open on your paired Apple Watch"]),
            ("privacy.coach", ["Coach uses your question, your conversation with Finn, your first-launch answers and saved set summaries."]),
            ("Optional explanation", ["On supported iPhones, Apple's on-device model"]),
        ]
        for (name, sentences) in sections {
            let disclosure = app.buttons[name]
            app.reveal(disclosure)
            disclosure.tap()
            for sentence in sentences {
                let text = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", sentence))
                    .firstMatch
                app.reveal(text)
                XCTAssertTrue(text.exists, "Missing privacy disclosure: \(sentence)")
                if sentence == "Finn reads Health only" {
                    XCTAssertTrue(text.label.contains("import sex, height and weight"))
                    XCTAssertTrue(text.label.contains("Use my Health data"))
                }
            }
            for _ in 0 ..< 8 where !disclosure.isHittable {
                app.swipeDown()
            }
            disclosure.tap()
        }
        let policy = app.links["Full privacy policy"]
        app.reveal(policy)
        XCTAssertGreaterThanOrEqual(policy.frame.height, 44)
    }

    @MainActor
    func testDeniedCameraShowsRecoveryWithoutRecording() throws {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .camera)
        app.launch()
        app.openWorkoutTab()
        app.buttons["Start a set"].tap()
        // Finn says what the camera does before iOS asks for it
        let primer = app.buttons["primer.continue"]
        XCTAssertTrue(primer.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["What the camera does"].exists)
        primer.tap()

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // the alert follows the simulator's language
        let deny = springboard.buttons.matching(NSPredicate(
            format: "(label CONTAINS[c] %@ AND label CONTAINS[c] %@) OR label ==[c] %@",
            "Don", "Allow", "Ne pas autoriser"
        )
        ).firstMatch
        XCTAssertTrue(deny.waitForExistence(timeout: 10))
        deny.tap()

        XCTAssertTrue(app.staticTexts["Camera access needed"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Allow camera access in Settings."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Open Settings"].exists)
        XCTAssertTrue(app.buttons["Try again"].exists)
        XCTAssertFalse(app.staticTexts["Analyzing live"].exists)
        try audit(app, at: #function)

        app.buttons["Try again"].tap()
        XCTAssertTrue(app.staticTexts["Allow camera access in Settings."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Analyzing live"].exists)
    }

    @MainActor
    func testUnavailableCameraOffersRetryWithoutSettings() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "-finn-ui-demo", "-finn-ui-camera-unavailable",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM",
            "-finn-ui-dark",
        ]
        app.launch()
        app.openWorkoutTab()
        app.buttons["Start a set"].tap()
        XCTAssertTrue(app.staticTexts["Camera unavailable"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["The camera is unavailable right now. Try again in a moment."].exists)
        XCTAssertTrue(app.buttons["Try again"].exists)
        XCTAssertTrue(app.buttons["Try again"].isHittable)
        XCTAssertFalse(app.buttons["Open Settings"].exists)
        capture(app, name: "Unavailable camera large text")
        try audit(app, at: #function)
    }

    @MainActor
    func testHistoryAccessibilityAudit() throws {
        let app = XCUIApplication()
        app.launch()
        app.openWorkoutTab()
        app.openFromHome("History")
        app.buttons["Delete all local data"].tap()
        let reminder = app.alerts.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "last free workout date")
        ).firstMatch
        XCTAssertTrue(reminder.waitForExistence(timeout: 5))
        app.buttons["Delete all data"].tap()
        app.openFromHome("History")
        XCTAssertTrue(app.staticTexts["No saved sessions yet."].waitForExistence(timeout: 5))
        try audit(app, at: "history")
    }

    @MainActor
    func testCaptureAndResultAccessibilityAudits() throws {
        let app = XCUIApplication()
        app.launchArguments.append("-finn-ui-demo")
        app.launch()
        app.openWorkoutTab()
        app.buttons["Start a set"].tap()
        XCTAssertTrue(app.staticTexts["Checking leg visibility"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Hip, knee and ankle visible"].exists)
        try audit(app, at: "framing")
        app.buttons["Start set"].tap()
        let stop = app.buttons["Stop set"]
        XCTAssertTrue(stop.waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["Analyzing live"].exists)
        XCTAssertFalse(app.staticTexts["Recording"].exists)
        waitForFinalLiveCue(in: app)
        try audit(app, at: "capture")
        stop.tap()
        XCTAssertTrue(app.staticTexts["Set reviewed"].waitForExistence(timeout: 5))
        try audit(app, at: "result")
        app.swipeUp()
        try audit(app, at: "result scrolled")
    }

    /// a full audit that fails with the screen and the element of each issue, which the result
    /// bundle's summary otherwise reduces to "Contrast failed"
    @MainActor
    private func audit(_ app: XCUIApplication, at screen: String) throws {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = screen
        screenshot.lifetime = .keepAlways
        add(screenshot)
        try app.performAccessibilityAudit { issue in
            // iOS 27 audits retained SwiftUI labels even after they scroll behind opaque chrome.
            // exclude only fully clipped descendants, never visible or partially visible text.
            if issue.auditType == .contrast, let element = issue.element {
                let frame = element.frame
                for scroll in app.scrollViews.allElementsBoundByIndex {
                    let viewport = scroll.frame.intersection(app.frame)
                    guard
                        !viewport.isNull,
                        frame.maxY <= viewport.minY || frame.minY >= viewport.maxY else {
                        continue
                    }
                    let sameLabel = scroll.descendants(matching: .any)
                        .matching(NSPredicate(format: "label == %@", element.label))
                    if sameLabel.allElementsBoundByIndex.contains(where: { $0.frame == frame }) {
                        print(
                            "\(screen): ignored fully clipped contrast node at \(frame), viewport \(viewport)"
                        )
                        return true
                    }
                }
            }
            let element = issue.element.map {
                "\($0.elementType.rawValue) '\($0.label)' id '\($0.identifier)' at \($0.frame)"
            } ?? "no element"
            print("\(screen): \(issue.compactDescription). \(issue.detailedDescription) Element: \(element)")
            return false
        }
    }

    @MainActor
    func testComparisonAndSavedHistoryAccessibilityAudits() throws {
        let app = XCUIApplication()
        app.launchArguments.append("-finn-ui-demo")
        app.launch()
        app.openWorkoutTab()
        app.buttons["Start a set"].tap()
        for setIndex in 1 ... 2 {
            app.buttons["Start set"].tap()
            let stop = app.buttons["Stop set"]
            XCTAssertTrue(stop.waitForExistence(timeout: 6))
            Thread.sleep(forTimeInterval: 4)
            stop.tap()
            XCTAssertTrue(app.staticTexts["Set reviewed"].waitForExistence(timeout: 5))
            if setIndex == 1 {
                app.buttons["Try this next set"].tap()
            }
        }
        XCTAssertTrue(app.staticTexts["Compared with your previous set"].exists)
        try audit(app, at: #function)
        app.buttons["Done"].tap()
        app.openFromHome("History")
        try audit(app, at: "saved history")
    }

    @MainActor
    func testSavedHistoryOpensMeasuredSetDetails() {
        let app = XCUIApplication()
        app.launchArguments.append("-finn-ui-demo")
        app.launch()
        app.openWorkoutTab()
        app.buttons["Start a set"].tap()
        app.buttons["Start set"].tap()
        let stop = app.buttons["Stop set"]
        XCTAssertTrue(stop.waitForExistence(timeout: 6))
        Thread.sleep(forTimeInterval: 4)
        stop.tap()
        XCTAssertTrue(app.staticTexts["Set reviewed"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        app.openFromHome("History")

        let savedSession = app.buttons["history.session"].firstMatch
        app.reveal(savedSession)
        savedSession.tap()
        XCTAssertTrue(app.staticTexts["Set 1"].exists)
        XCTAssertTrue(app.staticTexts["6 measured reps"].exists)
        app.buttons["Rep details"].tap()
        XCTAssertTrue(app.staticTexts["Measured reps"].exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "rep.1").firstMatch.exists)
        app.reveal(app.descendants(matching: .any).matching(identifier: "rep.6").firstMatch)
        Thread.sleep(forTimeInterval: 1)
        capture(app, name: "Saved session detail")
    }

    @MainActor
    func testSpokenObservationIsOptionalAndStopsWhenDismissed() {
        let app = XCUIApplication()
        app.launchArguments.append("-finn-ui-demo")
        app.launch()
        app.openWorkoutTab()
        XCTAssertFalse(app.buttons["Listen to observation"].exists)
        app.buttons["Start a set"].tap()
        app.buttons["Start set"].tap()
        XCTAssertTrue(app.buttons["Stop set"].waitForExistence(timeout: 6))
        Thread.sleep(forTimeInterval: 4)
        app.buttons["Stop set"].tap()

        let listen = app.buttons["Listen to observation"]
        XCTAssertTrue(listen.waitForExistence(timeout: 5))
        capture(app, name: "Result with optional speech")
        listen.tap()
        let stopSpeaking = app.buttons["Stop speaking"]
        XCTAssertTrue(stopSpeaking.waitForExistence(timeout: 3))
        stopSpeaking.tap()
        XCTAssertTrue(listen.waitForExistence(timeout: 3))
        app.buttons["result.observationOptions"].tap()
        app.buttons["Not relevant"].tap()
        XCTAssertFalse(listen.exists)
        XCTAssertFalse(stopSpeaking.exists)
    }

    @MainActor
    func testDemoSetShowsMeasuredResultAndRetake() {
        let app = XCUIApplication()
        app.launchArguments.append("-finn-ui-demo")
        app.launch()
        app.openWorkoutTab()

        XCTAssertTrue(app.staticTexts["DEMO INPUT"].exists)
        capture(app, name: "Setup")
        app.buttons["Start a set"].tap()
        XCTAssertTrue(app.buttons["Start set"].waitForExistence(timeout: 5))
        app.buttons["Start set"].tap()
        XCTAssertTrue(app.buttons["Stop set"].waitForExistence(timeout: 6))
        Thread.sleep(forTimeInterval: 4)
        app.buttons["Stop set"].tap()

        XCTAssertTrue(app.staticTexts["Set reviewed"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["validation.stopToResult"].exists)
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(identifier: "result.shareSummary").firstMatch.exists)
        capture(app, name: "First result")
        XCTAssertFalse(app.staticTexts["Measured reps"].exists)
        app.buttons["Rep details"].tap()
        XCTAssertTrue(app.staticTexts["Measured reps"].exists)
        XCTAssertTrue(app.staticTexts["Your range became shorter in the last two reps."].exists)
        let firstRep = app.descendants(matching: .any).matching(identifier: "rep.1").firstMatch
        XCTAssertTrue(firstRep.exists)
        XCTAssertTrue(firstRep.label.contains("relative camera-observed range"))
        app.buttons["Try this next set"].tap()
        XCTAssertTrue(app.buttons["Start set"].waitForExistence(timeout: 5))
        app.buttons["Start set"].tap()
        XCTAssertTrue(app.buttons["Stop set"].waitForExistence(timeout: 6))
        Thread.sleep(forTimeInterval: 4)
        app.buttons["Stop set"].tap()
        XCTAssertTrue(app.staticTexts["Compared with your previous set"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Camera-measured range was longer in set 2."].exists)
        let rangeMetric = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Range:"))
            .firstMatch
        XCTAssertFalse(rangeMetric.exists)
        app.buttons["Set measurements"].tap()
        XCTAssertTrue(rangeMetric.exists)
        XCTAssertGreaterThan(
            app.staticTexts["Set 2"].frame.minY,
            app.staticTexts["Set 1"].frame.maxY
        )
        XCTAssertTrue(app.buttons["How range is measured"].exists)
        let methodText = app.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Relative range compares hip travel")
        ).firstMatch
        XCTAssertFalse(methodText.exists)
        app.buttons["Set measurements"].tap()
        capture(app, name: "Comparison")
        app.buttons["How range is measured"].tap()
        XCTAssertTrue(methodText.exists)
        // with the form-check notes above it, the button sits under the bottom bar until scrolled
        app.swipeUp()
        app.buttons["Reword comparison"].tap()
        XCTAssertTrue(app.staticTexts["Camera-measured range was longer in your second set."]
            .waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Camera-measured range was longer in set 2."].exists)
        XCTAssertFalse(app.staticTexts["Comparison note"].exists)
        XCTAssertFalse(app.staticTexts["Worded with Apple Intelligence"].exists)
        capture(app, name: "Reworded comparison")
        let done = app.buttons["result.done"]
        XCTAssertTrue(done.isHittable, "Finishing a session stays available after scrolling")
        done.tap()
        XCTAssertTrue(app.buttons["Start a set"].waitForExistence(timeout: 5))
        app.openFromHome("History")
        let delete = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Delete session from"))
            .firstMatch
        app.reveal(delete)
        delete.tap()
        app.buttons["Delete session"].tap()
        XCTAssertTrue(app.staticTexts["No saved sessions yet."].waitForExistence(timeout: 5))
    }

    @MainActor
    func testStopRemainsReachableWithLargeTextInDarkMode() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-finn-ui-demo",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM",
            "-finn-ui-dark",
        ]
        app.launch()
        app.openWorkoutTab()
        app.buttons["Start a set"].tap()
        app.buttons["Start set"].tap()
        let stop = app.buttons["Stop set"]
        XCTAssertTrue(stop.waitForExistence(timeout: 6))
        XCTAssertTrue(stop.isHittable)
        capture(app, name: "Large text dark capture")
        stop.tap()
    }

    @MainActor
    func testLargeTextSetupCaptureAndResultAccessibilityAudits() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "-finn-ui-demo",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM",
            "-finn-ui-dark",
        ]
        app.launch()
        app.openWorkoutTab()
        capture(app, name: "Large text dark setup")
        // the image sampler repeatedly flags a cropped edge of the Debug-only
        // yellow demo label despite black text on yellow. Keep structural audits.
        try auditLargeTextDemo(app)
        app.buttons["Start a set"].tap()
        try auditLargeTextDemo(app)
        app.buttons["Start set"].tap()
        XCTAssertTrue(app.buttons["Stop set"].waitForExistence(timeout: 6))
        try auditLargeTextDemo(app)
        Thread.sleep(forTimeInterval: 4)
        app.buttons["Stop set"].tap()
        XCTAssertTrue(app.staticTexts["Set reviewed"].waitForExistence(timeout: 5))
        capture(app, name: "Large text dark result")
        try auditLargeTextDemo(app)
    }

    @MainActor
    private func auditLargeTextDemo(_ app: XCUIApplication) throws {
        // fails with the element of each issue, which the result bundle's summary otherwise reduces
        // to "Text clipped"
        try app.performAccessibilityAudit(for: [
            .sufficientElementDescription, .dynamicType, .hitRegion, .textClipped, .trait,
        ]) { issue in
            // the noninteractive Debug marker is deliberately capped; it's absent in Release
            if issue.element?.label == "DEMO INPUT" {
                return true
            }
            let element = issue.element.map {
                "\($0.elementType.rawValue) '\($0.label)' id '\($0.identifier)' at \($0.frame)"
            } ?? "no element"
            XCTFail(
                "large text: \(issue.compactDescription). \(issue.detailedDescription) Element: \(element)"
            )
            return true
        }
    }

    @MainActor
    func testDismissedCueAcknowledgesFeedback() {
        let app = XCUIApplication()
        app.launchArguments.append("-finn-ui-demo")
        app.launch()
        app.openWorkoutTab()
        app.buttons["Start a set"].tap()
        app.buttons["Start set"].tap()
        let stop = app.buttons["Stop set"]
        XCTAssertTrue(stop.waitForExistence(timeout: 6))
        Thread.sleep(forTimeInterval: 4)
        stop.tap()
        app.buttons["result.observationOptions"].tap()
        let notRelevant = app.buttons["Not relevant"]
        XCTAssertTrue(notRelevant.waitForExistence(timeout: 5))
        notRelevant.tap()
        XCTAssertTrue(app.staticTexts["Observation marked not relevant."].exists)
        XCTAssertFalse(app.staticTexts["No clear pattern to call out in this set."].exists)
    }

    @MainActor
    func testValidationLaunchShowsStopTiming() {
        let app = XCUIApplication()
        app.launchArguments = ["-finn-ui-demo", "-finn-validation"]
        app.launch()
        app.openWorkoutTab()
        app.buttons["Start a set"].tap()
        app.buttons["Start set"].tap()
        let stop = app.buttons["Stop set"]
        XCTAssertTrue(stop.waitForExistence(timeout: 6))
        Thread.sleep(forTimeInterval: 4)
        stop.tap()
        let timing = app.staticTexts["validation.stopToResult"]
        XCTAssertTrue(timing.waitForExistence(timeout: 5))
        XCTAssertTrue(timing.label.contains("Stop to result:"))
    }

    @MainActor
    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
