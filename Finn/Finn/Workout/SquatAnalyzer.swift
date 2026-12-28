import Foundation

nonisolated enum SquatRubric {
    /// v3 (12 October 2026): evidence floor 0.3 instead of 0.6, robust still-joint check, and the
    /// top position taken from the whole set instead of its first frames. v2 refused all 50 real
    /// side-view squat videos it was tried on.
    /// v4 (12 October 2026): follows one athlete, so other people in view no longer refuse the
    /// set, and the athlete may be hidden by someone else for up to 3 s (see `EvidenceRubric`).
    /// v5 (13 October 2026): camera capture corroborates joints with a person mask so an ankle
    /// inferred behind an obstruction cannot make a set appear measurable.
    /// v6 (13 October 2026, main): adds an optional torso-tilt reading at the bottom of each rep.
    /// v7 (13 October 2026): v6 plus measuring only the set, not the walk to the spot and back to the
    /// phone (`SetWindow`), a person-mask search in proportion to the body that ignores an empty mask
    /// (`SilhouetteCheck`), and a rep's deepest point kept after a wobble. v5 refused real sets.
    /// v8 (15 October 2026): rejects broken clocks, median-filters isolated tracking spikes and
    /// abandons movements hidden for more than 0.75 s. Form checks also read sustained faults
    /// throughout a rep; their real-person accuracy still needs a separate held-out evaluation.
    /// v9 counts the return on its observed frame and resets a wobble at a deeper peak.
    static let version = "squat-side-v9"
    static let minimumJointConfidence = EvidenceRubric.minimumJointConfidence
    static let descentThreshold = 0.10
    /// v3: 0.05 (was 0.03), about twice Vision's hip jitter on real side-view video.
    static let completionThreshold = 0.05
    static let ascentFromPeakThreshold = 0.04
    static let minimumHipTravel = 0.15
    /// v3: 0.5 s (was 0.8). A rep now ends once the person is 65% of the way back up, which
    /// shortens its measured time; at 0.8 s, real one-second squats were dropped as too fast.
    static let minimumRepDuration = 0.5
    static let maximumRepDuration = 8.0
    static let maximumTrackingGap = EvidenceRubric.maximumTrackingGap
    static let maximumBystanderDuration = EvidenceRubric.maximumBystanderDuration
}

/// The side-view squat, now one entry in `ExerciseDefinition`. Kept for existing callers.
nonisolated enum SquatAnalyzer {
    static func analyse(_ frames: [PoseFrame]) -> AnalysisOutcome {
        ExerciseAnalyzer.analyse(frames, as: .squat)
    }
}

/// Counts reps for any `ExerciseDefinition` with one state machine over a single movement signal:
/// top phase → leaving the top → bottom reached → back at the top. It abstains instead of guessing
/// when the evidence gate rejects the view or the signal joints are not tracked.
nonisolated enum ExerciseAnalyzer {
    /// A rep also ends once the person has come back up by 65% of that rep's own depth, so
    /// continuous reps without a full stand still count. Checked against real side-view squats:
    /// at 35% the counts matched an independent dip count; at 45% reps were counted twice.
    /// The next rep is then measured from wherever the person tops out, never from the end of this one.
    static let repEndShareOfDepth = 0.35
    /// A movement that came back up by this share of its depth and then goes down again (by the
    /// exercise's `leaveTop`) is over at the turn, without counting; the next one starts there.
    /// Below it, the rise is a stall on the way down and the rep goes on.
    static let turnShareOfDepth = 0.6

    /// Whether 3D camera-angle estimates in the frames may reject the set.
    enum ViewCheckPolicy: Equatable {
        case enforce
        case ignore
    }

    private enum Phase {
        case top
        case moving(start: TimeInterval, peak: Double, peakIndex: Int, rise: Double, riseTime: TimeInterval)
    }

    private struct Sample {
        let time: TimeInterval
        /// Joint height for vertical travel or rise, joint angle in degrees for a bend.
        let value: Double
        /// Reference height for vertical travel, joint-to-reference distance for a rise, shortest
        /// limb segment for a bend.
        let scale: Double
        let confidence: Double
        let posture: Double?
    }

    static func analyse(
        _ frames: [PoseFrame],
        as definition: ExerciseDefinition,
        viewCheck: ViewCheckPolicy = .enforce
    ) -> AnalysisOutcome {
        analyseWithDiagnostics(frames, as: definition, viewCheck: viewCheck).outcome
    }

    /// The analysis plus what the movement looked like, so the result can say why a movement
    /// did not count instead of staying silent.
    /// `trimsToSet` keeps only the set itself (`SetWindow`); pass false for frames already trimmed.
    static func analyseWithDiagnostics(
        _ frames: [PoseFrame],
        as definition: ExerciseDefinition,
        viewCheck: ViewCheckPolicy = .enforce,
        trimsToSet: Bool = true
    )
        -> (outcome: AnalysisOutcome, diagnostics: MovementDiagnostics?) {
        guard PoseFrame.hasIncreasingTimestamps(frames) else {
            return (.insufficientView(definition.copy.keepJointsVisible), nil)
        }
        // walking to the spot and back to the phone is not part of the set, for either count: the
        // replay tool then gives what the iPhone gives, which trims before calling.
        let frames = trimsToSet ? SetWindow.active(frames, requirement: definition.evidence) : frames
        // the push-up rubric reads the elbow, which needs a side view with the whole arm in the
        // picture. Filmed from the front, or close enough to cut the arm off, the shoulders still
        // show how many times the person went down. The squat rubric reads the hip against the
        // ankle on one side; with the phone low, the feet at the picture's edge, the athlete turning
        // or stepping out of view for a moment, the hips still show each rep. The trunk is used when
        // the rubric refused the set, found nothing, or counted only the reps it could see in a
        // partly visible set. On 15 October a set refused once stayed refused: the live count froze
        // at 3 while the athlete squatted on.
        let trunkCount: (([PoseFrame]) -> (outcome: AnalysisOutcome, diagnostics: MovementDiagnostics?)?)?
        switch definition {
        case .pushUp:
            trunkCount = analyseShoulders
        case .squat:
            trunkCount = analyseHips
        default:
            trunkCount = nil
        }
        let sideView: (outcome: AnalysisOutcome, diagnostics: MovementDiagnostics?)
        switch EvidenceGate.evaluate(frames, requirement: definition.evidence, allowsPartial: true) {
        case .accepted(let side, let partial):
            sideView = analyseSideView(frames, as: definition, viewCheck: viewCheck, side: side, partial: partial)
        case .reject(let reason):
            // Only build a refusal (including joint coverage and gap details) if it will be used.
            if let fallback = trunkCount?(frames), case .analyzed(let analysis) = fallback.outcome,
               !analysis.reps.isEmpty {
                return fallback
            }
            let refusal = EvidenceGate.explanation(for: reason, frames: frames, requirement: definition.evidence)
            return (.insufficientView(refusal), nil)
        }
        guard let trunkCount else {
            return sideView
        }
        var sideReps = 0
        if case .analyzed(let analysis) = sideView.outcome {
            sideReps = analysis.reps.count
            if sideReps > 0, sideView.diagnostics?.partialVisibility == nil {
                return sideView
            }
        }
        guard
            let fromTrunk = trunkCount(frames), case .analyzed(let counted) = fromTrunk.outcome,
            counted.reps.count > sideReps else {
            return sideView
        }
        return fromTrunk
    }

    private static func analyseSideView(
        _ frames: [PoseFrame],
        as definition: ExerciseDefinition,
        viewCheck: ViewCheckPolicy,
        side: BodySide,
        partial: PartialVisibility?
    )
        -> (outcome: AnalysisOutcome, diagnostics: MovementDiagnostics?) {
        // without 3D estimates (simulator, older devices, switched off) this check does not run.
        // Only a clearly frontal view held for several seconds refuses the set; an angled one is
        // measured and the result suggests turning a little.
        var angledView: Double?
        // push-ups are accepted from any view, but hip sag is a side-view measure: from the front
        // or at an angle the count stands and the posture advice is left out, with no tip to turn.
        var postureFromSide = true
        if viewCheck == .enforce, definition.kind == .pushUp, definition.expectedView == .any {
            switch ViewCheck.assess(frames, expected: .side) {
            case .angled,
                 .mismatch:
                postureFromSide = false
            case .matches,
                 .unavailable:
                break
            }
        }
        // a front view no longer refuses the set: hip travel reads the same from the front, and a
        // jury trying the app faces the phone. Only the posture advice, a side-view measure, is left out.
        if viewCheck == .enforce {
            switch ViewCheck.assess(frames, expected: definition.expectedView) {
            case .angled(let deviation, _),
                 .mismatch(let deviation, _):
                angledView = deviation
            case .matches,
                 .unavailable:
                break
            }
        }

        let samples = frames.compactMap { sample(from: $0, as: definition, side: side) }
        return countReps(
            samples,
            in: frames,
            as: definition,
            side: side,
            partial: partial,
            angledView: angledView,
            postureFromSide: postureFromSide
        )
    }

    /// The rep state machine, shared by the side-view rubric and the front-view count.
    /// A tracking gap abandons the open rep. The evidence gate can tolerate a passing bystander
    /// without discarding the whole set, but that does not reveal movement behind the bystander.
    private static func countReps(
        _ samples: [Sample],
        in frames: [PoseFrame],
        as definition: ExerciseDefinition,
        side: BodySide,
        partial: PartialVisibility?,
        angledView: Double?,
        trunkTop: Double? = nil,
        postureFromSide: Bool = true,
        restartAfterGap: TimeInterval = EvidenceRubric.maximumTrackingGap,
        requiresSampleCoverage: Bool = false
    )
        -> (outcome: AnalysisOutcome, diagnostics: MovementDiagnostics?) {
        guard samples.count >= 5 else {
            return (.insufficientView(definition.copy.keepJointsVisible), nil)
        }

        // the top of the movement is where the person spends the set's highest (squat) or most
        // open (bend) moments, measured over the whole set rather than its first frames.
        let baseline: Double
        let travel: (Double) -> Double
        switch definition.signal {
        case .verticalTravel:
            baseline = percentile(samples.map(\.value), 0.1)
            let standingLength = median(samples.map(\.scale)) - baseline
            guard standingLength > definition.minimumBodyScale else {
                return (.insufficientView(definition.copy.bodyTooSmall), nil)
            }
            travel = { max(0, ($0 - baseline) / standingLength) }
        case .verticalRise:
            // the rest position is the hang: shoulders at their lowest, an arm's length below the
            // hands. The hands hold the bar, so their height is one value for the set; the frames
            // where Vision misses them (often, with the bar near the top of the picture) still count.
            baseline = percentile(samples.map(\.value), 0.9)
            let hands = samples.map(\.scale).filter(\.isFinite)
            guard hands.count >= 3 else {
                return (.insufficientView(definition.copy.keepJointsVisible), nil)
            }
            let armLength = baseline - median(hands)
            guard armLength > definition.minimumBodyScale else {
                return (.insufficientView(definition.copy.bodyTooSmall), nil)
            }
            travel = { max(0, (baseline - $0) / armLength) }
        case .jointBend:
            baseline = percentile(samples.map(\.value), 0.9)
            guard median(samples.map(\.scale)) > definition.minimumBodyScale else {
                return (.insufficientView(definition.copy.bodyTooSmall), nil)
            }
            travel = { max(0, baseline - $0) }
        case .shoulderDrop:
            // Both trunk fallbacks already checked the travel before setting the phases.
            guard let trunkTop else {
                return (.insufficientView(definition.copy.keepJointsVisible), nil)
            }
            travel = { max(0, $0 - trunkTop) }
        }

        let smoothed = samples.indices.map { index -> Double in
            filteredValue(
                previous: index > 0 ? samples[index - 1] : nil,
                current: samples[index],
                next: index + 1 < samples.count ? samples[index + 1] : nil
            )
        }

        let phases = definition.phases
        var phase: Phase = .top
        // every threshold is measured from the local top: the highest (most open) point since the
        // previous rep ended. In a run of continuous reps the person may not come all the way back
        // to the set's top, and on a real phone that top drifts by a few percent during a set.
        // A set that opens partway down a rep (it started during the countdown) measures that first
        // rep from the set's top, so its depth is not cut short.
        var localTop = travel(smoothed[0]) > phases.backAtTop ? 0 : Double.infinity
        var lastTopTime = samples[0].time
        var reps: [RepMetric] = []
        var diagnostics = MovementDiagnostics(requiredDepth: phases.reachBottom, angledView: angledView)
        diagnostics.measuredSide = side
        diagnostics.postureFromSide = postureFromSide
        for (index, sample) in samples.enumerated() {
            let distance = travel(smoothed[index])
            if index > 0, sample.time - samples[index - 1].time > restartAfterGap {
                // the athlete was out of view: what they did meanwhile is unknown.
                phase = .top
                localTop = distance
                lastTopTime = sample.time
            }
            switch phase {
            case .top:
                if distance <= localTop + phases.backAtTop {
                    lastTopTime = sample.time
                }
                localTop = min(localTop, distance)
                diagnostics.deepest = max(diagnostics.deepest, distance - localTop)
                if distance - localTop >= phases.leaveTop {
                    phase = .moving(start: lastTopTime, peak: distance, peakIndex: index,
                                    rise: distance, riseTime: sample.time)
                }
            case .moving(let start, let lastPeak, let lastPeakIndex, let lastRise, let lastRiseTime):
                // Only a return after the deepest point can finish or split this movement.
                let deeper = distance > lastPeak
                let peak = max(lastPeak, distance)
                let peakIndex = deeper ? index : lastPeakIndex
                let depth = peak - localTop
                diagnostics.deepest = max(diagnostics.deepest, depth)
                let newRise = deeper || distance < lastRise
                let rise = newRise ? distance : lastRise
                let riseTime = newRise ? sample.time : lastRiseTime
                let reachedBottom = depth >= phases.reachBottom
                let returned = peak - distance >= phases.returnFromBottom
                let atTop = distance <= localTop + max(phases.backAtTop, depth * repEndShareOfDepth)

                if !reachedBottom && distance <= localTop + phases.backAtTop {
                    diagnostics.shallow += 1
                    diagnostics.deepestShallow = max(diagnostics.deepestShallow, depth)
                    lastTopTime = sample.time
                    localTop = distance
                    phase = .top
                } else if reachedBottom && returned && atTop {
                    let duration = sample.time - start
                    if (phases.minimumDuration ... phases.maximumDuration).contains(duration) {
                        let nearby = samples[max(0, peakIndex - 2) ... min(samples.count - 1, peakIndex + 2)]
                            .compactMap(\.posture)
                        reps.append(RepMetric(
                            number: reps.count + 1,
                            startTime: start,
                            endTime: sample.time,
                            relativeRange: depth,
                            postureValue: angledView == nil && postureFromSide && nearby
                                .count >= 3 ? median(nearby) : nil
                        ))
                    } else {
                        diagnostics.outsideTempo += 1
                    }
                    lastTopTime = sample.time
                    localTop = distance
                    phase = .top
                } else if reachedBottom, peak - rise >= depth * turnShareOfDepth,
                          distance - rise >= phases.leaveTop {
                    // came most of the way back up, then went down again by a rep's opening travel
                    // before reaching the top: the movement so far did not come back, so it is not
                    // a rep, and the next one is measured from where the person turned. Before,
                    // the rep stayed open and every later dip merged into it: twelve fast push-ups
                    // whose tops sat below the opening plank gave one 6.7 s rep (15 October). A
                    // stall with a small rise on the way down comes back up less than this share
                    // and still deepens the same rep.
                    diagnostics.incomplete += 1
                    lastTopTime = riseTime
                    localTop = rise
                    phase = .moving(start: riseTime, peak: distance, peakIndex: index,
                                    rise: distance, riseTime: sample.time)
                } else {
                    phase = .moving(
                        start: start,
                        peak: peak,
                        peakIndex: peakIndex,
                        rise: rise,
                        riseTime: riseTime
                    )
                }
            }
        }
        if case .top = phase {} else {
            diagnostics.unfinished = true
        }

        if partial != nil || requiresSampleCoverage {
            // Keep the clear reps on either side of a tracking loss and number them consecutively.
            var remaining = samples[...]
            let clear = reps.filter { rep in
                if requiresSampleCoverage {
                    // The hip fallback can use either side and substitute the shoulders. Count
                    // those usable readings once per frame, including both ends of the rep.
                    remaining = remaining.drop { $0.time < rep.startTime }
                    let seen = remaining.prefix { $0.time <= rep.endTime }.count
                    let total = frameRange(from: rep.startTime, through: rep.endTime, in: frames).count
                    return total > 0 && Double(seen) / Double(total) >= EvidenceRubric.partialCoverage
                }
                return EvidenceGate.isClear(
                    frames,
                    requirement: definition.evidence,
                    side: side,
                    from: rep.startTime,
                    to: rep.endTime
                )
            }
            guard !clear.isEmpty else {
                return (.insufficientView(EvidenceGate.explanation(
                    for: .missingJoints, frames: frames, requirement: definition.evidence
                )), nil)
            }
            diagnostics.partialVisibility = partial
            diagnostics.unclearReps = reps.count - clear.count
            reps = clear.enumerated().map { index, rep in
                RepMetric(
                    number: index + 1,
                    startTime: rep.startTime,
                    endTime: rep.endTime,
                    relativeRange: rep.relativeRange,
                    postureValue: rep.postureValue
                )
            }
        }

        let confidence = samples.reduce(0.0) { $0 + $1.confidence } / Double(samples.count)
        return (.analyzed(SetAnalysis(
            reps: reps,
            confidence: confidence,
            rubricVersion: definition.rubricVersion
        )), diagnostics)
    }

    /// The same 10th and 90th percentiles set both the top and the movement thresholds.
    private static func trunkMotion(_ samples: [Sample]) -> (top: Double, travel: Double) {
        let values = samples.map(\.value).sorted()
        let last = Double(values.count - 1)
        let top = values[Int(last * 0.1)]
        return (top, values[Int(last * 0.9)] - top)
    }

    // MARK: Shoulders only

    /// Counts a push-up from the shoulders going down and up. Nil when the set is too short, the
    /// shoulders (or the nose standing in for them) are seen in too few frames, the hands do not
    /// stay planted, or no rep is found: the arm rubric's refusal then stays, because it explains more.
    /// Depth and posture are not measured from here, so the result carries no posture advice.
    private static func analyseShoulders(_ frames: [PoseFrame])
        -> (outcome: AnalysisOutcome, diagnostics: MovementDiagnostics?)? {
        guard
            let first = frames.first, let last = frames.last,
            last.time - first.time >= EvidenceRubric.minimumSetDuration,
            !EvidenceGate.isCrowded(frames) else {
            return nil
        }
        let samples = shoulderSamples(frames)
        guard Double(samples.count) / Double(frames.count) >= EvidenceRubric.partialCoverage
        else {
            return nil
        }
        let (top, travel) = trunkMotion(samples)
        var definition = ExerciseDefinition.pushUpShoulders
        guard
            travel > definition.minimumBodyScale,
            handsStayPlanted(frames, shoulderTravel: travel) else {
            return nil
        }
        // a push-up is the same movement a metre or four metres from the phone, only smaller in the
        // picture: the rep phases follow the set's own travel.
        definition = definition.withPhases(RepPhases(
            leaveTop: travel * 0.2, reachBottom: travel * 0.55, returnFromBottom: travel * 0.15,
            backAtTop: travel * 0.2, minimumDuration: definition.phases.minimumDuration,
            maximumDuration: definition.phases.maximumDuration
        ))
        let result = countReps(
            samples,
            in: frames,
            as: definition,
            side: .left,
            partial: nil,
            angledView: nil,
            trunkTop: top
        )
        guard case .analyzed(let analysis) = result.outcome, !analysis.reps.isEmpty else {
            return nil
        }
        var diagnostics = result
            .diagnostics ?? MovementDiagnostics(requiredDepth: definition.phases.reachBottom)
        diagnostics.measuredSide = EvidenceGate.mostVisibleSide(frames, requirement: definition.evidence)
        diagnostics.postureFromSide = false
        diagnostics.countedFromShoulders = true
        return (result.outcome, diagnostics)
    }

    // MARK: Hips only

    /// A gap longer than this in the hips (and the shoulders standing in for them) restarts the rep
    /// count: the athlete stepped out of the picture or Vision lost them.
    static let hipGapRestart: TimeInterval = 1.0
    /// A torso this much longer than the set's usual one is the athlete close to the phone, walking
    /// to it or reaching for it, not a squat.
    static let closeToPhoneTorso = 1.4
    /// The hip-only count still needs a torso large and steady enough for Vision to follow.
    /// Coordinates use image width, so 0.12 is about 9% of a 4:3 image's height.
    static let minimumHipFallbackTorso = 0.12
    static let minimumHipFallbackTorsoCoverage = 0.25
    /// Image widths per second, independent of capture frame rate. Occasional steps affect a
    /// few readings; the 90th percentile tolerates those without accepting sustained camera shake.
    static let maximumHipFallbackAnkleSpeed = 0.12

    /// Counts squats from the hips going down and up (`ExerciseDefinition.squatTrunk`). Nil when the
    /// set is too short, someone else's joints cannot be told apart, the torso is never seen to set
    /// the scale, the hips travel less than a shallow squat, or no rep is found: the side rubric's
    /// refusal then stays, because it explains more. Check coverage within each rep so that
    /// repeated short gaps cannot join two incomplete movements into one counted rep.
    /// Depth is measured in torso lengths, posture not at all: the result carries no posture advice.
    private static func analyseHips(_ frames: [PoseFrame])
        -> (outcome: AnalysisOutcome, diagnostics: MovementDiagnostics?)? {
        guard
            let first = frames.first, let last = frames.last,
            last.time - first.time >= EvidenceRubric.minimumSetDuration,
            !EvidenceGate.isCrowded(frames), phoneStableForHipFallback(frames) else {
            return nil
        }
        let samples = hipSamples(frames)
        guard samples.count >= 5 else {
            return nil
        }
        let (top, travel) = trunkMotion(samples)
        var definition = ExerciseDefinition.squatTrunk
        guard travel > definition.minimumBodyScale else {
            return nil
        }
        // the same squat is a larger share of the torso seen from below than from the side: the
        // phases follow the set's own travel, never under the definition's floor.
        let floor = definition.phases
        definition = definition.withPhases(RepPhases(
            leaveTop: max(floor.leaveTop, travel * 0.2), reachBottom: max(floor.reachBottom, travel * 0.5),
            returnFromBottom: max(floor.returnFromBottom, travel * 0.15),
            backAtTop: max(floor.backAtTop, travel * 0.2),
            minimumDuration: floor.minimumDuration, maximumDuration: floor.maximumDuration
        ))
        let result = countReps(
            samples,
            in: frames,
            as: definition,
            side: .left,
            partial: nil,
            angledView: nil,
            trunkTop: top,
            postureFromSide: false,
            restartAfterGap: hipGapRestart,
            requiresSampleCoverage: true
        )
        guard case .analyzed(let analysis) = result.outcome, !analysis.reps.isEmpty else {
            return nil
        }
        var diagnostics = result
            .diagnostics ?? MovementDiagnostics(requiredDepth: definition.phases.reachBottom)
        diagnostics.measuredSide = EvidenceGate.mostVisibleSide(frames, requirement: definition.evidence)
        diagnostics.postureFromSide = false
        diagnostics.countedFromHips = true
        return (result.outcome, diagnostics)
    }

    /// Height of the hips (the midpoint of those Vision sees clearly, either side), in torso lengths,
    /// per frame where the athlete is seen. When both hips are lost, the shoulders stand in at their
    /// usual distance above them. The torso length is the set's median distance from the shoulders'
    /// midpoint to the hips'; frames where it is much longer (the athlete at the phone) are left out.
    /// Empty when the torso is never seen, so the scale is unknown.
    private static func hipSamples(_ frames: [PoseFrame]) -> [Sample] {
        func centre(_ frame: PoseFrame, _ role: JointRole) -> (x: Double, y: Double, confidence: Double)? {
            var x = 0.0, y = 0.0, count = 0.0
            var confidence = 1.0
            for side in [BodySide.left, .right] {
                guard let point = frame.joints[role.joint(on: side)],
                      point.confidence >= EvidenceRubric.minimumJointConfidence else { continue }
                x += point.x
                y += point.y
                confidence = min(confidence, point.confidence)
                count += 1
            }
            guard count > 0 else { return nil }
            return (x / count, y / count * frame.aspectRatio, confidence)
        }
        struct Reading {
            let time: TimeInterval
            let hip: (x: Double, y: Double, confidence: Double)?
            let shoulder: (x: Double, y: Double, confidence: Double)?
            var torso: Double? {
                guard let hip, let shoulder else {
                    return nil
                }
                return hypot(hip.x - shoulder.x, hip.y - shoulder.y)
            }
        }
        let readings = frames.filter(\.athleteVisible).map {
            Reading(time: $0.time, hip: centre($0, .hip), shoulder: centre($0, .shoulder))
        }
        let torsos = readings.compactMap(\.torso).filter { $0 > 0 }
        guard
            torsos.count >= 3,
            Double(torsos.count) / Double(frames.count) >= minimumHipFallbackTorsoCoverage else {
            return []
        }
        let torso = median(torsos)
        guard torso >= minimumHipFallbackTorso else {
            return []
        }
        let offsets = readings.compactMap { reading in
            reading.hip.flatMap { hip in reading.shoulder.map { hip.y - $0.y } }
        }
        let shoulderOffset = median(offsets)
        return readings.compactMap { reading -> Sample? in
            if let length = reading.torso, length > closeToPhoneTorso * torso {
                return nil
            }
            let height: Double
            let confidence: Double
            if let hip = reading.hip {
                height = hip.y
                confidence = hip.confidence
            } else if let shoulder = reading.shoulder {
                height = shoulder.y + shoulderOffset
                confidence = shoulder.confidence
            } else {
                return nil
            }
            return Sample(
                time: reading.time,
                value: height / torso,
                scale: 0,
                confidence: confidence,
                posture: nil
            )
        }
    }

    private static func phoneStableForHipFallback(_ frames: [PoseFrame]) -> Bool {
        var bestSpeeds: [Double] = []
        for joint in [BodyJoint.leftAnkle, .rightAnkle] {
            var previous: (time: TimeInterval, x: Double, y: Double)?
            var speeds: [Double] = []
            for frame in frames {
                guard
                    frame.athleteVisible, let ankle = frame.joints[joint],
                    ankle.confidence >= EvidenceRubric.minimumJointConfidence else {
                    previous = nil
                    continue
                }
                let y = ankle.y * frame.aspectRatio
                if let previous {
                    let elapsed = frame.time - previous.time
                    if elapsed > 0, elapsed <= 0.25 {
                        speeds.append(hypot(ankle.x - previous.x, y - previous.y) / elapsed)
                    }
                }
                previous = (frame.time, ankle.x, y)
            }
            // Follow one ankle. Averaging whichever feet happen to be visible creates jumps
            // when Vision switches between the near and far side.
            if speeds.count > bestSpeeds.count {
                bestSpeeds = speeds
            }
        }
        // Hidden feet cannot establish camera motion; the torso and scale checks still apply.
        guard bestSpeeds.count >= max(3, frames.count / 2) else {
            return true
        }
        return percentile(bestSpeeds, 0.9) <= maximumHipFallbackAnkleSpeed
    }

    /// A push-up keeps the hands on the floor while the shoulders travel. A person squatting or
    /// jumping about moves the wrists about as much as the shoulders, and is not counted. Seen in
    /// at least a quarter of the frames, the wrists' middle half of heights must span under a third
    /// of the shoulders' travel.
    private static func handsStayPlanted(_ frames: [PoseFrame], shoulderTravel: Double) -> Bool {
        let heights = frames.compactMap { frame -> Double? in
            guard frame.athleteVisible else {
                return nil
            }
            let wrists = [BodyJoint.leftWrist, .rightWrist].compactMap { joint in
                frame.joints[joint]
                    .flatMap { $0.confidence >= EvidenceRubric.minimumJointConfidence ? $0.y : nil }
            }
            return wrists.isEmpty ? nil : wrists.reduce(0, +) / Double(wrists.count) * frame.aspectRatio
        }
        guard Double(heights.count) / Double(frames.count) >= 0.25 else {
            return false
        }
        return percentile(heights, 0.75) - percentile(heights, 0.25) < shoulderTravel / 3
    }

    /// Observed shoulder height in image-width units. The nose may stand in at its measured
    /// offset, but a missing body stays missing. Inferring a dip in an occlusion can manufacture
    /// a rep when the person actually paused or left the frame.
    private static func shoulderSamples(_ frames: [PoseFrame]) -> [Sample] {
        func clear(_ frame: PoseFrame, _ joint: BodyJoint) -> JointPoint? {
            guard frame.athleteVisible else {
                return nil
            }
            return frame.joints[joint]
                .flatMap { $0.confidence >= EvidenceRubric.minimumJointConfidence ? $0 : nil }
        }
        struct Reading { let value: Double?
            let nose: Double?
            let confidence: Double }
        let readings = frames.map { frame -> Reading in
            let shoulders = [clear(frame, .leftShoulder), clear(frame, .rightShoulder)].compactMap { $0 }
            let nose = clear(frame, .nose)
            return Reading(
                value: shoulders.isEmpty ? nil
                    : shoulders.map(\.y).reduce(0, +) / Double(shoulders.count) * frame.aspectRatio,
                nose: nose.map { $0.y * frame.aspectRatio },
                confidence: (shoulders.map(\.confidence) + [nose?.confidence].compactMap { $0 }).min() ?? 0
            )
        }
        let offsets = readings.compactMap { reading in
            reading.value.flatMap { value in reading.nose.map { value - $0 } }
        }
        let noseOffset = offsets.isEmpty ? nil : median(offsets)
        let heights: [Double?] = readings.map { reading in
            reading.value ?? noseOffset.flatMap { offset in reading.nose.map { $0 + offset } }
        }
        return frames.indices.compactMap { index in
            heights[index].map {
                Sample(
                    time: frames[index].time,
                    value: $0,
                    scale: 0,
                    confidence: max(readings[index].confidence, EvidenceRubric.minimumJointConfidence),
                    posture: nil
                )
            }
        }
    }

    /// The frame where a rep went deepest (hips lowest, or the joint most bent), to draw it.
    static func deepestFrame(
        of rep: RepMetric,
        in frames: [PoseFrame],
        as definition: ExerciseDefinition
    ) -> PoseFrame? {
        guard
            case .usable(let side) = EvidenceGate.assess(
                frames,
                requirement: definition.evidence,
                allowsPartial: true
            ) else {
            return nil
        }
        return deepestFrameIndex(of: rep, in: frames, as: definition, side: side).map { frames[$0] }
    }

    /// A rep's interval in chronological capture frames. Binary search avoids revisiting the whole
    /// recording for each rep when form checks examine its deepest few frames.
    static func frameRange(
        from start: TimeInterval,
        through end: TimeInterval,
        in frames: [PoseFrame]
    ) -> Range<Int> {
        func firstIndex(after time: TimeInterval, inclusive: Bool) -> Int {
            var low = 0
            var high = frames.count
            while low < high {
                let middle = low + (high - low) / 2
                if inclusive ? frames[middle].time < time : frames[middle].time <= time {
                    low = middle + 1
                } else {
                    high = middle
                }
            }
            return low
        }
        let lower = firstIndex(after: start, inclusive: true)
        let upper = firstIndex(after: end, inclusive: false)
        return lower ..< max(lower, upper)
    }

    /// Same signal and tie behaviour as `deepestFrame`, with the already selected athlete side.
    static func deepestFrameIndex(
        of rep: RepMetric,
        in frames: [PoseFrame],
        as definition: ExerciseDefinition,
        side: BodySide
    ) -> Int? {
        let candidates = frameRange(from: rep.startTime, through: rep.endTime, in: frames)
            .compactMap { index -> (index: Int, sample: Sample)? in
                sample(from: frames[index], as: definition, side: side).map { (index, $0) }
            }
        var best: (index: Int, value: Double)?
        for position in candidates.indices {
            let candidate = candidates[position]
            // Use the same isolated-spike rejection as the counter. One misplaced joint must
            // not move the form window away from the actual bottom of the rep.
            let value = filteredValue(
                previous: position > 0 ? candidates[position - 1].sample : nil,
                current: candidate.sample,
                next: position + 1 < candidates.count ? candidates[position + 1]
                    .sample : nil
            )
            if let previous = best {
                let better: Bool
                switch definition.signal {
                case .verticalTravel,
                     .shoulderDrop:
                    better = value > previous.value
                case .jointBend,
                     .verticalRise:
                    better = value < previous.value
                }
                if better {
                    best = (candidate.index, value)
                }
            } else {
                best = (candidate.index, value)
            }
        }
        return best?.index
    }

    /// Reject an isolated spike without smoothing across a tracking gap or inventing motion.
    private static func filteredValue(previous: Sample?, current: Sample, next: Sample?) -> Double {
        guard
            let previous, let next,
            current.time - previous.time <= 0.2, next.time - current.time <= 0.2 else {
            return current.value
        }
        let low = min(previous.value, next.value)
        let high = max(previous.value, next.value)
        return min(high, max(low, current.value))
    }

    /// Angle at `vertex` in degrees, with y scaled by the image aspect ratio so it matches x.
    static func angle(
        from a: JointPoint,
        vertex b: JointPoint,
        to c: JointPoint,
        aspectRatio: Double
    ) -> Double? {
        let first = (x: a.x - b.x, y: (a.y - b.y) * aspectRatio)
        let second = (x: c.x - b.x, y: (c.y - b.y) * aspectRatio)
        let firstLength = hypot(first.x, first.y)
        let secondLength = hypot(second.x, second.y)
        guard
            firstLength.isFinite, secondLength.isFinite,
            firstLength > 0, secondLength > 0 else {
            return nil
        }
        let cosine = (first.x * second.x + first.y * second.y) / (firstLength * secondLength)
        return acos(min(1, max(-1, cosine))) * 180 / .pi
    }

    private static func confidentPoint(
        _ role: JointRole,
        in frame: PoseFrame,
        side: BodySide
    ) -> JointPoint? {
        guard
            let point = frame.joints[role.joint(on: side)],
            point.confidence >= EvidenceRubric.minimumJointConfidence else {
            return nil
        }
        return point
    }

    private static func sample(
        from frame: PoseFrame,
        as definition: ExerciseDefinition,
        side: BodySide
    ) -> Sample? {
        guard frame.athleteVisible else {
            return nil
        }
        let posture = postureValue(in: frame, exercise: definition.kind, side: side)
        switch definition.signal {
        case .verticalTravel(let jointRole, let referenceRole):
            guard
                let joint = confidentPoint(jointRole, in: frame, side: side),
                let reference = confidentPoint(referenceRole, in: frame, side: side) else {
                return nil
            }
            return Sample(
                time: frame.time,
                value: joint.y,
                scale: reference.y,
                confidence: min(joint.confidence, reference.confidence),
                posture: posture
            )
        case .verticalRise(let jointRole, let referenceRole):
            // the reference (the hands on the bar) is optional per frame: `scale` holds its height or NaN.
            guard let joint = confidentPoint(jointRole, in: frame, side: side) else {
                return nil
            }
            let reference = confidentPoint(referenceRole, in: frame, side: side)
                ?? confidentPoint(referenceRole, in: frame, side: side == .left ? .right : .left)
            return Sample(
                time: frame.time,
                value: joint.y,
                scale: reference?.y ?? .nan,
                confidence: joint.confidence,
                posture: posture
            )
        case .shoulderDrop:
            // built over the whole set by `shoulderSamples`: it needs the nose offset and the gaps.
            return nil
        case .jointBend(let fromRole, let vertexRole, let toRole):
            guard
                let from = confidentPoint(fromRole, in: frame, side: side),
                let vertex = confidentPoint(vertexRole, in: frame, side: side),
                let to = confidentPoint(toRole, in: frame, side: side),
                let angle = angle(
                    from: from,
                    vertex: vertex,
                    to: to,
                    aspectRatio: frame.aspectRatio
                ) else {
                return nil
            }
            let firstSegment = hypot(from.x - vertex.x, (from.y - vertex.y) * frame.aspectRatio)
            let secondSegment = hypot(to.x - vertex.x, (to.y - vertex.y) * frame.aspectRatio)
            return Sample(
                time: frame.time,
                value: angle,
                scale: min(firstSegment, secondSegment),
                confidence: min(from.confidence, vertex.confidence, to.confidence),
                posture: posture
            )
        }
    }

    /// One camera-visible posture signal at a rep's deepest phase. Supporting joints need a
    /// higher confidence than the rep signal; a missing joint leaves the reading unavailable.
    private static func postureValue(
        in frame: PoseFrame,
        exercise: ExerciseKind,
        side: BodySide
    ) -> Double? {
        func point(_ role: JointRole) -> JointPoint? {
            guard let value = frame.joints[role.joint(on: side)], value.confidence >= 0.5 else {
                return nil
            }
            return value
        }
        switch exercise {
        case .bodyweightSquat,
             .staticLunge:
            guard let shoulder = point(.shoulder), let hip = point(.hip) else {
                return nil
            }
            let dx = shoulder.x - hip.x
            let dy = (shoulder.y - hip.y) * frame.aspectRatio
            guard hypot(dx, dy) >= 0.08 else {
                return nil
            }
            return atan2(abs(dx), abs(dy)) * 180 / .pi
        case .pushUp:
            guard
                let shoulder = point(.shoulder), let hip = point(.hip),
                let ankle = point(.ankle), abs(ankle.x - shoulder.x) >= 0.1 else {
                return nil
            }
            let dx = ankle.x - shoulder.x
            let share = (hip.x - shoulder.x) / dx
            guard (0.15 ... 0.85).contains(share) else {
                return nil
            }
            let dy = (ankle.y - shoulder.y) * frame.aspectRatio
            let length = hypot(dx, dy)
            guard length >= 0.15 else {
                return nil
            }
            let lineY = shoulder.y + share * (ankle.y - shoulder.y)
            return (hip.y - lineY) * frame.aspectRatio / length
        case .stiffLegDeadlift:
            guard
                let hip = point(.hip), let knee = point(.knee), let ankle = point(.ankle),
                let angle = angle(
                    from: hip,
                    vertex: knee,
                    to: ankle,
                    aspectRatio: frame.aspectRatio
                ) else {
                return nil
            }
            return 180 - angle
        case .pullUp,
             .muscleUp:
            // swing at the top: how far the hips sit forward or back of the shoulders, in torso lengths.
            guard let shoulder = point(.shoulder), let hip = point(.hip) else {
                return nil
            }
            let torso = hypot(shoulder.x - hip.x, (shoulder.y - hip.y) * frame.aspectRatio)
            guard torso >= 0.05 else {
                return nil
            }
            return abs(hip.x - shoulder.x) / torso
        }
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }

    private static func percentile(_ values: [Double], _ fraction: Double) -> Double {
        let sorted = values.sorted()
        return sorted[Int(Double(sorted.count - 1) * fraction)]
    }
}

/// What the movement looked like during a set, in the exercise's own unit.
nonisolated struct MovementDiagnostics: Equatable, Sendable {
    var requiredDepth: Double
    /// The side used for measurement, or the best tracked trunk side for count-only history.
    var measuredSide: BodySide?
    /// Deepest movement of the set, measured from the top it started from.
    var deepest = 0.0
    /// Movements that left the top and came back without reaching the bottom.
    var shallow = 0
    var deepestShallow = 0.0
    /// Full movements that were faster or slower than the rep window.
    var outsideTempo = 0
    /// Movements that went down again before coming back up far enough to end a rep.
    var incomplete = 0
    /// The set ended partway through a movement.
    var unfinished = false
    /// Median 3D deviation from side-on when it was above the side-view limit but the set was
    /// still measured.
    var angledView: Double?
    /// The set's joints were clear in less than the 80% advice needs: only clear reps counted.
    var partialVisibility: PartialVisibility?
    /// Reps of a partly visible set left out because their own frames were not clear enough.
    var unclearReps = 0
    /// The reps were counted from the shoulders going down and up, because the arm rubric could not
    /// read the elbow and wrist (a set filmed from the front, or the arm cut off by the picture).
    var countedFromShoulders = false
    /// The posture and range readings come from a side view. False for a push-up filmed at an angle
    /// or from the front: the reps count, and no form advice (end-of-set range cue included) rests
    /// on angles the camera bent.
    var postureFromSide = true
    /// The squats were counted from the hips going down and up, because the side rubric could not
    /// read the knee and ankle often enough (filmed from the front, the feet at the picture's edge,
    /// or the athlete out of view for a moment).
    var countedFromHips = false

    /// Sentences for the result screen, or nil when every movement counted.
    func explanation(for definition: ExerciseDefinition, counted: Int) -> String? {
        var parts: [String] = []
        let need = definition.formattedDepth(requiredDepth)
        if counted == 0 && deepest < definition.phases.leaveTop {
            parts
                .append(
                    "Finn saw almost no movement: the deepest point was \(definition.formattedDepth(deepest)), and a rep needs \(need)."
                )
        }
        if shallow > 0 {
            parts
                .append(
                    "\(shallow) \(shallow == 1 ? "movement was" : "movements were") too shallow to count: the deepest reached \(definition.formattedDepth(deepestShallow)), and a rep needs \(need)."
                )
        }
        if outsideTempo > 0 {
            parts
                .append(
                    "\(outsideTempo) \(outsideTempo == 1 ? "movement was" : "movements were") faster than \(String(format: "%.1f", definition.phases.minimumDuration)) s or slower than \(String(format: "%.0f", definition.phases.maximumDuration)) s."
                )
        }
        if incomplete > 0 {
            parts
                .append(
                    "\(incomplete) \(incomplete == 1 ? "movement" : "movements") went down again before coming back up far enough to count."
                )
        }
        if unfinished {
            parts.append("The last movement did not come back to the starting position.")
        }
        if countedFromShoulders {
            parts
                .append(
                    "Finn could not see your elbow and wrist well enough, so it counted the reps from your shoulders going down and up. It does not measure elbow bend or posture this way: film from the side with your whole arm in view for that."
                )
        }
        if countedFromHips {
            parts
                .append(
                    "Finn could not see your knees and ankles well enough, so it counted the squats from your hips going down and up. It gives no posture advice this way: film from the side with your whole body in view for that."
                )
        }
        if let angledView, angledView >= ViewCheck.clearlyFrontDegrees {
            parts
                .append(
                    "Finn saw you from the front, so it counted your reps without posture advice. Turn your side to the camera for advice next time."
                )
        } else if let angledView {
            parts
                .append(
                    "Finn saw you about \(Int(angledView.rounded()))° from side-on. Turn a little more side-on next time; counts are most reliable from the side."
                )
        }
        if let partialVisibility {
            let left = unclearReps == 0 ? ""
                : " \(unclearReps) \(unclearReps == 1 ? "rep was" : "reps were") left out because Finn could not see \(unclearReps == 1 ? "it" : "them") clearly."
            parts
                .append(
                    "Finn couldn’t see your \(partialVisibility.weakest.rawValue) in \(100 - partialVisibility.weakestShare)% of the set, so it counted only the reps it saw clearly and gives no posture advice.\(left) Keep your whole body in view for advice next time."
                )
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}
