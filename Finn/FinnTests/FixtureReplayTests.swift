import Foundation
import Testing
@testable import Finn

/// Vision poses recorded on a Mac from the repository's generated videos (tools/replay/fixtures),
/// replayed through the analysis without a simulator. Skipped when the fixtures are not on disk.
nonisolated struct FixtureReplayTests {
    private static let fixtures = ProcessInfo.processInfo.environment["FINN_REPLAY_FIXTURES"]
        .map { URL(fileURLWithPath: $0) } ?? URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "tools/replay/fixtures")

    private static var available: Bool {
        FileManager.default.fileExists(atPath: fixtures.appending(path: "squat-six-reps-poses.json").path)
    }

    private func poses(_ name: String) throws -> [PoseFrame] {
        try JSONDecoder().decode(
            [PoseFrame].self,
            from: Data(contentsOf: Self.fixtures.appending(path: name))
        )
    }

    /// The recording loses the athlete for three frames right after the sixth rep. The set window
    /// used to end at that rep's top and drop it.
    @Test(.enabled(if: available)) func sixClearSquatsAreSixReps() throws {
        let frames = try poses("squat-six-reps-poses.json")
        guard case .analyzed(let analysis) = ExerciseAnalyzer.analyse(frames, as: .squat) else {
            Issue.record("Expected the six-rep recording to be measured")
            return
        }
        #expect(analysis.reps.count == 6)
    }

    /// Covered feet never reach the side rubric, which reads the hip against the ankle: no depth in
    /// leg lengths and no posture advice. The hips still show each squat (since 15 October).
    @Test(.enabled(if: available)) func coveredFeetAreCountedFromTheHipsWithoutAdvice() throws {
        let frames = try poses("squat-feet-hidden-poses.json")
        #expect(EvidenceGate.assess(SetWindow.active(frames, requirement: .squat), requirement: .squat)
            .isRejected)
        guard case .analyzed(let analysis) = ExerciseAnalyzer.analyse(frames, as: .squat) else {
            Issue.record("Covered feet: the squats are counted from the hips")
            return
        }
        #expect(analysis.reps.count == 6)
        #expect(analysis.rubricVersion == ExerciseDefinition.squatTrunk.rubricVersion)
        #expect(analysis.reps.allSatisfy { $0.postureValue == nil })
    }

    /// Replay saved Vision readings through the production live and final paths.
    /// Input changes only timing and frame delivery, never joint locations.
    @Test(.enabled(if: available), arguments: ["six-reps", "feet-hidden"])
    func replayUnderCaptureLoad(_ name: String) throws {
        let clip = try poses("squat-\(name)-poses.json")
        let span = try #require(clip.last?.time) + 1.0 / 15
        let longSet = (0 ..< 5).flatMap { cycle in
            clip.map { $0.retimed(to: $0.time + Double(cycle) * span) }
        }
        let dropped = clip.enumerated().compactMap { index, frame in
            index % 17 == 6 ? nil : frame
        }
        let slow = clip.map { $0.retimed(to: $0.time * 1.4) }
        for (scenario, frames, expected) in [
            ("original", clip, 6), ("dropped", dropped, 6), ("slow", slow, 6), ("long", longSet, 30)
        ] {
            let context: Comment = "\(name), \(scenario)"
            var monitor = LiveSetMonitor(definition: .squat)
            var seen: [PoseFrame] = []
            var counts: [Int] = []
            var cues: [LiveSetEvent] = []
            for frame in frames {
                seen.append(frame)
                for event in monitor.update(with: seen) {
                    switch event {
                    case .repCounted(let count): counts.append(count)
                    case .repCountRevised: break
                    default: cues.append(event)
                    }
                }
            }
            #expect(counts == Array(1 ... expected), context)
            #expect(monitor.countedReps == expected, context)
            guard case .analyzed(let analysis) = ExerciseAnalyzer.analyse(frames, as: .squat) else {
                Issue.record("Refused \(name) \(scenario)")
                continue
            }
            #expect(analysis.reps.count == expected, context)
            if name == "feet-hidden" {
                #expect(analysis.reps.allSatisfy { $0.postureValue == nil }, context)
                #expect(!monitor.supportsRangeCoaching, context)
                #expect(cues.isEmpty, context)
            }
        }
    }

    @Test(.enabled(if: available)) func frozenCameraDoesNotInventReps() throws {
        let clip = try poses("squat-six-reps-poses.json")
        let still = try #require(clip.first(where: { $0.athleteVisible && !$0.joints.isEmpty }))
        var seen: [PoseFrame] = []
        var monitor = LiveSetMonitor(definition: .squat)
        for frame in clip {
            seen.append(still.retimed(to: frame.time))
            #expect(monitor.update(with: seen).isEmpty)
        }
        #expect(monitor.countedReps == 0)
        if case .analyzed(let analysis) = ExerciseAnalyzer.analyse(seen, as: .squat) {
            #expect(analysis.reps.isEmpty)
        }
    }
}
