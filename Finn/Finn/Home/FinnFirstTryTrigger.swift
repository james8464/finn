import SwiftUI

/// Whether this person has tried Finn. Kept across launches; Replay onboarding resets it.
enum FinnFirstTry {
    static let key = "finn.hasTriedFinn"
    #if DEBUG
    /// UI-test demo launches use a throwaway store, so every run starts on Try Finn.
    static let defaults: UserDefaults = ProcessInfo.processInfo.arguments.contains("-finn-ui-demo")
        ? UserDefaults(suiteName: "FinnDemo-\(UUID().uuidString)") ?? .standard
        : .standard
    #else
    static let defaults = UserDefaults.standard
    #endif
}

extension View {
    /// Presents Try Finn (`TryFinn/`) while `isPresented`; a started set then sets `hasTriedFinn`.
    func finnFirstTryTrigger(isPresented: Binding<Bool>, hasTriedFinn: Binding<Bool>) -> some View {
        tryFinn(isPresented: isPresented, hasTriedFinn: hasTriedFinn)
    }
}
