import Darwin
import Foundation

/// CPU time for the live analyzer alone. No file I/O, pose inference, or sleeping in the timed loop.
@main
enum Benchmark {
    static func main() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "fixtures")
        for name in ["six-reps", "feet-hidden"] {
            let url = fixtures.appending(path: "squat-\(name)-poses.json")
            let clip = try JSONDecoder().decode([PoseFrame].self, from: Data(contentsOf: url))
            guard let last = clip.last else { throw CocoaError(.fileReadCorruptFile) }
            let span = last.time + 1.0 / 15
            for cycles in [1, 5] {
                let frames = (0 ..< cycles).flatMap { cycle in
                    clip.map { $0.retimed(to: $0.time + Double(cycle) * span) }
                }
                var samples: [Double] = []
                for _ in 0 ..< 7 {
                    var live = LiveSetMonitor(definition: .squat)
                    var seen: [PoseFrame] = []
                    seen.reserveCapacity(frames.count)
                    let start = clock()
                    for frame in frames {
                        seen.append(frame)
                        _ = live.update(with: seen)
                    }
                    samples.append(1000 * Double(clock() - start) / Double(CLOCKS_PER_SEC))
                    precondition(live.countedReps == cycles * 6, "Unexpected count for \(name)")
                }
                let median = String(format: "%.2f", samples.sorted()[samples.count / 2])
                print("\(name), \(frames.count) frames, \(cycles * 6) reps, median \(median) ms CPU")
            }
        }
    }
}
