import XCTest

final class SkeletonOverlayUITests: XCTestCase {
    /// the Debug demo feed has hips, knees, and ankles but no picture. It checks that the
    /// skeleton and the knee angle appear during a set, not that they line up with a body.
    @MainActor
    func testDemoSetShowsTheSkeletonWithTheKneeAngle() {
        let app = XCUIApplication()
        app.launchArguments += ["-finn-ui-demo"]
        app.launch()
        app.openWorkoutTab()
        app.buttons["Start a set"].tap()
        app.buttons["Start set"].tap()
        let skeleton = app.descendants(matching: .any)["camera.skeleton"]
        XCTAssertTrue(skeleton.waitForExistence(timeout: 8))
        let value = skeleton.value as? String ?? ""
        XCTAssertTrue(value.contains("Knee"), "skeleton value: \(value)")
        app.buttons["Stop set"].tap()
        let gone = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: skeleton
        )
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 8), .completed)
    }

    /// the demo set's reps shrink after the fourth, so the result has a deepest and a shallowest rep
    @MainActor
    func testResultDrawsTheDeepestAndShallowestRep() {
        let app = XCUIApplication()
        app.launchArguments += ["-finn-ui-demo"]
        app.launch()
        app.openWorkoutTab()
        app.buttons["Start a set"].tap()
        app.buttons["Start set"].tap()
        let stop = app.buttons["Stop set"]
        XCTAssertTrue(stop.waitForExistence(timeout: 6))
        Thread.sleep(forTimeInterval: 4)
        stop.tap()
        XCTAssertTrue(app.staticTexts["Deepest and shallowest rep"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(
            format: "label BEGINSWITH %@", "Deepest rep, rep "
        )).firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(
            format: "label BEGINSWITH %@", "Shallowest rep, rep "
        )).firstMatch.exists)
        app.swipeUp()
        attachScreenshot(named: "Deepest and shallowest rep")
    }

    /// plays a side-view squat video on the camera screen. It runs when the test runner
    /// is given a file, including the repository's synthetic exercise fixture:
    /// `TEST_RUNNER_FINN_VIDEO_FILE=/path/to/video.mp4 xcodebuild test …`. Vision body pose does
    /// not run on the simulator, so also pass `TEST_RUNNER_FINN_VIDEO_POSES`, poses recorded from
    /// the same file on a Mac. `TEST_RUNNER_FINN_VIDEO_SECONDS` sets the set length (default 32).
    @MainActor
    func testVideoFileSetShowsTheSkeletonAndCountsReps() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["FINN_VIDEO_FILE"], !path.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_FINN_VIDEO_FILE to a side-view squat video to run this test.")
        }
        let seconds = Double(environment["FINN_VIDEO_SECONDS"] ?? "") ?? 32
        let app = XCUIApplication()
        app.launchArguments += ["-finn-video-file", path]
        if let poses = environment["FINN_VIDEO_POSES"], !poses.isEmpty {
            app.launchArguments += ["-finn-video-poses", poses]
        }
        app.launch()
        app.openWorkoutTab()
        app.buttons["Start a set"].tap()
        let skeleton = app.descendants(matching: .any)["camera.skeleton"]
        XCTAssertTrue(skeleton.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 1)
        attachScreenshot(named: "Framing with skeleton")
        app.buttons["Start set"].tap()
        let stop = app.buttons["Stop set"]
        XCTAssertTrue(stop.waitForExistence(timeout: 6))
        Thread.sleep(forTimeInterval: seconds / 2)
        attachScreenshot(named: "Mid-set with skeleton")
        Thread.sleep(forTimeInterval: seconds / 2)
        // The countdown can finish before the decoder delivers its first frame.
        // Keep the full playback interval, then allow bounded catch-up on slow hosts.
        if let expected = environment["FINN_VIDEO_EXPECTED_REPS"], let count = Int(expected), count > 0 {
            waitForLiveCount(expected, in: app)
        }
        stop.tap()
        // measured or refused, the result must say something
        // The count is one VoiceOver element containing both the number and its label.
        // Its separate visual caption is only "measured reps" and carries no count.
        let outcome = app.descendants(matching: .any).matching(NSPredicate(
            format: "label MATCHES %@ OR label == %@", "[0-9]+ measured reps", "Couldn’t assess this set"
        ))
        .firstMatch
        XCTAssertTrue(outcome.waitForExistence(timeout: 15))
        attachScreenshot(named: "Result")
        if app.staticTexts["Deepest and shallowest rep"].exists {
            app.swipeUp()
            attachScreenshot(named: "Deepest and shallowest rep")
        }
        print("FINN_VIDEO_RESULT \(outcome.label)")
        if let expected = environment["FINN_VIDEO_EXPECTED_REPS"] {
            XCTAssertEqual(outcome.label, "\(expected) measured reps")
        }
    }

    /// Vision may infer an ankle behind an obstruction. The saved pose file includes person-mask
    /// corroboration: framing says the ankle isn't clear, and the side rubric doesn't measure the
    /// set. Since 15 October the squats are still counted from the hips, without posture advice.
    @MainActor
    func testVideoWithHiddenFeetIsCountedFromTheHips() throws {
        let environment = ProcessInfo.processInfo.environment
        guard
            let video = environment["FINN_VIDEO_OCCLUDED_FILE"],
            let poses = environment["FINN_VIDEO_OCCLUDED_POSES"] else {
            throw XCTSkip("Set the occluded video and pose fixture paths to run this test.")
        }
        let app = XCUIApplication()
        app.launchArguments += ["-finn-video-file", video, "-finn-video-poses", poses]
        app.launch()
        app.openWorkoutTab()
        app.buttons["Start a set"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["camera.skeleton"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["Ankle not clear: step back or add light"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["Hip, knee and ankle visible"].exists)
        app.buttons["Start set"].tap()
        // Start timing after the countdown. The fixture runs for 12.5 seconds,
        // and the simulator can take several seconds to start decoding.
        let stop = app.buttons["Stop set"]
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 15)
        waitForLiveCount("6", in: app)
        stop.tap()
        let outcome = app.descendants(matching: .any).matching(NSPredicate(
            format: "label MATCHES %@", "[0-9]+ measured reps"
        )).firstMatch
        XCTAssertTrue(outcome.waitForExistence(timeout: 15))
        print("FINN_VIDEO_OCCLUDED_RESULT \(outcome.label)")
        XCTAssertEqual(outcome.label, "6 measured reps")
        XCTAssertFalse(app.staticTexts["Couldn’t assess this set"].exists)
        attachScreenshot(named: "Covered feet counted from the hips")
    }

    @MainActor
    private func waitForLiveCount(_ expected: String, in app: XCUIApplication) {
        let reps = app.descendants(matching: .any)["capture.liveReps"]
        let reached = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: reps)
        let result = XCTWaiter().wait(for: [reached], timeout: 20)
        XCTAssertEqual(result, .completed, "Expected \(expected) live reps, saw \(reps.value as? String ?? "none")")
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
