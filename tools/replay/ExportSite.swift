import Foundation

/// The browser draws snapshots. Only the Swift app decides when a rep counts.
@main
enum ExportSite {
    struct Sample: Encodable {
        let ms: Int
        let count: Int
        let points: [[Int]?]
    }

    struct Replay: Encodable {
        let frames: [Sample]
        let finalCount: Int?
        let postureReadings: Int
        let rubric: String?
    }

    static func main() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "fixtures")
        func read(_ name: String) throws -> [PoseFrame] {
            let url = fixtures.appending(path: "squat-\(name)-poses.json")
            return try JSONDecoder().decode([PoseFrame].self, from: Data(contentsOf: url))
        }

        let clear = try read("six-reps")
        let covered = try read("feet-hidden")
        guard
            let still = clear.first(where: { $0.athleteVisible && !$0.joints.isEmpty }),
            clear.map(\.time) == covered.map(\.time)
        else {
            throw CocoaError(.fileReadCorruptFile)
        }

        let replays = [
            "clear": replay(clear),
            "covered": replay(covered),
            "frozen": replay(clear.map { still.retimed(to: $0.time) }),
        ]
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(replays)
        print(String(decoding: data, as: UTF8.self))
    }

    static func replay(_ clip: [PoseFrame]) -> Replay {
        precondition(PoseFrame.hasIncreasingTimestamps(clip))
        var live = LiveSetMonitor(definition: .squat)
        var seen: [PoseFrame] = []
        let samples = clip.map { frame in
            seen.append(frame)
            _ = live.update(with: seen)
            // Keep the original 3:4 proportions and omit points when tracking drops out.
            let points = BodyJoint.allCases.map { joint -> [Int]? in
                guard frame.athleteVisible, let point = frame.joints[joint] else {
                    return nil
                }
                return [Int((point.x * 750).rounded()), Int((point.y * 1000).rounded())]
            }
            return Sample(ms: Int((frame.time * 1000).rounded()), count: live.countedReps, points: points)
        }

        switch ExerciseAnalyzer.analyse(clip, as: .squat) {
        case let .analyzed(result):
            return Replay(
                frames: samples,
                finalCount: result.reps.count,
                postureReadings: result.reps.filter { $0.postureValue != nil }.count,
                rubric: result.rubricVersion
            )
        case .insufficientView,
             .failed:
            return Replay(frames: samples, finalCount: nil, postureReadings: 0, rubric: nil)
        }
    }
}
