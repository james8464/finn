import SwiftUI

/// how the person left the onboarding
enum OnboardingExit {
    /// through every screen: the onboarding can't be left early, only its questions skipped
    case completed
    /// Skip on the plan offer: straight to Home, where the coach offers one free workout
    case skippedPlan
}

/// the welcome, two demos, the first name, six questions (the last one picks the coach), the
/// plan summary, the plan offer, then a few details about the person.
/// Questions can be skipped; Continue waits for a first name, Access Finn for the training setup.
/// The answers go to `FinnPreferences` when the person leaves, and the camera is asked for later,
/// when a set starts
struct OnboardingView: View {
    let preferences: FinnPreferences
    /// called once the answers are saved (or the whole thing was skipped)
    let finished: (OnboardingProfile, OnboardingExit) -> Void

    @State private var stage = Stage.welcome
    @State private var step = Step.liveDemo
    @State private var profile: OnboardingProfile
    /// Finn's answer to the current choice; nil while Finn is quiet
    @State private var reaction: Reaction?
    @State private var reactionTask: Task<Void, Never>?
    /// true once the summary's bar has filled, so Back from the plan offer skips the wait
    @State private var planReady = false
    @FocusState private var nameFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { AppMotion.reduces(systemReduceMotion) }
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.dynamicTypeSize) private var typeSize

    private enum Stage { case welcome, questions, summary, plan, aboutYou }

    /// the paged screens, in order
    private enum Step: Int, CaseIterable {
        case liveDemo, wearablesDemo, name, goal, level, pastProgram, intensity, days, coach

        /// the questions carry the pink bar, from the goal to the coach
        static let questions = Step.goal.rawValue...Step.coach.rawValue

        /// this screen's place among the questions, from 1; nil before the first one
        var questionNumber: Int? {
            Self.questions.contains(rawValue) ? rawValue - Self.questions.lowerBound + 1 : nil
        }

        /// the two demos only show what Finn does: there is nothing to skip, Continue is enough
        var isDemo: Bool { self == .liveDemo || self == .wearablesDemo }
    }

    private struct Reaction: Equatable {
        let line: String
        /// false while the LEDs light up
        var speaks: Bool
    }

    /// 00-Notes: Finn's line fades in over 180 ms
    private static let lineFade = 0.18
    /// how long the line stays before the next screen
    private static let lineHold = 1.5

    init(preferences: FinnPreferences, finished: @escaping (OnboardingProfile, OnboardingExit) -> Void) {
        self.preferences = preferences
        self.finished = finished
        _profile = State(initialValue: preferences.onboardingProfile)
    }

    var body: some View {
        Group {
            switch stage {
            case .welcome:
                OnboardingWelcomeView { show(.questions) }
                    .transition(.opacity)
            case .questions:
                questions
                    .transition(.opacity)
            case .summary:
                PlanSummaryView(profile: profile, isReady: $planReady,
                                back: { show(.questions) }, next: { show(.plan) })
                    .transition(.opacity)
            case .plan:
                PaywallView(back: { show(.summary) }, next: { show(.aboutYou) },
                            skip: { finish(.skippedPlan) })
                    .transition(.opacity)
            case .aboutYou:
                AboutYouView(profile: $profile, back: { show(.plan) }, finish: { finish() })
                    .transition(.opacity)
            }
        }
        .background(HomeStyle.background.ignoresSafeArea())
        .tint(HomeStyle.accent)
        // whoever answers on these screens: Finn until another coach is picked
        .environment(\.coach, profile.coach)
        .interactiveDismissDisabled()
    }

    private func show(_ next: Stage) {
        withAnimation(reduceMotion ? nil : HomeStyle.spring) { stage = next }
    }

    // MARK: Chrome

    private var questions: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 20)
                .padding(.top, 18)
            TabView(selection: $step) {
                page(String(localized: "Finn watches every rep"),
                     String(localized: "Set your iPhone down. Move with Finn.")) {
                    LiveCoachingDemo()
                }
                .tag(Step.liveDemo)
                page(String(localized: "On your wrist"),
                     String(localized: "Feel the tempo on your wrist. Hear my cues through your iPhone.")) {
                    WearablesDemo()
                }
                .tag(Step.wearablesDemo)
                namePage.tag(Step.name)
                goalPage.tag(Step.goal)
                levelPage.tag(Step.level)
                pastProgramPage.tag(Step.pastProgram)
                intensityPage.tag(Step.intensity)
                daysPage.tag(Step.days)
                coachPage.tag(Step.coach)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(reduceMotion ? nil : HomeStyle.spring, value: step)
            // the options stay as they are while Finn answers
            .disabled(reaction != nil)
            if let reaction {
                FinnReaction(line: reaction.line, speaks: reaction.speaks)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .transition(.opacity)
            }
            actions
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
        }
        .onChange(of: step) { _, newStep in
            endReaction()
            nameFocused = newStep == .name
        }
    }

    /// the row (Back, the counter, Skip), then the pink bar
    private var header: some View {
        VStack(spacing: 15) {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(spacing: 4) {
                        HStack {
                            backButton
                            Spacer()
                            skipButton
                        }
                        counter.font(.footnote.weight(.semibold))
                    }
                } else {
                    // the counter sits in the middle of the screen, whatever the widths of Back and Skip
                    HStack {
                        backButton.accessibilitySortPriority(3)
                        Spacer()
                        skipButton.accessibilitySortPriority(1)
                    }
                    .overlay {
                        counter.font(.subheadline.weight(.semibold)).accessibilitySortPriority(2)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            // the counter above already says how far along this is. Before the first question
            // both keep their place, unseen, so the screen doesn't move when they appear
            ProgressView(value: Double(step.questionNumber ?? 0), total: Double(Step.questions.count))
                .tint(DashboardStyle.accent)
                .opacity(step.questionNumber == nil ? 0 : 1)
                .accessibilityHidden(true)
                .animation(reduceMotion ? nil : HomeStyle.spring, value: step)
        }
    }

    private var counter: some View {
        Text("\(step.questionNumber ?? 1) of \(Step.questions.count)")
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .opacity(step.questionNumber == nil ? 0 : 1)
            .accessibilityHidden(step.questionNumber == nil)
    }

    private var backButton: some View {
        OnboardingBackButton {
            guard let previous = Step(rawValue: step.rawValue - 1) else { return }
            withAnimation(reduceMotion ? nil : HomeStyle.spring) { step = previous }
        }
        .disabled(step == .liveDemo)
        .opacity(step == .liveDemo ? 0 : 1)
    }

    /// skips this screen only: the onboarding itself can't be left early. Smaller and quieter than
    /// Back, with the full 44 pt target. Not there on the demos: Back holds the row's height and the
    /// counter is centred on its own, so nothing moves when it appears
    @ViewBuilder private var skipButton: some View {
        if !step.isDemo {
            Button(action: goToNextStep) {
                Text("Skip")
                    .font(.subheadline.weight(.medium))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(HomeStyle.supportingText)
            .accessibilityIdentifier("onboarding.skip")
        }
    }

    /// the first name is the one answer Continue waits for: two titles use it
    private var continueDisabled: Bool { step == .name && profile.preferredName == nil }

    private var actions: some View {
        Button(action: advance) {
            PrimaryActionLabel(title: "Continue", tone: .dark)
        }
        .buttonStyle(PressableStyle())
        .disabled(continueDisabled)
        .opacity(continueDisabled ? 0.4 : 1)
        .accessibilityIdentifier("onboarding.continue")
    }

    // MARK: Finn's reaction

    /// what Finn says about the current answer; nil on the demos, the name, or with no answer
    private var finnLine: String? {
        switch step {
        case .liveDemo, .wearablesDemo, .name, .coach: nil
        case .goal: profile.goal?.finnLine
        case .level: profile.level?.finnLine
        case .pastProgram:
            profile.followedProgram.map {
                $0 ? String(localized: "Good. We'll build on what worked.")
                   : String(localized: "No problem. We'll build one together.")
            }
        case .intensity: profile.intensity?.finnLine
        case .days: profile.days?.finnLine
        }
    }

    /// Continue: Finn answers the choice first, then the next screen comes by itself. Tapping
    /// again while Finn speaks moves on at once
    private func advance() {
        guard reactionTask == nil, let line = finnLine else {
            goToNextStep()
            return
        }
        reactionTask = Task { await react(with: line) }
    }

    private func react(with line: String) async {
        guard !Task.isCancelled else { return }
        let fade = Animation.easeInOut(duration: Self.lineFade)
        if reduceMotion {
            withAnimation(fade) { reaction = Reaction(line: line, speaks: true) }
        } else {
            withAnimation(fade) { reaction = Reaction(line: line, speaks: false) }
            do { try await Task.sleep(for: .seconds(FinnReaction.waveDuration)) } catch { return }
            withAnimation(fade) { reaction?.speaks = true }
        }
        // VoiceOver reads the line, then waits for Continue rather than moving on by itself
        if voiceOverEnabled {
            AccessibilityNotification.Announcement(line).post()
            return
        }
        do { try await Task.sleep(for: .seconds(Self.lineFade + Self.lineHold)) } catch { return }
        goToNextStep()
    }

    private func endReaction() {
        reactionTask?.cancel()
        reactionTask = nil
        guard reaction != nil else { return }
        withAnimation(.easeInOut(duration: Self.lineFade)) { reaction = nil }
    }

    private func goToNextStep() {
        endReaction()
        if let next = Step(rawValue: step.rawValue + 1) {
            withAnimation(reduceMotion ? nil : HomeStyle.spring) { step = next }
        } else {
            // new answers, a new plan: the summary customises it again
            planReady = false
            show(.summary)
        }
    }

    private func finish(_ exit: OnboardingExit = .completed) {
        endReaction()
        preferences.apply(profile)
        finished(profile, exit)
    }

    // MARK: Pages

    private func page<Content: View>(_ title: String, _ subtitle: String? = nil,
                                     @ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.largeTitle.bold())
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let subtitle {
                        Text(subtitle)
                            .font(.body)
                            .foregroundStyle(HomeStyle.supportingText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 28)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
    }

    private var namePage: some View {
        page(String(localized: "What should I call you?")) {
            OnboardingNameField(name: $profile.firstName, focus: $nameFocused) {
                if !continueDisabled { advance() }
            }
        }
    }

    private var goalPage: some View {
        page(profile.preferredName.map { String(localized: "Your training goal, \($0)") }
                ?? String(localized: "Training goal"),
             String(localized: "Choose a focus for better coaching")) {
            VStack(spacing: 10) {
                ForEach(TrainingGoal.allCases, id: \.self) { goal in
                    ChoiceCard(title: goal.title, detail: nil,
                               selected: profile.goal == goal) {
                        profile.goal = profile.goal == goal ? nil : goal
                    }
                    .accessibilityIdentifier("onboarding.goal.\(goal.rawValue)")
                }
            }
        }
    }

    private var levelPage: some View {
        page(String(localized: "Training experience"),
             String(localized: "Adjusts training plan")) {
            VStack(spacing: 10) {
                ForEach(TrainingLevel.allCases, id: \.self) { level in
                    ChoiceCard(title: level.title, detail: nil,
                               selected: profile.level == level) {
                        profile.level = profile.level == level ? nil : level
                    }
                    .accessibilityIdentifier("onboarding.level.\(level.rawValue)")
                }
            }
        }
    }

    /// Yes opens a second question below, to scroll to; No (or no answer) clears it
    private var pastProgramPage: some View {
        page(String(localized: "Have you ever followed a training program?")) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach([true, false], id: \.self) { answer in
                    ChoiceCard(title: answer ? String(localized: "Yes") : String(localized: "No"),
                               detail: nil, selected: profile.followedProgram == answer) {
                        withAnimation(reduceMotion ? nil : HomeStyle.spring) {
                            profile.followedProgram = profile.followedProgram == answer ? nil : answer
                            if profile.followedProgram != true { profile.stopReasons = [] }
                        }
                    }
                    .accessibilityIdentifier("onboarding.program.\(answer ? "yes" : "no")")
                }
                if profile.followedProgram == true {
                    stopReasons
                        .transition(.opacity)
                }
            }
        }
    }

    private var stopReasons: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Why did you stop?")
                    .font(.title2.bold())
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("Select all that apply")
                    .font(.subheadline)
                    .foregroundStyle(HomeStyle.supportingText)
            }
            .padding(.top, 22)
            .padding(.bottom, 4)
            ForEach(ProgramStopReason.allCases, id: \.self) { reason in
                ChoiceCard(title: reason.title, detail: nil,
                           selected: profile.stopReasons.contains(reason)) {
                    if let index = profile.stopReasons.firstIndex(of: reason) {
                        profile.stopReasons.remove(at: index)
                    } else {
                        profile.stopReasons.append(reason)
                    }
                }
                .accessibilityIdentifier("onboarding.stopReason.\(reason.rawValue)")
            }
        }
    }

    private var intensityPage: some View {
        page(profile.preferredName.map { String(localized: "How hard do you want me to push you, \($0)?") }
                ?? String(localized: "How hard do you want me to push you?")) {
            VStack(spacing: 10) {
                ForEach(TrainingIntensity.allCases, id: \.self) { intensity in
                    ChoiceCard(title: intensity.title, detail: nil,
                               selected: profile.intensity == intensity) {
                        profile.intensity = profile.intensity == intensity ? nil : intensity
                    }
                    .accessibilityIdentifier("onboarding.intensity.\(intensity.rawValue)")
                }
            }
        }
    }

    private var daysPage: some View {
        page(String(localized: "How many days a week are you ready to train?")) {
            VStack(spacing: 10) {
                ForEach(TrainingDays.allCases, id: \.self) { days in
                    ChoiceCard(title: days.title, detail: nil,
                               selected: profile.days == days) {
                        profile.days = profile.days == days ? nil : days
                    }
                    .accessibilityIdentifier("onboarding.days.\(days.rawValue)")
                }
            }
        }
    }

    private var coachPage: some View {
        page(String(localized: "Choose your coach")) {
            CoachChoiceView(selection: $profile.coach)
        }
    }
}

/// one answer: an anthracite card with an empty circle on the left. Chosen, the circle fills pink
/// with a black tick and a pink outline is drawn inside the card's edge, so nothing moves.
/// Animated like the paywall's plans
private struct ChoiceCard: View {
    let title: String
    let detail: String?
    let selected: Bool
    let tap: () -> Void
    @Environment(\.finnSelectionFill) private var selectionFill
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { AppMotion.reduces(systemReduceMotion) }

    private static let fill = Color(red: 0x1E / 255, green: 0x1E / 255, blue: 0x1E / 255)
    private static let ring = Color(red: 0xB7 / 255, green: 0xB7 / 255, blue: 0xB7 / 255)
    private static let radius: CGFloat = 22
    private static let inset: CGFloat = 16
    private static let circle: CGFloat = 20
    private static let ringWidth: CGFloat = 1.8
    private static let tick: CGFloat = 12
    /// the chosen card's outline: a softer pink, thinner than the tick's circle
    private static let outline = Color(red: 0xF1 / 255, green: 0x5F / 255, blue: 0xA1 / 255)
    private static let outlineWidth: CGFloat = 1.25

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        Button {
            withAnimation(reduceMotion ? nil : HomeStyle.spring) { tap() }
        } label: {
            HStack(alignment: .center, spacing: Self.inset) {
                indicator
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.white)
                    if let detail {
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(HomeStyle.supportingText)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(Self.inset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Self.fill, in: shape)
            // always there and only faded: the paged TabView drops the animation of views that
            // appear or disappear, so the old choice would linger and the new one pop
            .overlay {
                shape.strokeBorder(Self.outline, lineWidth: Self.outlineWidth)
                    .opacity(selected ? 1 : 0)
            }
            .contentShape(shape)
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
        .finnFeedback(.selection, trigger: selected)
    }

    /// the same 20 pt circle in both states: an empty grey ring, or pink with a 12 pt black tick.
    /// Like the paywall's icon, it fades and shifts grey to pink at once
    private var indicator: some View {
        let tint = selected ? DashboardStyle.accent : Self.ring
        return ZStack {
            Circle().strokeBorder(tint, lineWidth: Self.ringWidth)
            Circle().fill(selectionFill)
                .opacity(selected ? 1 : 0)
            Image(systemName: "checkmark")
                .resizable()
                .scaledToFit()
                .fontWeight(.bold)
                .foregroundStyle(.black)
                .frame(width: Self.tick, height: Self.tick)
                .opacity(selected ? 1 : 0)
        }
        .frame(width: Self.circle, height: Self.circle)
        .accessibilityHidden(true)
    }
}
