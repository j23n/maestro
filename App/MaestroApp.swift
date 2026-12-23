import SwiftData
import SwiftUI

@main
struct MaestroApp: App {
    @State private var model = AppModel()
    /// UI tests (`make screenshots`) pass -uiTesting for an empty, in-memory learner store.
    private let container = LearnerSchema.makeContainer(
        inMemory: ProcessInfo.processInfo.arguments.contains("-uiTesting"))

    init() { AppFonts.register() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(model.prefs)
        }
        .modelContainer(container)
        #if os(macOS)
        .defaultSize(width: 1180, height: 780)
        #endif

        #if os(macOS)
        Settings {
            NavigationStack { SettingsView().withRoutes() }
                .appType()
                .toolbarBackground(Theme.background, for: .windowToolbar)
                .frame(width: 560)
                .frame(minHeight: 620)
                .environment(model)
                .environment(model.prefs)
                .modelContainer(container)
        }
        #endif
    }
}
