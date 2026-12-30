import SwiftData
import SwiftUI
import PracticeKit

/// Today, Texts, Remember and Look up (HANDOFF.md 2.1): tabs on the iPhone; on the iPad and the Mac a sidebar
/// that also lists Settings and the collections.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var hasSidebar: Bool { sizeClass == .regular }
    @State private var isLandscape = false
    #else
    private let hasSidebar = true
    #endif
    @State private var showOnboarding = false
    /// Each tab's navigation stack, kept across the app being quit in the background so a lesson in progress
    /// is still there when the app comes back.
    @State private var paths: [AppTab: [Route]] = [:]
    @SceneStorage("root.paths") private var pathsData = Data()
    /// Watched so the Remember badge follows reviews and new cards.
    @Query private var cards: [Card]
    @Query private var states: [ScheduleState]
    @Query private var drills: [DrillLog]
    @Query private var dismissals: [RevisitDismissal]
    @State private var dueCount = 0
    /// Watched so that a collection loses its New once its texts are opened.
    @Query private var progress: [TextProgress]

    /// Changes when something may have come due or been reviewed.
    private var dueInputs: [AnyHashable] {
        [cards.count, cards.filter(\.isActive).count, states.reduce(states.count) { $0 + $1.logCount }, drills.count,
         dismissals.map(\.at), prefs.newItemsPerDay, model.language]
    }

    private func updateDueCount() {
        dueCount = RememberStore(context: context, prefs: prefs, content: model.content).reviewCount { model.text($0) }.total
    }

    #if os(macOS)
    /// The system's gray for a badge is too pale in the Mac's sidebar. On the highlight, where ink can't be read,
    /// the badge has the color the entry's name gets.
    private var dueBadge: Text? {
        guard dueCount > 0 else { return nil }
        let count = Text("\(dueCount)")
        return model.selectedTab == .remember ? count.foregroundStyle(.primary) : count.foregroundStyle(Theme.ink)
    }
    #else
    private var dueBadge: Int { dueCount }
    #endif

    /// Beside a collection with a new text.
    private func newBadge(_ packID: String) -> Text? {
        guard newCollections.contains(packID) else { return nil }
        #if os(macOS)
        return Text("New").foregroundStyle(model.selectedTab == .collection(packID) ? AnyShapeStyle(.primary) : AnyShapeStyle(Theme.ink))
        #else
        return Text("New")
        #endif
    }

    private var newCollections: Set<String> {
        let new = model.newTexts(opened: Set(progress.map(\.textID)))
        return Set(model.library.entries.filter { new.contains($0.id) }.map(\.pack.id))
    }

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.selectedTab) {
            Tab("Today", systemImage: "sun.max", value: AppTab.today) {
                stack(.today) { TodayView(showsSettings: !hasSidebar) }
            }
            Tab("Texts", systemImage: "book", value: AppTab.texts) {
                stack(.texts) { TextsView() }
            }
            Tab("Remember", systemImage: "rectangle.on.rectangle", value: AppTab.remember) {
                stack(.remember) { RememberView() }
            }
            .badge(dueBadge)
            Tab("Look up", systemImage: "magnifyingglass", value: AppTab.lookUp, role: lookUpRole) {
                LookUpTab(path: path(.lookUp))
            }
            if hasSidebar {
                Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                    stack(.settings) { SettingsView(isTab: true) }
                }
                TabSection {
                    ForEach(model.library.shelves(read: [])) { shelf in
                        Tab(value: AppTab.collection(shelf.id)) {
                            stack(.collection(shelf.id)) { CollectionView(packID: shelf.id) }
                        } label: {
                            Label {
                                Text(target: shelf.pack.title)
                            } icon: {
                                Image("Sidebar/\(CollectionArt.of(shelf.id).image)")
                            }
                        }
                        .badge(newBadge(shelf.id))
                    }
                } header: {
                    // A heading is never on the highlight, and the system's gray for one is too pale on the Mac.
                    Text("Collections").foregroundStyle(Theme.ink)
                }
                .defaultVisibility(.hidden, for: .tabBar)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        #if os(iOS)
        // The iPad starts with the sidebar where it fits beside the page. In portrait it would lie over it.
        .defaultAdaptableTabBarPlacement(isLandscape ? .sidebar : .tabBar)
        // The keyboard makes the page wider than it is high, so what it covers counts as height too.
        .onGeometryChange(for: Bool.self) { page in
            page.size.width > page.size.height + page.safeAreaInsets.top + page.safeAreaInsets.bottom
        } action: { isLandscape = $0 }
        #endif
        #if os(macOS)
        // Keeps the sidebar wide enough for the collections' names with New beside them, which its own minimum cuts off.
        .tabViewSidebarBottomBar { Color.clear.frame(minWidth: 240, maxHeight: 0) }
        // The bar's own background is white, and only as wide as what scrolls under it.
        .toolbarBackground(Theme.background, for: .windowToolbar)
        #endif
        #if os(macOS)
        // The sidebar keeps the system's text color, which is made to be read on its highlight. The highlight has
        // the accent color, so ink text can't be. Each page sets the ink for itself (`pageContainer`).
        .font(.ui(.body))
        #else
        .appType()
        #endif
        .environment(\.closePractice, ClosePracticeAction { closePractice($0) })
        .onChange(of: hasSidebar) { _, shown in
            // A window made narrow loses what only the sidebar lists.
            guard !shown else { return }
            switch model.selectedTab {
            case .collection: model.selectedTab = .texts
            case .settings: model.selectedTab = .today
            default: break
            }
        }
        .onChange(of: model.language) {
            // The other language has its own collections.
            if case .collection = model.selectedTab { model.selectedTab = .texts }
        }
        .sheet(isPresented: $showOnboarding) {
            OnboardingView { showOnboarding = false }
                .appType()
                .interactiveDismissDisabled()
        }
        .task {
            restorePaths()
            if !prefs.onboarded { showOnboarding = true }
            maintain()
            #if DEBUG
            await openFromLaunchArguments()
            #endif
        }
        .onChange(of: paths) { _, new in
            pathsData = (try? JSONEncoder().encode(new)) ?? Data()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            model.talk.refresh()
            maintain()
            updateDueCount()
        }
        .onChange(of: dueInputs, initial: true) { updateDueCount() }
        .onChange(of: model.speech.timesFinished) {
            guard let textID = model.speech.currentSegment?.id.split(separator: "#").first.map(String.init) else { return }
            RememberStore(context: context, prefs: prefs, content: model.content).logStep(textID: textID, .listen)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSUbiquitousKeyValueStore.didChangeExternallyNotification)) { _ in
            prefs.reloadFromCloud()
        }
    }

    /// Look up is apart from the other tabs. Since iOS 27 a search tab is only with the system's search field,
    /// which this page doesn't use, so there it's the prominent tab instead. The Mac's sidebar would list a search tab
    /// last, after Settings.
    private var lookUpRole: TabRole? {
        #if os(macOS)
        return nil
        #else
        #if compiler(>=6.4)
        if #available(iOS 27, *), sizeClass == .compact { return .prominent }
        #endif
        return .search
        #endif
    }

    /// A tab's pages, over its first one.
    private func stack(_ tab: AppTab, @ViewBuilder root: () -> some View) -> some View {
        NavigationStack(path: path(tab)) {
            root().withRoutes(switchStep: SwitchStepAction { paths[tab] = (paths[tab] ?? []).switching(to: $0) })
        }
        .environment(\.openRoute, OpenRouteAction { paths[tab, default: []].append($0) })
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
        #if os(macOS)
        if UITestLaunch.dark { NSApp.appearance = NSAppearance(named: .darkAqua) }
        #endif
        let store = RememberStore(context: context, prefs: prefs, content: model.content)
        if UITestLaunch.seed { UITestLaunch.seedRemember(store, model: model) }
        if UITestLaunch.seedPractice { UITestLaunch.seedRevisit(store, model: model) }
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

    /// Brings back where the learner was, from the last time the app ran.
    private func restorePaths() {
        guard paths.isEmpty, !pathsData.isEmpty,
              let restored = try? JSONDecoder().decode([AppTab: [Route]].self, from: pathsData) else { return }
        paths = restored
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
    /// The destinations every tab's NavigationStack can show. The switch between a text's steps is given to each
    /// page here: on the Mac a pushed page doesn't get what is set on its stack.
    func withRoutes(switchStep: SwitchStepAction? = nil) -> some View {
        pageContainer()
            .environment(\.switchStep, switchStep)
            .navigationDestination(for: Route.self) { route in
                RouteView(route: route).pageContainer().environment(\.switchStep, switchStep)
            }
    }

    /// The page's color under the whole stack: where a page is beside another column, such as help, its own
    /// background stops below the bar. On the Mac, the type and ink, which the sidebar doesn't share.
    private func pageContainer() -> some View {
        #if os(iOS)
        containerBackground(Theme.background, for: .navigation)
        #else
        appType()
        #endif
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
        case .talk(let id): TalkView(textID: id)
        case .collection(let id, let allLevels): CollectionView(packID: id, allLevels: allLevels)
        case .feature(let id): FeatureView(id: id)
        case .entry(let id): EntryView(lemmaID: id)
        case .verb(let id, let tag): VerbView(lemmaID: id, highlightTag: tag)
        case .verbIndex: VerbIndexView()
        case .grammar(let id): GrammarTopicView(topicID: id)
        case .grammarIndex: GrammarIndexView()
        case .phrase(let id): PhraseFunctionView(functionID: id)
        case .phraseIndex: PhraseIndexView()
        case .references(let id): TextReferencesView(textID: id)
        case .cards(let kind): CardListView(kind: kind)
        case .settings: SettingsView()
        case .whatsNew: WhatsNewView()
        }
    }
}
