import SwiftUI

@main
struct FinnWatchApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var link = WatchLink()

    var body: some Scene {
        WindowGroup {
            WatchSetView(link: link)
                .task { link.start() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        link.start()
                    }
                }
        }
    }
}
