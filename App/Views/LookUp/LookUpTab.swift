import SwiftUI

/// The Look up tab (HANDOFF.md 3.3): one search, with the reference pages under it. On the iPhone its links
/// push; on the iPad and the Mac the page stays in a column beside what it opened.
struct LookUpTab: View {
    @Binding var path: [Route]
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var twoColumns: Bool { sizeClass == .regular }
    #else
    private let twoColumns = true
    #endif

    var body: some View {
        if twoColumns {
            HStack(spacing: 0) {
                LookUpView(inColumn: true, selected: path.first)
                    .frame(width: 340)
                    .environment(\.openRoute, OpenRouteAction { path = [$0] })
                Divider()
                NavigationStack(path: pushed) {
                    detail.withRoutes()
                }
                .environment(\.openRoute, OpenRouteAction { path.append($0) })
                .environment(\.switchStep, SwitchStepAction { path = path.switching(to: $0) })
            }
        } else {
            NavigationStack(path: $path) { LookUpView().withRoutes() }
                .environment(\.openRoute, OpenRouteAction { path.append($0) })
                .environment(\.switchStep, SwitchStepAction { path = path.switching(to: $0) })
        }
    }

    /// The column's choice is the stack's root, so Back never leaves an empty page.
    @ViewBuilder private var detail: some View {
        if let first = path.first {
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

    private var pushed: Binding<[Route]> {
        Binding(get: { Array(path.dropFirst()) }, set: { path = path.prefix(1) + $0 })
    }
}
