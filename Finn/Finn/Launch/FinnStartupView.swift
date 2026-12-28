import SwiftUI

/// read local data off the main thread; retain failures for the existing recovery interface
nonisolated struct FinnStartupSnapshot: Sendable {
    let history: Result<[WorkoutSessionSummary], Error>
    let badges: [EarnedBadge]

    static func load(historyURL: URL? = nil, badgesURL: URL? = nil) -> Self {
        let history = Result { try LocalSessionStore(url: historyURL).load() }
        let badges = (try? LocalBadgeStore(url: badgesURL).load()) ?? []
        return Self(history: history, badges: badges)
    }
}

struct FinnStartupView: View {
    @State private var snapshot: FinnStartupSnapshot?
    @State private var pendingURL: URL?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let snapshot {
                ContentView(
                    source: CameraPoseSource.live(),
                    store: WidgetSharingSessionStore(base: LocalSessionStore()),
                    preferences: .app,
                    announcer: LiveAnnouncer(),
                    fitness: HealthKitWorkoutExporter(),
                    health: HealthKitReader(),
                    connectsAccessories: true,
                    startup: snapshot,
                    launchURL: $pendingURL,
                    routesURLsFromParent: true
                )
            }
        }
        .modifier(StartupPresentation(isReady: snapshot != nil))
        .preferredColorScheme(.dark)
        .task {
            guard snapshot == nil else {
                return
            }
            let loaded = await Task.detached(priority: .userInitiated) {
                FinnStartupSnapshot.load()
            }.value
            guard !Task.isCancelled else {
                return
            }
            snapshot = loaded
        }
        .onOpenURL { url in
            // queue cold-start links until ContentView can consume them, including during its fade
            pendingURL = url
        }
    }
}

/// Keep the animation local so dismissing it doesn't construct the camera and model again.
private struct StartupPresentation: ViewModifier {
    let isReady: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsWelcomeMark = !FinnPreferences.app.onboardingCompleted

    func body(content: Content) -> some View {
        let animate = showsWelcomeMark && !reduceMotion
        content
            .onChange(of: reduceMotion, initial: true) { _, reduced in
                if reduced { showsWelcomeMark = false }
            }
            .allowsHitTesting(!animate)
            .accessibilityHidden(animate)
            .overlay {
                if animate {
                    FinnLaunchCover(readyToReveal: isReady) { showsWelcomeMark = false }
                } else if !isReady {
                    FinnLaunchMark(previewReducesMotion: true)
                }
            }
    }
}

/// First launch and replay preview share the same one-second animation.
private struct FinnLaunchCover: View {
    let readyToReveal: Bool
    var previewReducesMotion = false
    let onFinished: () -> Void
    @State private var startedAt = ContinuousClock.now
    @State private var isVisible = true

    var body: some View {
        FinnLaunchMark(previewReducesMotion: previewReducesMotion)
            .opacity(isVisible ? 1 : 0)
            .task(id: readyToReveal) {
                guard readyToReveal else {
                    return
                }
                do {
                    try await ContinuousClock().sleep(until: startedAt.advanced(by: .milliseconds(800)))
                    try Task.checkCancellation()
                } catch { return }
                // never animate insertion of the native navigation underneath this cover
                withAnimation(.easeOut(duration: 0.20), completionCriteria: .removed) {
                    isVisible = false
                } completion: {
                    onFinished()
                }
            }
    }
}

#if DEBUG
    /// replay the production sequence without relaunching the simulator or touching saved data
    struct FinnLaunchPreview: View {
        var reducesMotion = false
        @State private var showsMark = true
        @State private var replayID = 0

        var body: some View {
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 16) {
                    Text("Launch animation").font(.title2.bold())
                    Text("1 second").foregroundStyle(.secondary)
                    Button("Replay", systemImage: "arrow.counterclockwise") {
                        replayID += 1
                        showsMark = true
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.white)
                    .foregroundStyle(.black)
                    .accessibilityIdentifier("launch.replay")
                }
                .allowsHitTesting(!showsMark)
                .accessibilityHidden(showsMark)
                if showsMark {
                    FinnLaunchCover(readyToReveal: true, previewReducesMotion: reducesMotion) {
                        showsMark = false
                    }
                    .id(replayID)
                }
            }
            .preferredColorScheme(.dark)
        }
    }
#endif

/// Draw the F at the display's frame cadence; Reduce Motion keeps the finished mark still.
struct FinnLaunchMark: View {
    var previewReducesMotion = false
    @Environment(\.accessibilityReduceMotion) private var systemReducesMotion
    private var reduceMotion: Bool {
        systemReducesMotion || previewReducesMotion
    }

    @Environment(\.scenePhase) private var scenePhase
    @State private var startedAt = Date.now

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || scenePhase != .active)) { context in
            let elapsed = max(0, context.date.timeIntervalSince(startedAt))
            FinnLogoMotionFrame(elapsed: elapsed, reducesMotion: reduceMotion)
                .frame(width: 156, height: 156)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Loading"))
        .accessibilityIdentifier("launch.loading")
    }

}
