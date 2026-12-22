import SwiftData
import SwiftUI

/// Tabs on iPhone; a sidebar on iPad and Mac (HANDOFF.md 2: Read, Dictionary, Reference, Remember, Listen).
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var showOnboarding = false
    /// Each tab's navigation stack.
    @State private var paths: [AppTab: [Route]] = [:]
    /// Watched so the Remember badge follows reviews and new cards.
    @Query private var cards: [Card]
    @Query private var states: [ScheduleState]

    private var dueCount: Int {
        _ = (cards.count, states.count)
        return RememberStore(context: context, prefs: prefs, content: model.content).queue(now: .now).count
    }

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.selectedTab) {
            Tab("Read", systemImage: "doc.text", value: AppTab.read) {
                NavigationStack(path: path(.read)) { LibraryView().withRoutes() }
                    .environment(\.openRoute, OpenRouteAction { paths[.read, default: []].append($0) })
            }
            Tab("Dictionary", systemImage: "book", value: AppTab.dictionary) {
                NavigationStack(path: path(.dictionary)) { DictionaryView().withRoutes() }
                    .environment(\.openRoute, OpenRouteAction { paths[.dictionary, default: []].append($0) })
            }
            Tab("Reference", systemImage: "books.vertical", value: AppTab.reference) {
                ReferenceTab(path: path(.reference))
            }
            Tab("Remember", systemImage: "rectangle.on.rectangle", value: AppTab.remember) {
                NavigationStack(path: path(.remember)) { RememberView().withRoutes() }
                    .environment(\.openRoute, OpenRouteAction { paths[.remember, default: []].append($0) })
            }
            .badge(dueCount)
            Tab("Listen", systemImage: "headphones", value: AppTab.listen) {
                NavigationStack(path: path(.listen)) { ListenView().withRoutes() }
                    .environment(\.openRoute, OpenRouteAction { paths[.listen, default: []].append($0) })
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .environment(\.closePractice, ClosePracticeAction { closePractice($0) })
        .sheet(isPresented: $showOnboarding) {
            OnboardingView { showOnboarding = false }
                .interactiveDismissDisabled()
        }
        .task {
            if !prefs.onboarded { showOnboarding = true }
            maintain()
            #if DEBUG
            await openFromLaunchArguments()
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { maintain() }
        }
        .onChange(of: model.speech.timesFinished) {
            guard let textID = model.speech.currentSegment?.id.split(separator: "#").first.map(String.init) else { return }
            RememberStore(context: context, prefs: prefs, content: model.content).logStep(textID: textID, .listen)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSUbiquitousKeyValueStore.didChangeExternallyNotification)) { _ in
            prefs.reloadFromCloud()
        }
    }

    private func path(_ tab: AppTab) -> Binding<[Route]> {
        Binding(get: { paths[tab] ?? [] }, set: { paths[tab] = $0 })
    }

    private func closePractice(_ textID: String) -> Bool {
        let path = paths[model.selectedTab] ?? []
        let closed = path.closingPractice(textID)
        guard closed != path else { return false }
        paths[model.selectedTab] = closed
        return true
    }

    #if DEBUG
    /// The screenshot UI test opens screens directly (UITestLaunch).
    private func openFromLaunchArguments() async {
        if UITestLaunch.seed {
            let store = RememberStore(context: context, prefs: prefs, content: model.content)
            UITestLaunch.seedRemember(store, model: model)
            UITestLaunch.seedRevisit(store, model: model)
        }
        if let tab = UITestLaunch.tab { model.selectedTab = tab }
        if let route = UITestLaunch.route {
            // Let the selected tab's NavigationStack appear before pushing onto it.
            try? await Task.sleep(for: .milliseconds(500))
            paths[model.selectedTab] = [route]
        }
    }
    #endif

    /// After launch and whenever the app comes back: dedupe what sync brought in, then bring the
    /// local schedule up to date with the review logs.
    private func maintain() {
        let store = RememberStore(context: context, prefs: prefs, content: model.content)
        store.mergePass()
        store.rebuildAll()
    }
}

/// Pushes a route onto the current tab's stack. For lists whose rows hold several links: a List
/// row with more than one NavigationLink pushes all of them on a tap, so such rows use buttons
/// that call this instead.
struct OpenRouteAction {
    let action: @MainActor (Route) -> Void
    @MainActor func callAsFunction(_ route: Route) { action(route) }
}

extension EnvironmentValues {
    @Entry var openRoute = OpenRouteAction { _ in }
}

extension View {
    /// The destinations every tab's NavigationStack can show.
    func withRoutes() -> some View {
        navigationDestination(for: Route.self) { route in
            RouteView(route: route)
        }
    }
}

struct RouteView: View {
    let route: Route

    var body: some View {
        switch route {
        case .page(let id): TextPageView(textID: id)
        case .text(let id): ReaderView(textID: id)
        case .listen(let id): PlayerView(textID: id)
        case .practice(let id): PractiseView(textID: id)
        case .entry(let id): EntryView(lemmaID: id)
        case .verb(let id, let tag): VerbView(lemmaID: id, highlightTag: tag)
        case .verbIndex: VerbIndexView()
        case .grammar(let id): GrammarTopicView(topicID: id)
        case .grammarIndex: GrammarIndexView()
        case .phrase(let id): PhraseFunctionView(functionID: id)
        case .phraseIndex: PhraseIndexView()
        case .settings: SettingsView()
        case .whatsNew: WhatsNewView()
        }
    }
}
