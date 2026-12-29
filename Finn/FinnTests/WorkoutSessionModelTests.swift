import AVFoundation
import Observation
import Testing
@testable import Finn

@MainActor
struct WorkoutSessionModelTests {
    @Test func framingFeedbackNeedsStableVisibleLandmarksAndClearsOnLoss() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        await model.startPreview()
        #expect(model.framingStatus == .checking)

        for index in 0 ..< 5 {
            source.emit(frame(time: Double(index) * 0.1, hipY: 0.42))
        }
        for _ in 0 ..< 30 where model.framingStatus != .landmarksVisible {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(model.framingStatus == .landmarksVisible)

        for index in 5 ..< 10 {
            source.emit(PoseFrame(time: Double(index) * 0.1, subjectCount: 1, joints: [:]))
        }
        for _ in 0 ..< 30 where model.framingStatus != .adjustPosition {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(model.framingStatus == .adjustPosition)
        await model.cancel()
        #expect(model.framingStatus == .checking)
    }

    @Test func framingFeedbackExpiresWhenCameraFramesStop() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        await model.startPreview()
        for index in 0 ..< 5 {
            source.emit(frame(time: Double(index) * 0.1, hipY: 0.42))
        }
        for _ in 0 ..< 30 where model.framingStatus != .landmarksVisible {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(model.framingStatus == .landmarksVisible)
        try await Task.sleep(for: .milliseconds(1_600))
        #expect(model.framingStatus == .checking)
        await model.cancel()
    }

    @Test func startAndStopProducesMeasuredResult() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        await model.startPreview()
        #expect(model.stage == .framing)
        await model.beginSet(countdown: 0)
        #expect(model.stage == .capturing)
        for frame in trace(reps: 6) {
            source.emit(frame)
        }
        await model.endSet()
        #expect(model.isRecording == false)
        guard case .measured(let analysis, _) = model.result else {
            Issue.record("Expected a measured result")
            return
        }
        #expect(analysis.reps.count == 6)
    }

    /// Try Finn's first exercise: the set ends by itself once the target is counted, with no tap
    /// and not hands-free. Another set keeps the target; closing the camera screen clears it.
    @Test func setEndsByItselfAtTheRepTarget() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        model.repTarget = 4
        await model.startPreview()
        await model.beginSet(countdown: 0)
        for frame in trace(reps: 8) { source.emit(frame) }
        try await waitUntil { model.stage == .result }
        #expect(!model.endedHandsFree)
        guard case .measured(let analysis, _) = model.result else {
            Issue.record("Expected a measured result, got \(String(describing: model.result))")
            return
        }
        #expect(analysis.reps.count >= 4)

        await model.startPreview()
        #expect(model.repTarget == 4)
        await model.cancel()
        #expect(model.repTarget == nil)
    }

    /// Start at the phone, walk to the spot, squat, walk back to stop: measured and saved.
    @Test func walkingToTheSpotAndBackIsMeasuredAndSaved() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "FinnWalkTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalSessionStore(url: directory.appending(path: "sessions.json"))
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source, store: store)
        await model.startPreview()
        await model.beginSet(countdown: 0)
        let capture = CaptureTraces.walkIn() + CaptureTraces.squats(reps: 6, from: 2.0)
            + CaptureTraces.walkOut(from: 14.0)
        for frame in capture {
            source.emit(frame)
        }
        await model.endSet()
        guard case .measured(let analysis, _) = model.result else {
            Issue
                .record(
                    "Expected the set between walking in and out to be measured, got \(String(describing: model.result))"
                )
            return
        }
        #expect(analysis.reps.count == 6)
        #expect(model.history.first?.sets.count == 1)
    }

    /// The phone stands a few steps away: the set starts once the athlete holds still in position
    /// and ends once they walk back, and every rep is said aloud.
    @Test func handsFreeSetStartsInPositionAndEndsWhenTheAthleteWalksAway() async throws {
        let source = TestPoseSource()
        let announcer = RecordingAnnouncer()
        let preferences = FinnPreferences(
            defaults: UserDefaults(suiteName: "FinnHandsFree-\(UUID())")!,
            handsFreeByDefault: true
        )
        let model = WorkoutSessionModel(source: source, preferences: preferences, announcer: announcer)
        model.handsFreeCountdown = 0
        #expect(model.handsFree)
        await model.startPreview()
        for frame in CaptureTraces.squats(reps: 0, from: 0, standing: 2.0) {
            source.emit(frame)
        }
        try await waitUntil { model.stage == .capturing }

        // the camera keeps sending frames after the athlete leaves; the set ends about 2 s later.
        for frame in CaptureTraces.squats(reps: 6, from: 2.0) + CaptureTraces.walkOut(
            from: 14.0,
            duration: 4.0
        ) {
            source.emit(frame)
        }
        try await waitUntil { model.stage == .result }
        guard case .measured(let analysis, _) = model.result else {
            Issue.record("Expected a measured hands-free set, got \(String(describing: model.result))")
            return
        }
        #expect(analysis.reps.count == 6)
        #expect(model.endedHandsFree)
        #expect(model.liveRepCount == 6)
        #expect(announcer.phrases.filter { Int($0) != nil } == ["1", "2", "3", "4", "5", "6"])
        #expect(announcer.phrases.last == "6 reps measured")
    }

    /// Sets with movements too shallow to count: after two of them, the next set's setup names the
    /// pattern, and a third set showing it again says so.
    @Test func aRecurringPatternBecomesTheFocusAndIsRecognizedAgain() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "FinnFocusTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalSessionStore(url: directory.appending(path: "sessions.json"))
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source, store: store)
        // six full reps with a shallow dip (0.06 of the frame, under the 0.15 leg-length bottom) after each
        let frames = (0 ... (6 * 30)).map { index -> PoseFrame in
            let phase = Double(index % 30) / 30
            let full = phase < 2.0 / 3 ? 0.20 * (1 - cos(2 * .pi * phase * 1.5)) / 2 : 0
            let dip = phase >= 2.0 / 3 ? 0.06 * (1 - cos(2 * .pi * (phase - 2.0 / 3) * 3)) / 2 : 0
            return frame(time: Double(index) * 0.1, hipY: 0.42 + full + dip)
        }
        for setNumber in 1 ... 3 {
            #expect((model.focus != nil) == (setNumber == 3))
            await model.startPreview()
            await model.beginSet(countdown: 0)
            for frame in frames {
                source.emit(frame)
            }
            await model.endSet()
            guard case .measured = model.result else {
                Issue.record("Expected a measured set \(setNumber), got \(String(describing: model.result))")
                return
            }
            #expect((model.repeatedPattern != nil) == (setNumber == 3))
        }
        #expect(model.focus?.issue == .shallowMovements)
        #expect(model.history.first?.sets.last?.issues?.contains(.shallowMovements) == true)
    }

    @Test func handsFreeOffWaitsForTheStartButton() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        #expect(!model.handsFree)
        await model.startPreview()
        for frame in CaptureTraces.squats(reps: 0, from: 0, standing: 3.0) {
            source.emit(frame)
        }
        try await Task.sleep(for: .milliseconds(200))
        #expect(model.stage == .framing)
        #expect(model.handsFreeProgress == 0)
        await model.cancel()
    }

    @Test func liveCountIsSaidOnlyWhenSpeechIsOn() async throws {
        let source = TestPoseSource()
        let announcer = RecordingAnnouncer()
        let preferences = FinnPreferences(defaults: UserDefaults(suiteName: "FinnQuiet-\(UUID())")!)
        preferences.speaksLive = false
        let model = WorkoutSessionModel(source: source, preferences: preferences, announcer: announcer)
        await model.startPreview()
        await model.beginSet(countdown: 0)
        let frames = trace(reps: 6)
        for frame in frames {
            source.emit(frame)
        }
        try await waitUntil { model.frameCount == frames.count }
        await model.endSet()
        // the live count may still be one rep behind when Stop is tapped right after the last rep.
        #expect((5 ... 6).contains(model.liveRepCount))
        #expect(announcer.phrases.isEmpty)
    }

    /// Each live update is said as one phrase, the count first. Said one by one, a count and two
    /// observations queued at once made the speech synthesizer drop its backlog, count included:
    /// a tired person heard "3", "Range is shorter", "5".
    @Test func eachLiveUpdateIsSaidAsOnePhraseWithTheCountFirst() async throws {
        let source = TestPoseSource()
        let announcer = RecordingAnnouncer()
        let preferences = FinnPreferences(defaults: UserDefaults(suiteName: "FinnSpoken-\(UUID())")!)
        let model = WorkoutSessionModel(source: source, preferences: preferences, announcer: announcer)
        await model.startPreview()
        await model.beginSet(countdown: 0)
        let frames = CaptureTraces.tiringSquats()
        for frame in frames {
            source.emit(frame)
        }
        try await waitUntil { model.frameCount == frames.count }
        let phrases = announcer.phrases
        let counts = phrases.compactMap { Int($0.split(separator: ".").first ?? "") }
        #expect(counts == [1, 2, 3, 4, 5, 6])
        #expect(phrases.count == counts.count, "\(phrases)")
        #expect(phrases.contains { $0.hasPrefix("4. ") }, "\(phrases)")
        await model.cancel()
    }

    /// Returns as soon as the condition holds. The limit only bounds a real hang: on a loaded CI
    /// simulator, with many main-actor tests running at once, the live analysis of a whole set can
    /// take several seconds.
    private func waitUntil(
        _ condition: @MainActor () -> Bool,
        timeout: Duration = .seconds(30)
    ) async throws {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                Issue.record("Timed out waiting for the session")
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    /// The camera source picks a frame's clock when it forwards it; the set starts when the model
    /// reads it. A frame stamped with the preview clock (20 s of framing) can therefore arrive just
    /// after the countdown, ahead of the set's frames from 0 s. It must not become the set's first
    /// frame: the live count stayed silent for 20 s and a short set was refused as lasting -8 s.
    @Test func aFrameStampedBeforeTheSetDoesNotJoinIt() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        await model.startPreview()
        await model.beginSet(countdown: 0)
        source.emit(frame(time: 20.0, hipY: 0.42))
        let frames = trace(reps: 6)
        for frame in frames {
            source.emit(frame)
        }
        try await waitUntil { model.livePose?.time == frames.last?.time }
        #expect(model.frameCount == frames.count)
        #expect((5 ... 6).contains(model.liveRepCount))
        await model.endSet()
        guard case .measured(let analysis, _) = model.result else {
            Issue
                .record(
                    "Expected the set's own frames to be measured, got \(String(describing: model.result))"
                )
            return
        }
        #expect(analysis.reps.count == 6)
        #expect(model.frameCount == 0)
    }

    @Test(arguments: [true, false])
    func losingTheAthleteWithdrawsCoaching(resumesSet: Bool) async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        await model.startPreview()
        await model.beginSet(countdown: 0)
        let frames = trace(reps: 6)
        for frame in frames { source.emit(frame) }
        let last = try #require(frames.last)
        try await waitUntil { model.livePose?.time == last.time }
        #expect(model.liveRepCount >= 5)
        #expect(model.liveCoachMessage != nil)

        // A second person enters and the source cannot identify the athlete.
        for index in 1 ... 40 {
            source.emit(PoseFrame(time: last.time + Double(index) / 10, subjectCount: 2, joints: last.joints))
        }
        try await waitUntil { model.livePose?.time == last.time + 4 }
        #expect(!model.athleteInView)
        #expect(model.liveCoachMessage == nil)
        #expect(model.liveCaption == nil)

        // A bystander after a completed set falls outside its measured window.
        if !resumesSet {
            await model.endSet()
            guard case .measured(let analysis, _) = model.result else {
                Issue.record("The six clear reps must still count")
                return
            }
            #expect(analysis.reps.count == 6)
            #expect(model.liveRepCount == 6)
            return
        }

        // The same interruption between two bouts makes the whole set ambiguous.
        let more = trace(reps: 2).dropFirst().map { $0.retimed(to: last.time + 4 + $0.time) }
        for frame in more { source.emit(frame) }
        try await waitUntil { model.livePose?.time == more.last?.time }
        #expect(model.athleteInView)
        #expect(model.liveCoachMessage == nil)
        await model.endSet()
        guard case .insufficientView = model.result else {
            Issue.record("An ambiguous set must request a retake")
            return
        }
        #expect(model.liveRepCount == 0)
        #expect(model.history.isEmpty)
    }

    @Test func cameraClockRestartClearsPreviousSegmentCoachingAndCount() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        await model.startPreview()
        await model.beginSet(countdown: 0)
        let frames = trace(reps: 6)
        for frame in frames { source.emit(frame) }
        try await waitUntil { model.livePose?.time == frames.last?.time }
        #expect(model.liveRepCount >= 5)
        #expect(model.liveCoachMessage != nil)

        source.emit(frame(time: 0, hipY: 0.42))
        try await waitUntil { model.frameCount == 1 }
        #expect(model.liveRepCount == 0)
        #expect(model.liveCoachMessage == nil)
        #expect(model.liveCaption == nil)
        await model.cancel()
    }

    /// Hands-free in a dim room, or standing just outside the picture: Vision finds nobody. Finn
    /// says so to the person a few steps away, and after a minute with nobody in view it closes the
    /// camera, so the screen can lock and the camera and Vision stop.
    @Test func framingWithNobodyInViewSaysSoAndClosesTheCamera() async throws {
        let source = TestPoseSource()
        let announcer = RecordingAnnouncer()
        let preferences = FinnPreferences(
            defaults: UserDefaults(suiteName: "FinnNobody-\(UUID())")!,
            handsFreeByDefault: true
        )
        let model = WorkoutSessionModel(source: source, preferences: preferences, announcer: announcer)
        await model.startPreview()
        var time = 0.0
        while time < 70 {
            source.emit(PoseFrame(time: time, subjectCount: 0, joints: [:], athleteTracking: .hidden))
            time += CaptureTraces.step
        }
        try await waitUntil { model.stage == .ready }
        #expect(model.stage == .ready)
        #expect(source.stopCount >= 1)
        let help = announcer.phrases.filter { $0 == "Finn can’t see you. Step into view or add light" }
        #expect((5 ... 8).contains(help.count), "\(announcer.phrases)")
        #expect(model.framingClosedNote == "Finn closed the camera after a minute without seeing anyone.")
        await model.startPreview()
        #expect(model.framingClosedNote == nil)
        await model.cancel()
    }

    /// The phone left on the camera screen with a person in view but no set started (an ankle
    /// behind furniture, or they gave up): framing closes by itself after three minutes.
    @Test func framingWithoutASetClosesAfterThreeMinutes() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        await model.startPreview()
        var time = 0.0
        while time < 175 {
            source.emit(CaptureTraces.frame(time: time, hipY: 0.42, ankleX: 0.51, legs: true))
            time += CaptureTraces.step
        }
        try await waitUntil { model.livePose.map { $0.time >= 174.9 } ?? false }
        #expect(model.stage == .framing)
        while time < 185 {
            source.emit(CaptureTraces.frame(time: time, hipY: 0.42, ankleX: 0.51, legs: true))
            time += CaptureTraces.step
        }
        try await waitUntil { model.stage == .ready }
        #expect(model.stage == .ready)
        #expect(source.stopCount >= 1)
        #expect(model.framingClosedNote == "Finn closed the camera after 3 minutes without a set.")
    }

    /// After every set the model read the whole history three times (two of them itself) and
    /// rewrote it on the main actor before the result appeared, more slowly as history grew. A set
    /// now writes its session once and updates the list in memory.
    @Test func aMeasuredSetDoesNotReadTheHistoryAgain() async throws {
        let store = CountingSessionStore()
        let source = TestPoseSource()
        let suite = "FinnCounting-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let shared = SharedSetStore(defaults: defaults)
        let model = WorkoutSessionModel(source: source, store: WidgetSharingSessionStore(
            base: store, shared: shared, widgetsChanged: {}
        ))
        #expect(store.loads == 1)
        for _ in 0 ..< 2 {
            await model.startPreview()
            await model.beginSet(countdown: 0)
            for frame in trace(reps: 6) {
                source.emit(frame)
            }
            await model.endSet()
        }
        #expect(store.loads == 1)
        #expect(store.saves == 2)
        #expect(model.history == store.sessions)
        #expect(model.history.first?.sets.count == 2)
        #expect(shared.read()?.reps == 6)
        model.deleteHistory(id: try #require(model.history.first?.id))
        #expect(model.history.isEmpty)
        #expect(shared.read() == nil)
        #expect(store.loads == 1)
        model.retryHistory()
        #expect(store.loads == 2)
    }

    /// While framing, the camera screen's hint and focus line read the model on every redraw. They
    /// read `livePose`, new on every frame, so the whole screen was rebuilt 15 times a second and
    /// the focus recomputed over the full history. What they read now changes only when its value does.
    @Test func framingTextIsNotInvalidatedByEveryFrame() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        await model.startPreview()
        source.emit(CaptureTraces.frame(time: 0, hipY: 0.42, ankleX: 0.51, legs: true))
        try await waitUntil { model.athleteInView }
        let changes = ChangeCounter()
        withObservationTracking {
            _ = model.athleteInView
            _ = model.captureFocus
        } onChange: {
            changes.count += 1
        }
        for index in 1 ... 10 {
            source.emit(CaptureTraces.frame(
                time: Double(index) * CaptureTraces.step,
                hipY: 0.42,
                ankleX: 0.51,
                legs: true
            ))
        }
        try await waitUntil { model.livePose?.time == 10 * CaptureTraces.step }
        #expect(changes.count == 0)
        source.emit(PoseFrame(time: 1, subjectCount: 0, joints: [:], athleteTracking: .hidden))
        try await waitUntil { !model.athleteInView }
        #expect(changes.count == 1)
        await model.cancel()
    }

    @Test func stopTimingUsesTapInstantAndClearsForNextSet() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        await model.startPreview()
        await model.beginSet(countdown: 0)
        for frame in trace(reps: 6) {
            source.emit(frame)
        }
        let tappedAt = ContinuousClock.now.advanced(by: .milliseconds(-20))
        await model.endSet(tappedAt: tappedAt)
        #expect((model.lastStopToResultMilliseconds ?? -1) >= 20)
        await model.startPreview()
        #expect(model.lastStopToResultMilliseconds == nil)
        await model.cancel()
    }

    @Test func shortSetAbstains() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        await model.startPreview()
        await model.beginSet(countdown: 0)
        source.emit(frame(time: 0, hipY: 0.42))
        await model.endSet()
        guard case .insufficientView = model.result else {
            Issue.record("A short set must not be presented as measured")
            return
        }
    }

    @Test func backgroundStopsCapture() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        await model.startPreview()
        await model.beginSet(countdown: 0)
        await model.backgrounded()
        #expect(model.isRecording == false)
        #expect(source.stopCount == 1)
        #expect(model.stage == .ready)
    }

    @Test func deniedPermissionDoesNotShowRecording() async throws {
        let source = TestPoseSource()
        source.startError = .denied
        let model = WorkoutSessionModel(source: source)
        await model.startPreview()
        #expect(model.isRecording == false)
        #expect(model.stage == .error(.permissionDenied))
    }

    @Test func resettingPreferencesDropsHeartRateFromTheEarlierConsent() async throws {
        let defaults = try #require(UserDefaults(suiteName: "FinnConsent-\(UUID())"))
        let preferences = FinnPreferences(defaults: defaults)
        let model = WorkoutSessionModel(source: TestPoseSource(), preferences: preferences)
        model.personalisesWithHealth = true
        await model.startPreview()
        await model.beginSet(countdown: 0)
        model.receiveHeartRate(120, at: .now)
        #expect(model.currentHeartRate == 120)
        #expect(model.setHeartRateReadings == [120])
        await model.cancel()
        preferences.resetLocalChoices()
        model.reloadPreferences()
        model.personalisesWithHealth = true
        #expect(model.currentHeartRate == nil)
        #expect(model.setHeartRateReadings.isEmpty)
        preferences.resetLocalChoices()
    }

    @Test func cancelledPreparationCannotStartANewPreview() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        await model.startPreview()
        source.holdsPreparation = true
        let beginning = Task { await model.beginSet(countdown: 0) }
        try await waitUntil { source.preparation != nil }
        await model.cancel()
        await model.startPreview()
        source.preparation?.resume()
        await beginning.value
        #expect(model.stage == .framing)
        await model.cancel()
    }

    @Test func aCancelledCameraRequestCannotFailANewerRetry() async throws {
        let source = TestPoseSource()
        source.holdsStarts = true
        let model = WorkoutSessionModel(source: source)
        let first = Task { await model.startPreview() }
        try await waitUntil { source.starts.count == 1 }
        await model.cancel()
        let retry = Task { await model.startPreview() }
        try await waitUntil { source.starts.count == 2 }
        source.starts.removeFirst().resume(throwing: CameraSourceError.cancelled)
        await first.value
        #expect(model.stage == .openingCamera)
        source.starts.removeFirst().resume()
        await retry.value
        #expect(model.stage == .framing)
        await model.cancel()
    }

    @Test func unavailableCameraDoesNotOfferSettingsRecovery() async throws {
        let source = TestPoseSource()
        source.startError = .unavailable
        let model = WorkoutSessionModel(source: source)
        await model.startPreview()
        #expect(model.stage == .error(.unavailable))
        #expect(model.isRecording == false)
        #expect(CameraIssue.unavailable.offersSettings == false)
    }

    @Test func durationLimitReviewsCollectedSet() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        await model.startPreview()
        await model.beginSet(countdown: 0)
        for sample in trace(reps: 6) {
            source.emit(sample)
        }
        source.finishAtLimit()
        for _ in 0 ..< 100 where model.stage != .result {
            try? await Task.sleep(for: .milliseconds(10))
        }
        guard case .measured(let analysis, _) = model.result else {
            Issue.record("Time limit should review the measured set")
            return
        }
        #expect(analysis.reps.count == 6)
        #expect(model.lastStopToResultMilliseconds == nil)
    }

    /// The 2-minute limit, or the camera stopping, cuts the set halfway down a rep. That cut is
    /// Finn's, not a movement the athlete left unfinished: it is not noted or saved as one, and
    /// the limit is said with the result.
    @Test func aCutMidRepIsNotTheAthletesUnfinishedRep() async throws {
        for atLimit in [true, false] {
            let source = TestPoseSource()
            let announcer = RecordingAnnouncer()
            let preferences = FinnPreferences(defaults: UserDefaults(suiteName: "FinnCut-\(UUID())")!)
            let model = WorkoutSessionModel(source: source, preferences: preferences, announcer: announcer)
            await model.startPreview()
            await model.beginSet(countdown: 0)
            // six 2 s reps, cut at the bottom of the sixth.
            let frames = CaptureTraces.squats(reps: 6, from: 0).filter { $0.time <= 11.0 }
            for frame in frames {
                source.emit(frame)
            }
            try await waitUntil { model.frameCount == frames.count }
            if atLimit {
                source.finishAtLimit()
            } else {
                source.finishUnexpectedly()
            }
            try await waitUntil { model.stage == .result }
            guard case .measured(let analysis, _) = model.result else {
                Issue
                    .record(
                        "Expected the reps before the cut to be measured, got \(String(describing: model.result))"
                    )
                return
            }
            #expect(analysis.reps.count == 5)
            #expect(
                model.currentSession?.sets.last?.issues?.contains(.unfinishedLastRep) == false,
                "at limit: \(atLimit)"
            )
            #expect(model.movementNote == nil, "at limit: \(atLimit)")
            #expect(model.endedAtLimit == atLimit)
            #expect(model.endedEarly == !atLimit)
            if atLimit {
                #expect(
                    announcer.phrases.last == "2-minute limit reached. 5 reps measured",
                    "\(announcer.phrases)"
                )
            }
        }
    }

    @Test func cancellingCountdownNeverRecords() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        await model.startPreview()
        let countdown = Task { await model.beginSet(countdown: 1) }
        await Task.yield()
        await model.cancel()
        await countdown.value
        #expect(model.stage == .ready)
        #expect(model.isRecording == false)
    }

    @Test func interruptedCaptureHasNoMeasuredClaim() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        await model.startPreview()
        await model.beginSet(countdown: 0)
        source.finishUnexpectedly()
        for _ in 0 ..< 100 where model.stage != .result {
            try? await Task.sleep(for: .milliseconds(10))
        }
        guard case .interrupted = model.result else {
            Issue.record("Interrupted capture must not be called measured")
            return
        }
        #expect(model.isRecording == false)
    }

    @Test func aCameraStopAfterSeveralRepsKeepsWhatWasCaptured() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        await model.startPreview()
        await model.beginSet(countdown: 0)
        let frames = trace(reps: 6)
        for frame in frames {
            source.emit(frame)
        }
        try await waitUntil { model.frameCount == frames.count }
        source.finishUnexpectedly()
        try await waitUntil { model.stage == .result }
        guard case .measured(let analysis, _) = model.result else {
            Issue.record("The captured reps should be reviewed, got \(String(describing: model.result))")
            return
        }
        #expect(analysis.reps.count == 6)
        #expect(model.endedEarly)
    }

    @Test func comparisonGapSaysWhenAnEarlierSetHadTooFewReps() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        for reps in [3, 6] {
            await model.startPreview()
            await model.beginSet(countdown: 0)
            for frame in trace(reps: reps) {
                source.emit(frame)
            }
            await model.endSet()
        }
        #expect(model.comparison == nil)
        #expect(model.comparisonGap == .tooFewReps)
    }

    @Test func retakeAdviceMatchesTheReason() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        // legs never in view: the general advice about keeping the joints visible applies.
        await model.startPreview()
        await model.beginSet(countdown: 0)
        for index in 0 ... 40 {
            source.emit(PoseFrame(time: Double(index) * 0.1, subjectCount: 1, joints: [
                .leftHip: JointPoint(x: 0.47, y: 0.42, confidence: 0.99),
            ]))
        }
        await model.endSet()
        #expect(model.retakeHint == ExerciseDefinition.squat.copy.retakeHint)
        // Too short: the reason already says what to do.
        await model.startPreview()
        await model.beginSet(countdown: 0)
        for index in 0 ... 5 {
            source.emit(frame(time: Double(index) * 0.1, hipY: 0.42))
        }
        await model.endSet()
        guard case .insufficientView = model.result else {
            Issue.record("A short set must be refused")
            return
        }
        #expect(model.retakeHint == nil)
    }

    @Test func stableSetHasNoCue() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        await model.startPreview()
        await model.beginSet(countdown: 0)
        for sample in trace(reps: 6) {
            source.emit(sample)
        }
        await model.endSet()
        guard case .measured(_, let cue) = model.result else {
            Issue.record("Expected measured set")
            return
        }
        #expect(cue == nil)
    }

    @Test func angledSetKeepsCountButWithholdsRangeAdvice() async throws {
        let suite = "FinnAngledCue-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = FinnPreferences(defaults: defaults)
        preferences.recognisesExercise = false
        preferences.checksCameraAngle = true
        let frames = (0 ... 120).map { index -> PoseFrame in
            let phase = Double(index % 20) / 20
            let amplitude = index / 20 >= 4 ? 0.16 : 0.22
            let pose = frame(
                time: Double(index) * 0.1,
                hipY: 0.42 + amplitude * (1 - cos(2 * .pi * phase)) / 2
            )
            return PoseFrame(
                time: pose.time,
                subjectCount: 1,
                joints: pose.joints,
                profileDeviationDegrees: 45
            )
        }
        guard case .analyzed(let analysis) = ExerciseAnalyzer.analyse(frames, as: .squat) else {
            Issue.record("The angled set should retain measurable reps")
            return
        }
        #expect(analysis.reps.count == 6)
        #expect(CueSelector.select(from: analysis, exercise: .squat)?.kind == .rangeDecreased)

        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source, preferences: preferences)
        await model.startPreview()
        await model.beginSet(countdown: 0)
        for pose in frames {
            source.emit(pose)
        }
        await model.endSet()
        guard case .measured(let result, let cue) = model.result else {
            Issue.record("An angled view should keep its measured rep count")
            return
        }
        #expect(result.reps.count == 6)
        #expect(cue == nil)
        #expect(model.movementNote?.contains("Turn a little more side-on") == true)
    }

    @Test func noCompleteRepOffersRetake() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        await model.startPreview()
        await model.beginSet(countdown: 0)
        for index in 0 ... 40 {
            source.emit(frame(time: Double(index) * 0.1, hipY: 0.42))
        }
        await model.endSet()
        guard case .insufficientView = model.result else {
            Issue.record("A stationary trace should offer a retake")
            return
        }
        #expect(model.currentSession == nil)
    }

    @Test func backgroundKeepsFinishedResult() async throws {
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source)
        await model.startPreview()
        await model.beginSet(countdown: 0)
        for sample in trace(reps: 6) {
            source.emit(sample)
        }
        await model.endSet()
        await model.backgrounded()
        guard case .measured = model.result else {
            Issue.record("Completed review should survive backgrounding")
            return
        }
    }

    @Test func secondSetPersistsAndComparesWithinSession() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "FinnModelTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalSessionStore(url: directory.appending(path: "sessions.json"))
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source, store: store)

        await model.startPreview()
        await model.beginSet(countdown: 0)
        for sample in trace(reps: 6, amplitude: 0.20) {
            source.emit(sample)
        }
        await model.endSet()
        let sessionID = try #require(model.currentSession?.id)

        await model.startPreview()
        await model.beginSet(countdown: 0)
        for sample in trace(reps: 6, amplitude: 0.13) {
            source.emit(sample)
        }
        await model.endSet()

        #expect(model.currentSession?.id == sessionID)
        #expect(model.currentSession?.sets.count == 2)
        #expect(model.comparison?.rangeDirection == .shorter)
        #expect(try store.load().first?.sets.count == 2)
    }

    @Test func temporarilyUnavailableHistoryCanRetryAndSaveCurrentSet() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "FinnUnavailableStore-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appending(path: "sessions.json", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: storeURL, withIntermediateDirectories: true)
        let store = LocalSessionStore(url: storeURL)
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source, store: store)
        #expect(model.historyIssue == .unavailable)

        await model.startPreview()
        await model.beginSet(countdown: 0)
        for sample in trace(reps: 6) {
            source.emit(sample)
        }
        await model.endSet()
        let pendingID = try #require(model.currentSession?.id)
        #expect(model.currentSession?.sets.count == 1)
        #expect(model.historyIssue == .unavailable)

        model.recoverHistory()
        #expect(FileManager.default.fileExists(atPath: storeURL.path))
        #expect(model.historyIssue == .unavailable)

        await model.finishSession()
        #expect(model.currentSession == nil)
        try FileManager.default.removeItem(at: storeURL)
        model.retryHistory()
        #expect(model.historyIssue == nil)
        #expect(model.history.first?.id == pendingID)
        #expect(try store.load().first?.sets.count == 1)
    }

    @Test func corruptHistoryNeedsExplicitRecovery() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "FinnCorruptModelStore-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appending(path: "sessions.json")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("broken".utf8).write(to: storeURL)
        let model = WorkoutSessionModel(
            source: TestPoseSource(),
            store: LocalSessionStore(url: storeURL)
        )
        #expect(model.historyIssue == .corrupted)
        #expect(FileManager.default.fileExists(atPath: storeURL.path))
        model.retryHistory()
        #expect(model.historyIssue == .corrupted)
        #expect(FileManager.default.fileExists(atPath: storeURL.path))
        model.recoverHistory()
        #expect(model.historyIssue == nil)
        #expect(!FileManager.default.fileExists(atPath: storeURL.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .contains(where: { $0.hasPrefix("sessions-corrupt-") }))
    }

    @Test func failedDeleteAllNeverResavesAnUnsavedSet() async throws {
        let store = ToggleSessionStore()
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source, store: store)
        await model.startPreview()
        await model.beginSet(countdown: 0)
        for sample in trace(reps: 6) {
            source.emit(sample)
        }
        await model.endSet()
        #expect(model.historyIssue == .unavailable)
        #expect(model.currentSession?.sets.count == 1)

        model.deleteAllData()
        #expect(model.historyIssue == .unavailable)
        store.blocked = false
        model.retryHistory()
        #expect(model.historyIssue == nil)
        #expect(model.history.isEmpty)
        #expect(try store.load().isEmpty)
    }

    @Test func failedDeleteOneNeverResavesThatPendingSet() async throws {
        let store = ToggleSessionStore()
        let source = TestPoseSource()
        let model = WorkoutSessionModel(source: source, store: store)
        await model.startPreview()
        await model.beginSet(countdown: 0)
        for sample in trace(reps: 6) {
            source.emit(sample)
        }
        await model.endSet()
        let id = try #require(model.currentSession?.id)

        model.deleteHistory(id: id)
        #expect(model.historyIssue == .unavailable)
        store.blocked = false
        model.retryHistory()
        #expect(model.historyIssue == nil)
        #expect(model.history.isEmpty)
        #expect(try store.load().isEmpty)
    }

    @Test func partiallyFailedDeleteAllIsRetriedBeforeReportingSuccess() throws {
        let store = ToggleSessionStore()
        store.blocked = false
        let id = UUID()
        _ = try store.save(WorkoutSessionSummary(id: id, startedAt: .now, sets: []))
        let model = WorkoutSessionModel(source: TestPoseSource(), store: store)
        #expect(model.history.count == 1)

        store.failNextDeleteAllAfterClearing = true
        model.deleteAllData()
        #expect(model.historyIssue == .unavailable)
        #expect(store.deleteAllAttempts == 1)
        model.retryHistory()
        #expect(store.deleteAllAttempts == 2)
        #expect(model.historyIssue == nil)
        #expect(model.history.isEmpty)
    }

    @Test func failedDeleteOneIsRetriedOnExistingSavedSession() throws {
        let store = ToggleSessionStore()
        store.blocked = false
        let id = UUID()
        _ = try store.save(WorkoutSessionSummary(id: id, startedAt: .now, sets: []))
        let model = WorkoutSessionModel(source: TestPoseSource(), store: store)
        #expect(model.history.map(\.id) == [id])

        store.blocked = true
        model.deleteHistory(id: id)
        #expect(model.historyIssue == .unavailable)
        store.blocked = false
        model.retryHistory()
        #expect(model.historyIssue == nil)
        #expect(model.history.isEmpty)
        #expect(try store.load().isEmpty)
    }

    private func trace(reps: Int, amplitude: Double = 0.20) -> [PoseFrame] {
        (0 ... (reps * 20)).map { index in
            let phase = Double(index % 20) / 20
            return frame(
                time: Double(index) * 0.1,
                hipY: 0.42 + amplitude * (1 - cos(2 * .pi * phase)) / 2
            )
        }
    }

    private func frame(time: Double, hipY: Double) -> PoseFrame {
        PoseFrame(time: time, subjectCount: 1, joints: [
            .leftHip: JointPoint(x: 0.47, y: hipY, confidence: 0.99),
            .leftKnee: JointPoint(x: 0.49, y: 0.70, confidence: 0.99),
            .leftAnkle: JointPoint(x: 0.51, y: 0.90, confidence: 0.99),
            .rightHip: JointPoint(x: 0.53, y: hipY, confidence: 0.99),
            .rightKnee: JointPoint(x: 0.55, y: 0.70, confidence: 0.99),
            .rightAnkle: JointPoint(x: 0.57, y: 0.90, confidence: 0.99),
        ])
    }
}

/// Counts Observation change notifications.
nonisolated private final class ChangeCounter: @unchecked Sendable {
    var count = 0
}

/// History in memory, counting how often the model reads and writes it.
nonisolated private final class CountingSessionStore: SessionStoring, @unchecked Sendable {
    private(set) var sessions: [WorkoutSessionSummary] = []
    private(set) var loads = 0
    private(set) var saves = 0

    func load() throws -> [WorkoutSessionSummary] {
        loads += 1
        return sessions
    }

    func save(_ session: WorkoutSessionSummary) throws -> [WorkoutSessionSummary] {
        saves += 1
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index] = session
        } else {
            sessions.append(session)
        }
        return sessions
    }

    func delete(id: UUID) throws -> [WorkoutSessionSummary] {
        sessions.removeAll { $0.id == id }
        return sessions
    }

    func deleteAll() throws {
        sessions = []
    }

    func recoverCorruptStore() throws -> URL {
        throw SessionStoreError.notCorrupted
    }
}

nonisolated private final class ToggleSessionStore: SessionStoring, @unchecked Sendable {
    nonisolated(unsafe) var blocked = true
    nonisolated(unsafe) var failNextDeleteAllAfterClearing = false
    private(set) var deleteAllAttempts = 0
    private var sessions: [WorkoutSessionSummary] = []

    func load() throws -> [WorkoutSessionSummary] {
        if blocked {
            throw CocoaError(.fileReadNoPermission)
        }
        return sessions
    }

    func save(_ session: WorkoutSessionSummary) throws -> [WorkoutSessionSummary] {
        if blocked {
            throw CocoaError(.fileWriteNoPermission)
        }
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index] = session
        } else {
            sessions.append(session)
        }
        return sessions
    }

    func delete(id: UUID) throws -> [WorkoutSessionSummary] {
        if blocked {
            throw CocoaError(.fileWriteNoPermission)
        }
        sessions.removeAll { $0.id == id }
        return sessions
    }

    func deleteAll() throws {
        deleteAllAttempts += 1
        if blocked {
            throw CocoaError(.fileWriteNoPermission)
        }
        sessions = []
        if failNextDeleteAllAfterClearing {
            failNextDeleteAllAfterClearing = false
            throw CocoaError(.fileWriteUnknown)
        }
    }

    func recoverCorruptStore() throws -> URL {
        throw SessionStoreError.notCorrupted
    }
}

@MainActor
private final class TestPoseSource: PoseStreaming {
    let previewSession = AVCaptureSession()
    var endedAtLimit = false
    var startError: CameraSourceError?
    var holdsPreparation = false
    var preparation: CheckedContinuation<Void, Never>?
    var holdsStarts = false
    var starts: [CheckedContinuation<Void, Error>] = []
    var stopCount = 0
    private var continuation: AsyncStream<PoseFrame>.Continuation?

    func prepareForSet() async {
        if holdsPreparation { await withCheckedContinuation { preparation = $0 } }
    }

    func start() async throws -> AsyncStream<PoseFrame> {
        if holdsStarts { try await withCheckedThrowingContinuation { starts.append($0) } }
        if let startError {
            throw startError
        }
        return AsyncStream { continuation in self.continuation = continuation }
    }

    func stop() async {
        stopCount += 1
        continuation?.finish()
        continuation = nil
    }

    func emit(_ frame: PoseFrame) {
        continuation?.yield(frame)
    }

    func finishAtLimit() {
        endedAtLimit = true
        continuation?.finish()
        continuation = nil
    }

    func finishUnexpectedly() {
        continuation?.finish()
        continuation = nil
    }
}

@MainActor
private final class RecordingAnnouncer: LiveAnnouncing {
    private(set) var phrases: [String] = []
    func announce(_ text: String) {
        phrases.append(text)
    }
}

/// 13 October: push-ups filmed while Squat was chosen were refused for the squat's joints, with no
/// word about push-ups. The app now remembers the chosen exercise and says which one it saw.
@MainActor
struct ChosenExerciseTests {
    @Test func theAppRemembersTheChosenExerciseAcrossLaunches() throws {
        let defaults = try #require(UserDefaults(suiteName: "FinnChosen-\(UUID())"))
        let preferences = FinnPreferences(defaults: defaults, remembersExercise: true)
        let first = WorkoutSessionModel(source: TestPoseSource(), preferences: preferences)
        #expect(first.selectedExercise == .bodyweightSquat)
        first.selectedExercise = .pushUp
        let relaunched = WorkoutSessionModel(source: TestPoseSource(), preferences: preferences)
        #expect(relaunched.selectedExercise == .pushUp)

        // tests and demo input keep starting on the squat.
        let plain = FinnPreferences(defaults: defaults)
        #expect(WorkoutSessionModel(source: TestPoseSource(), preferences: plain)
            .selectedExercise == .bodyweightSquat)
    }

    @Test func pushUpsFilmedWithSquatChosenSaySoInsteadOfOnlyAskingForTheLegs() async throws {
        let source = TestPoseSource()
        let defaults = try #require(UserDefaults(suiteName: "FinnChosen-\(UUID())"))
        let model = WorkoutSessionModel(source: source, preferences: FinnPreferences(defaults: defaults))
        model.recognisesExercise = false
        #expect(model.selectedExercise == .bodyweightSquat)
        await model.startPreview()
        await model.beginSet(countdown: 0)
        var time = 0.0
        for _ in 0 ..< 5 {
            var t = 0.0
            while t < 2.0 {
                let bend = 70 * (1 - cos(2 * .pi * t / 2.0)) / 2
                source.emit(CaptureTraces.pushUpFrame(
                    time: time,
                    elbowBend: bend,
                    wristX: 0.62,
                    wristY: 0.86
                ))
                t += CaptureTraces.step
                time += CaptureTraces.step
            }
        }
        await model.endSet()
        guard case .insufficientView = model.result else {
            Issue.record("Expected the squat to be refused, got \(String(describing: model.result))")
            return
        }
        let hint = try #require(model.retakeHint)
        #expect(hint.contains("5 push-ups"))
        #expect(hint.contains("choose Push-up"))
    }

    /// Hidden feet: the squats are counted from the hips, and no other exercise is suggested.
    @Test func aSquatWithHiddenFeetSuggestsNoOtherExercise() async throws {
        let source = TestPoseSource()
        let defaults = try #require(UserDefaults(suiteName: "FinnChosen-\(UUID())"))
        let model = WorkoutSessionModel(source: source, preferences: FinnPreferences(defaults: defaults))
        model.recognisesExercise = false
        await model.startPreview()
        await model.beginSet(countdown: 0)
        for frame in CaptureTraces.squats(reps: 6, from: 0) {
            source.emit(CaptureTraces.frame(
                time: frame.time,
                hipY: frame.joints[.leftHip]?.y ?? 0.42,
                ankleX: 0.51,
                legs: true,
                ankle: false
            ))
        }
        await model.endSet()
        guard case .measured(let analysis, let cue) = model.result else {
            Issue
                .record(
                    "Expected the squats to be counted from the hips, got \(String(describing: model.result))"
                )
            return
        }
        #expect(analysis.reps.count == 6)
        #expect(cue == nil)
        #expect(model.retakeHint?.contains("Finn counted") != true)
    }

    /// Push-ups filmed from the front, the phone on the floor (15 October): counted, and the result
    /// says Finn checks push-up form from the side only. The range observation, read from an elbow
    /// angle the view bent, must not follow below it. From the side, the same reps get it.
    @Test func frontOnPushUpsGetNoRangeAdviceEvenWhenTheRangeShrinks() async throws {
        func measure(deviation: Double?) async throws -> (cue: Cue?, reps: Int, notes: [String], hasRangeDetails: Bool, supportsComparison: Bool) {
            let source = TestPoseSource()
            let defaults = try #require(UserDefaults(suiteName: "FinnFront-\(UUID())"))
            let model = WorkoutSessionModel(source: source, preferences: FinnPreferences(defaults: defaults))
            model.recognisesExercise = false
            model.selectedExercise = .pushUp
            await model.startPreview()
            await model.beginSet(countdown: 0)
            var time = 0.0
            for rep in 0 ..< 6 {
                let depth = rep < 2 ? 90.0 : 55.0
                var t = 0.0
                while t < 2.0 {
                    let bend = depth * (1 - cos(2 * .pi * t / 2.0)) / 2
                    let pose = CaptureTraces.pushUpFrame(
                        time: time,
                        elbowBend: bend,
                        wristX: 0.62,
                        wristY: 0.86
                    )
                    source.emit(PoseFrame(
                        time: pose.time,
                        subjectCount: 1,
                        joints: pose.joints,
                        profileDeviationDegrees: deviation,
                        athleteTracking: .tracked
                    ))
                    t += CaptureTraces.step
                    time += CaptureTraces.step
                }
            }
            await model.endSet()
            guard case .measured(let analysis, let cue) = model.result else {
                Issue.record("Expected the push-ups to be counted, got \(String(describing: model.result))")
                return (nil, 0, [], false, false)
            }
            return (cue, analysis.reps.count, model.formNotes, model.repExtremes != nil,
                    model.currentSession?.sets.last?.rangeComparisonSupported != false)
        }
        // from the side the same reps get advice (the shallow reps trip the depth check first).
        let side = try await measure(deviation: nil)
        #expect(side.reps == 6)
        #expect(side.cue != nil)
        #expect(side.supportsComparison)
        let front = try await measure(deviation: 84)
        #expect(front.reps == 6)
        #expect(front.cue == nil)
        #expect(!front.hasRangeDetails)
        #expect(!front.supportsComparison)
        #expect(front.notes.first?.hasPrefix("Finn checks push-up form from the side only.") == true)
    }
}
