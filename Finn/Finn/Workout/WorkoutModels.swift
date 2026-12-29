import Foundation

nonisolated enum BodyJoint: String, Codable, Hashable, CaseIterable {
    case leftHip
    case leftKnee
    case leftAnkle
    case rightHip
    case rightKnee
    case rightAnkle
    case leftShoulder
    case leftElbow
    case leftWrist
    case rightShoulder
    case rightElbow
    case rightWrist
    /// Only used to check the chin against the hands on pull-ups.
    case nose

    // The raw strings are part of the replay format. Avoid hashing those strings on
    // every joint lookup as the live monitor revisits all frames of a set.
    func hash(into hasher: inout Hasher) {
        switch self {
        case .leftHip: hasher.combine(0)
        case .leftKnee: hasher.combine(1)
        case .leftAnkle: hasher.combine(2)
        case .rightHip: hasher.combine(3)
        case .rightKnee: hasher.combine(4)
        case .rightAnkle: hasher.combine(5)
        case .leftShoulder: hasher.combine(6)
        case .leftElbow: hasher.combine(7)
        case .leftWrist: hasher.combine(8)
        case .rightShoulder: hasher.combine(9)
        case .rightElbow: hasher.combine(10)
        case .rightWrist: hasher.combine(11)
        case .nose: hasher.combine(12)
        }
    }
}

nonisolated struct JointPoint: Codable, Equatable {
    let x: Double
    let y: Double
    let confidence: Double

    /// Invalid coordinates are missing evidence, never a point at the edge of the picture.
    var isUsable: Bool {
        x.isFinite && y.isFinite && confidence.isFinite
            && (0 ... 1).contains(x) && (0 ... 1).contains(y)
            && confidence > 0 && confidence <= 1
    }
}

/// How the person doing the set was followed in a frame.
nonisolated enum AthleteTracking: String, Codable, Equatable, Sendable {
    /// `joints` are the athlete's; anyone else is in `bystanders` and ignored.
    case tracked
    /// The athlete is not visible in this frame (hidden, out of view, or not yet found).
    case hidden
}

nonisolated struct PoseFrame: Codable, Equatable {
    static let maximumAspectRatio = 10.0

    /// Seconds since the current capture began.
    private(set) var time: TimeInterval
    /// People Vision found in the frame, the athlete included.
    let subjectCount: Int
    /// Vision coordinates normalised to the image: x by its width, y by its height, origin at top left.
    /// With `athleteTracking` set, these are the athlete's joints only.
    let joints: [BodyJoint: JointPoint]
    /// Image height divided by width. Joint angles scale y by this so both axes use the same unit.
    let aspectRatio: Double
    /// Vision's 18-point body keypoints (shape [1, 3, 18], flattened) for the optional exercise classifier.
    let keypoints: [Float]?
    /// Degrees between the body's left-right axis and the camera's line of sight, from Vision 3D pose.
    /// 0 is a true side view and 90 faces the camera. Nil when no 3D estimate exists for this frame.
    let profileDeviationDegrees: Double?
    /// Nil for frames from a source that does not follow one person (tests, older recordings);
    /// the evidence gate then refuses sets with someone else in view.
    let athleteTracking: AthleteTracking?
    /// Everyone else Vision found, for drawing them greyed out. Never analysed.
    let bystanders: [[BodyJoint: JointPoint]]?

    init(
        time: TimeInterval,
        subjectCount: Int,
        joints: [BodyJoint: JointPoint],
        aspectRatio: Double = 1,
        keypoints: [Float]? = nil,
        profileDeviationDegrees: Double? = nil,
        athleteTracking: AthleteTracking? = nil,
        bystanders: [[BodyJoint: JointPoint]]? = nil
    ) {
        self.time = time
        self.subjectCount = subjectCount
        let validGeometry = aspectRatio.isFinite && aspectRatio > 0 && aspectRatio <= Self.maximumAspectRatio
        self.joints = validGeometry ? joints.filter { $0.value.isUsable } : [:]
        self.aspectRatio = aspectRatio
        self.keypoints = validGeometry && keypoints?.count == 54 && keypoints?.allSatisfy(\.isFinite) == true
            ? keypoints : nil
        self.profileDeviationDegrees = profileDeviationDegrees.flatMap {
            $0.isFinite && (0 ... 90).contains($0) ? $0 : nil
        }
        self.athleteTracking = athleteTracking
        self.bystanders = validGeometry ? bystanders?.map { $0.filter { $0.value.isUsable } } : nil
    }

    // Decoded replays must pass the same checks as live camera frames.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            time: try values.decode(TimeInterval.self, forKey: .time),
            subjectCount: try values.decode(Int.self, forKey: .subjectCount),
            joints: try values.decode([BodyJoint: JointPoint].self, forKey: .joints),
            aspectRatio: try values.decodeIfPresent(Double.self, forKey: .aspectRatio) ?? 1,
            keypoints: try values.decodeIfPresent([Float].self, forKey: .keypoints),
            profileDeviationDegrees: try values.decodeIfPresent(
                Double.self,
                forKey: .profileDeviationDegrees
            ),
            athleteTracking: try values.decodeIfPresent(AthleteTracking.self, forKey: .athleteTracking),
            bystanders: try values.decodeIfPresent([[BodyJoint: JointPoint]].self, forKey: .bystanders)
        )
    }

    /// Binary searches and duration measurements require one strictly increasing capture clock.
    /// Sorting a broken stream would join movements that were never observed together.
    static func hasIncreasingTimestamps(_ frames: [PoseFrame]) -> Bool {
        var previous = -Double.infinity
        for frame in frames {
            guard frame.time.isFinite, frame.time >= 0, frame.time > previous else {
                return false
            }
            previous = frame.time
        }
        return true
    }

    func retimed(to time: TimeInterval) -> PoseFrame {
        // The capture queue already validated the geometry. Share its storage when
        // the camera source changes the clock from preview time to set time.
        var copy = self
        copy.time = time
        return copy
    }

    /// The athlete's joints are in this frame and can be measured, whoever else is around.
    var athleteVisible: Bool {
        subjectCount > 0 && (athleteTracking == .tracked || (athleteTracking == nil && subjectCount == 1))
    }
}

nonisolated struct RepMetric: Codable, Equatable {
    let number: Int
    let startTime: TimeInterval
    let endTime: TimeInterval
    /// Range of this rep in its exercise's own unit: the squat stores hip travel divided by
    /// standing leg length; angle-based exercises store degrees of bend from the starting position.
    let relativeRange: Double
    /// Optional side-view posture reading at the deepest phase. Its meaning is exercise-specific;
    /// older saved sessions have no reading and must not produce posture advice.
    let postureValue: Double?

    var duration: TimeInterval {
        endTime - startTime
    }

    var isValid: Bool {
        number > 0 && startTime.isFinite && endTime.isFinite
            && startTime >= 0 && endTime > startTime
            && relativeRange.isFinite && relativeRange >= 0
            && (postureValue?.isFinite ?? true)
    }

    /// The squat's original name for `relativeRange`, kept for existing callers and saved history.
    var normalisedHipTravel: Double {
        relativeRange
    }

    init(
        number: Int,
        startTime: TimeInterval,
        endTime: TimeInterval,
        relativeRange: Double,
        postureValue: Double? = nil
    ) {
        self.number = number
        self.startTime = startTime
        self.endTime = endTime
        self.relativeRange = relativeRange
        self.postureValue = postureValue
    }

    init(
        number: Int,
        startTime: TimeInterval,
        endTime: TimeInterval,
        normalisedHipTravel: Double,
        postureValue: Double? = nil
    ) {
        self.init(
            number: number,
            startTime: startTime,
            endTime: endTime,
            relativeRange: normalisedHipTravel,
            postureValue: postureValue
        )
    }

    private enum CodingKeys: String, CodingKey {
        case number
        case startTime
        case endTime
        case relativeRange = "normalizedHipTravel"
        case postureValue
    }
}

nonisolated struct SetAnalysis: Codable, Equatable {
    let reps: [RepMetric]
    let confidence: Double
    let rubricVersion: String
}

/// One rep's lowest moment, kept in memory to draw its skeleton on the result.
nonisolated struct RepSnapshot: Equatable {
    let number: Int
    let range: Double
    let frame: PoseFrame
}

/// The deepest and shallowest reps of a measured set, compared within the person's own set
/// rather than against a universal target.
nonisolated struct RepExtremes: Equatable {
    let deepest: RepSnapshot
    let shallowest: RepSnapshot

    static func make(
        _ analysis: SetAnalysis,
        frames: [PoseFrame],
        definition: ExerciseDefinition
    ) -> RepExtremes? {
        guard
            analysis.reps.count >= 2,
            let deep = analysis.reps.max(by: { $0.relativeRange < $1.relativeRange }),
            let shallow = analysis.reps.min(by: { $0.relativeRange < $1.relativeRange }),
            deep.number != shallow.number,
            let deepFrame = ExerciseAnalyzer.deepestFrame(of: deep, in: frames, as: definition),
            let shallowFrame = ExerciseAnalyzer.deepestFrame(of: shallow, in: frames, as: definition)
        else {
            return nil
        }
        return RepExtremes(
            deepest: RepSnapshot(number: deep.number, range: deep.relativeRange, frame: deepFrame),
            shallowest: RepSnapshot(
                number: shallow.number,
                range: shallow.relativeRange,
                frame: shallowFrame
            )
        )
    }
}

nonisolated enum AnalysisOutcome: Equatable {
    case analyzed(SetAnalysis)
    case insufficientView(String)
    case failed(String)
}

nonisolated enum BodySide: String, Codable, Equatable {
    case left
    case right
}

/// A joint named without its body side. The evidence gate picks the side the camera tracks best.
nonisolated enum JointRole: String, Equatable, Sendable {
    case shoulder
    case elbow
    case wrist
    case hip
    case knee
    case ankle

    func joint(on side: BodySide) -> BodyJoint {
        switch (self, side) {
        case (.shoulder, .left):
            .leftShoulder
        case (.shoulder, .right):
            .rightShoulder
        case (.elbow, .left):
            .leftElbow
        case (.elbow, .right):
            .rightElbow
        case (.wrist, .left):
            .leftWrist
        case (.wrist, .right):
            .rightWrist
        case (.hip, .left):
            .leftHip
        case (.hip, .right):
            .rightHip
        case (.knee, .left):
            .leftKnee
        case (.knee, .right):
            .rightKnee
        case (.ankle, .left):
            .leftAnkle
        case (.ankle, .right):
            .rightAnkle
        }
    }
}

nonisolated enum EvidenceReason: String, Codable {
    case tooShort
    case missingJoints
    case lowConfidence
    case multiplePeople
    case unstableFraming
    case trackingGap
}

nonisolated enum EvidenceAssessment: Equatable {
    case usable(BodySide)
    case reject(EvidenceReason)

    var isRejected: Bool {
        if case .reject = self {
            return true
        }
        return false
    }
}

nonisolated enum FramingStatus: Equatable {
    case checking
    case adjustPosition
    case landmarksVisible
    /// Vision 3D pose sees the person from an angle the exercise does not support.
    case turnToExpectedView
}

nonisolated enum CueKind: String, Codable, Sendable {
    case rangeDecreased
    case torsoTiltIncreased
    case hipDropIncreased
    case kneeBendIncreased
    case swingIncreased
    // a fault seen on at least two reps (`FormCheck`), not a change within the set.
    case pushUpHipsSag
    case pushUpHipsPike
    case pushUpDepth
    case squatChestDrop
    case squatDepth
    case lungeTorsoLean
    case lungeFrontKnee
    case deadliftKneeBend
    case deadliftHinge
}

nonisolated struct Cue: Codable, Equatable {
    let kind: CueKind
    let repNumbers: [Int]
    let earlierMedian: Double
    let laterMedian: Double
    let observation: String
    let nextAction: String
}

nonisolated enum ExerciseKind: String, Codable, Equatable, CaseIterable {
    case bodyweightSquat
    case pushUp
    case staticLunge
    case stiffLegDeadlift
    case pullUp
    case muscleUp
}

nonisolated enum CameraView: String, Codable, Equatable {
    case side
    case front
}

nonisolated enum CueResponse: String, Codable, Equatable {
    case unanswered
    case notRelevant
}

nonisolated struct SetSummary: Codable, Equatable, Identifiable {
    let id: UUID
    let sessionID: UUID
    let capturedAt: Date
    let bodySide: BodySide
    let analysis: SetAnalysis
    let cue: Cue?
    var cueResponse: CueResponse
    let exercise: ExerciseKind
    let cameraView: CameraView
    /// What this set showed (`SetIssue`), for the person's most frequent pattern. Nil in summaries
    /// saved before 13 October 2026.
    let issues: [SetIssue]?
    /// Form checks with enough readable reps, including checks that found no fault. Nil in older
    /// saved sets and sets whose view did not support side-view form measurements.
    let formMeasurements: [FormMeasurement]?
    /// True when the joints were clear in only 65 to 80% of the set: its clear reps were counted,
    /// without advice or comparison. Nil for a fully visible set and in older summaries.
    let partlyVisible: Bool?
    /// False when the camera angle changed or did not support range comparisons.
    let rangeComparisonSupported: Bool?

    init(
        id: UUID,
        sessionID: UUID,
        capturedAt: Date,
        bodySide: BodySide,
        analysis: SetAnalysis,
        cue: Cue?,
        cueResponse: CueResponse,
        exercise: ExerciseKind = .bodyweightSquat,
        cameraView: CameraView = .side,
        issues: [SetIssue]? = nil,
        formMeasurements: [FormMeasurement]? = nil,
        partlyVisible: Bool? = nil,
        rangeComparisonSupported: Bool? = nil
    ) {
        self.id = id
        self.sessionID = sessionID
        self.capturedAt = capturedAt
        self.bodySide = bodySide
        self.analysis = analysis
        self.cue = cue
        self.cueResponse = cueResponse
        self.exercise = exercise
        self.cameraView = cameraView
        self.issues = issues
        self.formMeasurements = formMeasurements
        self.partlyVisible = partlyVisible
        self.rangeComparisonSupported = rangeComparisonSupported
    }

    private enum CodingKeys: String, CodingKey {
        case id, sessionID, capturedAt, bodySide, analysis, cue, cueResponse
        case exercise, cameraView, issues, formMeasurements, partlyVisible, rangeComparisonSupported
    }

    /// `exercise`, `cameraView` and `cueResponse` arrived after the first saved sets, and a
    /// property's initialiser default does not apply when decoding. Read them leniently, so a set
    /// saved by an older build still loads as the side-view squat it was.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        sessionID = try container.decode(UUID.self, forKey: .sessionID)
        capturedAt = try container.decode(Date.self, forKey: .capturedAt)
        bodySide = try container.decode(BodySide.self, forKey: .bodySide)
        analysis = try container.decode(SetAnalysis.self, forKey: .analysis)
        cue = try container.decodeIfPresent(Cue.self, forKey: .cue)
        cueResponse = try container.decodeIfPresent(
            CueResponse.self,
            forKey: .cueResponse
        ) ?? .unanswered
        exercise = try container.decodeIfPresent(
            ExerciseKind.self,
            forKey: .exercise
        ) ?? .bodyweightSquat
        cameraView = try container.decodeIfPresent(CameraView.self, forKey: .cameraView) ?? .side
        issues = try container.decodeIfPresent([SetIssue].self, forKey: .issues)
        formMeasurements = try container.decodeIfPresent(
            [FormMeasurement].self,
            forKey: .formMeasurements
        )
        partlyVisible = try container.decodeIfPresent(Bool.self, forKey: .partlyVisible)
        rangeComparisonSupported = try container.decodeIfPresent(Bool.self, forKey: .rangeComparisonSupported)
    }
}

nonisolated struct WorkoutSessionSummary: Codable, Equatable, Identifiable {
    let id: UUID
    let startedAt: Date
    var sets: [SetSummary]
    /// The Apple Health workout saved for this session, so it is never saved twice. Nil until then,
    /// and in sessions saved before 13 October 2026 (decoded as absent).
    var fitnessWorkout: FitnessWorkoutRecord? = nil
    /// True while the session can still take sets: saved with every set and cleared when it ends
    /// (Done, Finish session, or the break that starts a new session). After iOS terminates Finn
    /// without Done, the next launch finds the session still open. Nil once finished, and in
    /// sessions saved by earlier builds, which count as finished.
    var isOpen: Bool? = nil
}

nonisolated extension WorkoutSessionSummary {
    /// The longest break between two sets of one session. Cancel, or the app going to the background
    /// during a set, leaves the session open without Done; a set measured after a longer break starts
    /// a new session, so one session, and its Apple Health workout, never spans hours or days.
    static let longestBreak: TimeInterval = 30 * 60

    /// Whether a set measured at `date` still belongs to this session.
    func continues(at date: Date) -> Bool {
        let latest = sets.map(\.capturedAt).max() ?? startedAt
        let interval = date.timeIntervalSince(latest)
        return interval.isFinite && (0 ... Self.longestBreak).contains(interval)
    }
}
