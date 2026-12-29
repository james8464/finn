import Foundation
import Testing
@testable import Finn

nonisolated struct WatchMessagesTests {
    private let full = WatchState(
        stage: .capturing,
        countdown: 0,
        exercise: "Squat",
        reps: 5,
        caption: "Rep 5 was faster than your first reps",
        haptic: .observation,
        summary: nil,
        wristControls: true,
        handsFree: true,
        demoInput: false,
        sentAt: 1_791_000_000.25
    )

    @Test func activationRetriesAfterFailureOrMissingCallback() {
        var activation = WatchActivation()
        let first = activation.beginIfNeeded(needsActivation: true, now: 0)
        let duplicate = activation.beginIfNeeded(needsActivation: true, now: 1)
        #expect(first && !duplicate)

        activation.completed()
        let retry = activation.beginIfNeeded(needsActivation: true, now: 2)
        let pending = activation.beginIfNeeded(needsActivation: true, now: 16)
        let timeout = activation.beginIfNeeded(needsActivation: true, now: 17)
        #expect(retry && !pending && timeout)

        activation.completed()
        let active = activation.beginIfNeeded(needsActivation: false, now: 42)
        #expect(!active)
    }

    @Test func contextAndLiveMessagesTapOnceOnlyOnLiveDelivery() {
        var taps = WatchTargetTaps()
        let start = WatchState(stage: .capturing, reps: 6, target: 8, sentAt: 10, setID: "set")
        let rep = WatchState(stage: .capturing, reps: 7, target: 8, sentAt: 11, setID: "set")
        let target = WatchState(stage: .capturing, reps: 8, target: 8, sentAt: 12, setID: "set")

        let live = taps.receive(rep, after: start, live: true, now: 11)
        let saved = taps.receive(rep, after: rep, live: false, now: 11)
        let duplicate = taps.receive(rep, after: rep, live: true, now: 11)
        #expect(live == .rep && saved == .none && duplicate == .none)

        let context = taps.receive(target, after: rep, live: false, now: 12)
        let delayed = taps.receive(rep, after: target, live: true, now: 12)
        let matching = taps.receive(target, after: target, live: true, now: 12)
        let repeated = taps.receive(target, after: target, live: true, now: 12)
        #expect(context == .none && delayed == .none && matching == .end && repeated == .none)
    }

    @Test func expiredAndSupersededContextsNeverTap() {
        var taps = WatchTargetTaps()
        let start = WatchState(stage: .capturing, reps: 0, target: 2, sentAt: 10, setID: "set")
        let rep = WatchState(stage: .capturing, reps: 1, target: 2, sentAt: 11, setID: "set")
        let context = taps.receive(rep, after: start, live: false, now: 11)
        let stale = taps.receive(rep, after: rep, live: true, now: 26)
        let next = WatchState(stage: .ready, sentAt: 27)
        let superseded = taps.receive(next, after: rep, live: false, now: 27)
        let matching = taps.receive(next, after: next, live: true, now: 27)
        #expect(context == .none && stale == .none && superseded == .none && matching == .none)
    }

    @Test func everyStateRoundTrips() {
        for stage in WatchStage.allCases {
            for haptic in WatchHaptic.allCases {
                var state = full
                state.stage = stage
                state.haptic = haptic
                state.countdown = stage == .countdown ? 3 : 0
                state.summary = stage == .result ? "6 reps measured." : nil
                #expect(WatchState(message: state.message()) == state)
            }
        }
        let empty = WatchState()
        #expect(WatchState(message: empty.message()) == empty)
    }

    /// WatchConnectivity carries property lists only: the message must serialise, nil values left out.
    @Test func stateIsAPropertyListAndSurvivesSerialization() throws {
        for state in [
            full,
            WatchState(
                stage: .result,
                exercise: "Push-up",
                reps: 1,
                summary: "1 rep measured.",
                wristControls: false,
                demoInput: true,
                sentAt: 12
            )
        ] {
            let message = state.message()
            #expect(!message.values.contains { $0 is NSNull })
            let data = try PropertyListSerialization.data(
                fromPropertyList: message,
                format: .binary,
                options: 0
            )
            let decoded = try #require(
                try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            )
            #expect(WatchState(message: decoded) == state)
        }
        var noCaption = full
        noCaption.caption = nil
        #expect(noCaption.message()[WatchMessageKey.caption] == nil)
        #expect(noCaption.message()[WatchMessageKey.summary] == nil)
    }

    @Test func commandsRoundTripAndAreNotStates() throws {
        for command in WatchCommand.allCases {
            let message = command.message()
            #expect(WatchCommand(message: message) == command)
            #expect(WatchState(message: message) == nil)
            _ = try PropertyListSerialization.data(fromPropertyList: message, format: .binary, options: 0)
        }
        #expect(WatchCommand(message: full.message()) == nil)
    }

    @Test func unknownOrBrokenMessagesAreIgnored() {
        #expect(WatchState(message: [:]) == nil)
        #expect(WatchState(message: ["type": "state", "stage": "warmingUp"]) == nil)
        #expect(WatchCommand(message: ["type": "command", "command": "pause"]) == nil)
        #expect(WatchCommand(message: ["command": "startSet"]) == nil)
        // A newer phone may add keys or haptics; the watch keeps what it knows.
        let tolerant = WatchState(message: ["type": "state", "v": 2, "stage": "capturing", "reps": 4.0,
                                            "haptic": "doubleTap", "extra": "ignored"])
        #expect(tolerant == WatchState(stage: .capturing, reps: 4))
    }

    @Test func anInvalidCountOrClockCannotBreakLaterWatchUpdates() throws {
        var message = full.message()
        message[WatchMessageKey.reps] = Double.greatestFiniteMagnitude
        message[WatchMessageKey.sentAt] = Double.infinity
        let decoded = try #require(WatchState(message: message))
        #expect(decoded.reps == 0)
        #expect(full.isNewer(than: decoded))
        #expect(WatchHeartRate(message: WatchHeartRate(beatsPerMinute: .nan, measuredAt: 12).message()) == nil)
    }

    @Test func onlyANewerStateReplacesTheScreen() {
        var older = full
        older.sentAt = full.sentAt - 1
        #expect(full.isNewer(than: nil))
        #expect(full.isNewer(than: older))
        #expect(!older.isNewer(than: full))
        #expect(!full.isNewer(than: full))
    }

    @Test func matchingLiveMessageRefreshesOnlyWhileFresh() {
        #expect(full.matchesShownStateForLive(full, now: full.sentAt + 2))
        #expect(!full.matchesShownStateForLive(full, now: full.sentAt + 15))
        #expect(!full.matchesShownStateForLive(nil, now: full.sentAt + 2))
        var different = full
        different.reps += 1
        #expect(!different.matchesShownStateForLive(full, now: full.sentAt + 2))
    }

    @Test func aSavedStateFromLongAgoIsStale() {
        #expect(!full.isStale(now: full.sentAt + 30))
        #expect(full.isStale(now: full.sentAt + WatchState.staleAfter + 1))
    }

    @Test func coachingStateRoundTripsAndOldMessagesStillLoad() {
        var coached = full
        coached.setID = "set-1"
        coached.coachMessage = "Five reps counted. Stay with it."
        coached.hapticsEnabled = false
        coached.languageCode = "fr"
        #expect(WatchState(message: coached.message()) == coached)
        let old = WatchState(message: ["type": "state", "v": 1, "stage": "capturing", "reps": 2])
        #expect(old?.setID == nil)
        #expect(old?.coachMessage == nil)
        #expect(old?.hapticsEnabled == true)
        #expect(old?.languageCode == "en-GB")
    }

    @Test func rhythmSkipsMissedBeatsAndStopsWhenPhoneIsStale() {
        var clock = WatchRhythmClock(interval: 3)
        clock.resume(now: 10)
        let early = clock.shouldTap(now: 12, lastPhoneStateAt: 10, reachable: true)
        let first = clock.shouldTap(now: 13, lastPhoneStateAt: 10, reachable: true)
        let late = clock.shouldTap(now: 23, lastPhoneStateAt: 22, reachable: true)
        let burst = clock.shouldTap(now: 23.1, lastPhoneStateAt: 22, reachable: true)
        let phase = clock.shouldTap(now: 25, lastPhoneStateAt: 24, reachable: true)
        let nextPhase = clock.shouldTap(now: 25.9, lastPhoneStateAt: 24, reachable: true)
        let stale = clock.shouldTap(now: 39, lastPhoneStateAt: 22, reachable: true)
        clock.resume(now: 50)
        let disconnected = clock.shouldTap(now: 53, lastPhoneStateAt: 52, reachable: false)
        #expect(!early && first && late && !burst && phase && !nextPhase && !stale && !disconnected)
    }

    @Test func permissionAndPhoneHapticsGateRhythm() {
        #expect(!WatchRhythmPolicy.canEnable(permissionGranted: false))
        #expect(WatchRhythmPolicy.canEnable(permissionGranted: true))
        #expect(!WatchRhythmPolicy.canTap(
            enabled: true,
            masterHapticsEnabled: false,
            workoutRunning: true,
            capturing: true
        ))
        #expect(!WatchRhythmPolicy.canTap(
            enabled: true,
            masterHapticsEnabled: true,
            workoutRunning: false,
            capturing: true
        ))
        #expect(WatchRhythmPolicy.canTap(
            enabled: true,
            masterHapticsEnabled: true,
            workoutRunning: true,
            capturing: true
        ))
    }

    @Test func languageUsesOneOfTheFourSupportedVariants() {
        #expect(WatchLanguage.resolved("en") == "en-GB")
        #expect(WatchLanguage.resolved("en_US") == "en-US")
        #expect(WatchLanguage.resolved("fr-CA") == "fr")
        #expect(WatchLanguage.resolved("es-ES") == "es")
    }
}
