import SwiftData
import SwiftUI

@main
struct DoseApp: App {
    @State private var env: AppEnvironment

    init() {
        let env = AppEnvironment()
        _env = State(initialValue: env)
        #if os(macOS)
        MacCapture.scheduleIfRequested(env: env)
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(env)
                .preferredColorScheme(.dark)
                .modelContainer(env.container)
        }
        #if os(iOS)
        .backgroundTask(.appRefresh(BackgroundRefresh.id)) {
            await MainActor.run {
                env.refreshSurfaces()
                BackgroundRefresh.schedule()
            }
        }
        #endif
        #if os(macOS)
        .defaultSize(width: 440, height: 940)
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
        #endif
    }
}
