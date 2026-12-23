import SwiftData
import SwiftUI
import PracticeKit

/// The Look up tab (HANDOFF.md 3.3): one search, with the reference pages under it. On the iPhone its links
/// push; on the iPad and the Mac the page stays in a column beside what it opened, which starts as what the text
/// being read uses.
struct LookUpTab: View {
    @Binding var path: [Route]
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context
    /// Watched so the page follows reading.
    @Query private var progress: [TextProgress]
    @Query private var steps: [StepLog]
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var twoColumns: Bool { sizeClass == .regular }
    @Environment(\.tabBarPlacement) private var tabBar
    private var tabsOnTop: Bool { tabBar == .topBar }
    #else
    private let twoColumns = true
    #endif

    private static let recentLimit = 3

    private var recent: [RecentText] {
        _ = (progress.map(\.updatedAt), steps.count)
        return RememberStore(context: context, prefs: prefs, content: model.content)
            .recentTexts(limit: Self.recentLimit) { model.library.entry(for: $0) != nil }
    }

    /// The detail column's page until the learner picks one: what the text being read uses.
    private func home(_ recent: [RecentText]) -> [Route] { recent.prefix(1).map { .references($0.id) } }

    var body: some View {
        let recent = self.recent
        if twoColumns {
            let shown = path.isEmpty ? home(recent) : path
            let first = shown.first
            HStack(spacing: 0) {
                LookUpView(recent: recent, inColumn: true, selected: first)
                    .frame(width: 340)
                    .appType()
                    .environment(\.openRoute, OpenRouteAction { path = [$0] })
                Divider()
                VStack(spacing: 0) {
                    #if os(iOS)
                    // A stack puts its bar's buttons at its top edge, which with the tabs at the top is their row. That
                    // works for a stack as wide as the window, but this one's Back would be under the tabs, so it
                    // starts below them. With the sidebar open the row is free, and one point is enough to keep the
                    // page's title out of it.
                    Color.clear.frame(height: tabsOnTop ? 44 : 1)
                    #endif
                    NavigationStack(path: pushed) {
                        detail(first).withRoutes(switchStep: switchStep)
                    }
                }
                .environment(\.openRoute, OpenRouteAction { path = shown + [$0] })
            }
            .background(Theme.background)
        } else {
            NavigationStack(path: $path) { LookUpView(recent: recent).withRoutes(switchStep: switchStep) }
                .environment(\.openRoute, OpenRouteAction { path.append($0) })
        }
    }

    /// The column's choice is the stack's root, so Back never leaves an empty page.
    @ViewBuilder private func detail(_ first: Route?) -> some View {
        if let first {
            RouteView(route: first).id(first)
        } else {
            EmptyState(title: "Nothing open", message: "Look up a word, or pick something to browse.",
                       systemImage: "magnifyingglass")
                #if os(macOS)
                // The window's title, which is the app's name without one.
                .navigationTitle("Look up")
                #endif
        }
    }

    private var switchStep: SwitchStepAction { SwitchStepAction { path = path.switching(to: $0) } }

    /// What is pushed on the detail column's root. Setting it works out the root again: the one from the last drawing
    /// may be gone, and the pushed page would take its place. Back at the text being read, the column follows
    /// reading again.
    private var pushed: Binding<[Route]> {
        Binding(get: { Array(path.dropFirst()) }, set: {
            let start = home(recent)
            let next = Array((path.isEmpty ? start : path).prefix(1)) + $0
            path = next == start ? [] : next
        })
    }
}
