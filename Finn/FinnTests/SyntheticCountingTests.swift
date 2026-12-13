import Foundation
import Testing
@testable import Finn

/// The generator schedules the cycles independently of the analyzer. These are synthetic
/// joint readings, so they exercise the counter and recognizer without testing Vision.
nonisolated struct SyntheticCountingTests {
    enum Scenario: CaseIterable, Sendable {
        case clear
        case noisy
        case stationary
    }

    @Test(.serialized, arguments: Scenario.allCases)
    func liveAndFinalCountsMatchScheduledCycles(_ scenario: Scenario) async {
        let exhaustive = ProcessInfo.processInfo.environment["FINN_COUNT_SWEEP"] == "1"
        let trials = exhaustive ? 40 : 1
        for definition in ExerciseDefinition.all {
            for index in 1 ... trials {
                await Task.yield()
                let seed = UInt64(9891 + index)
                var random = SyntheticRandom(seed: seed)
                let seconds = [12.0, 15, 18, 21][index % 4]
                let settings = SyntheticExerciseMotion.Settings(
                    duration: seconds ... seconds,
                    maximumYawDegrees: scenario == .clear ? 5 : 20,
                    jitterPixels: scenario == .clear ? 0 ... 0 : 2 ... 7,
                    dropRate: scenario == .clear ? 0 ... 0 : 0 ... 0.05,
                    repDepth: 0.95 ... 1,
                    completeReps: 6
                )
                let label = definition.classifierLabel
                let stationary = scenario == .stationary
                let frames = SyntheticExerciseMotion.sequence(
                    label: stationary ? "none" : label, settings: settings, using: &random
                )
                let expected = stationary ? 0 : 6
                let context: Comment = "\(scenario), \(label), seed \(seed)"
                var monitor = LiveSetMonitor(definition: definition)
                var seen: [PoseFrame] = []
                var peak = 0
                for frame in frames {
                    seen.append(frame)
                    _ = monitor.update(with: seen)
                    peak = max(peak, monitor.countedReps)
                }
                #expect(peak == expected, context)
                #expect(monitor.countedReps == expected, context)
                switch ExerciseAnalyzer.analyse(frames, as: definition) {
                case .analyzed(let analysis):
                    #expect(analysis.reps.count == expected, context)
                case .insufficientView:
                    #expect(stationary, context)
                case .failed(let reason):
                    Issue.record("Analysis failed for \(label), seed \(seed): \(reason)")
                }
                switch AngleRecognizer.recognise(frames, using: AngleRuleClassifier()) {
                case .recognized(let kind, _):
                    #expect(!stationary && kind == definition.kind, context)
                case .uncertain:
                    #expect(stationary, context)
                case .notAttempted:
                    Issue.record("Recognition skipped for \(label), seed \(seed)")
                }
            }
        }
    }
}
