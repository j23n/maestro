import SwiftUI
import PracticeKit

/// Looking up a grammar rule during Practise (HANDOFF.md 3.9): the drill's rule over the drill, with the list of
/// every rule behind it. The drill stays as it was, and looking something up isn't counted as help.
struct LookUpGrammarAction {
    let action: @MainActor (String?) -> Void
    /// Opens a topic, or with nil the list of them.
    @MainActor func callAsFunction(_ topic: String?) { action(topic) }
}

extension EnvironmentValues {
    @Entry var lookUpGrammar = LookUpGrammarAction { _ in }
    /// Whether a reference page links to the learner's texts. Not in Practise's sheets, where a text would lead
    /// to another Practise inside this one.
    @Entry var linksToTexts = true
}

extension View {
    /// Lets the page's `GrammarButton`s and drills open the grammar rules in a sheet.
    func grammarLookup() -> some View { modifier(GrammarLookup()) }
}

private struct GrammarLookup: ViewModifier {
    @State private var opened: Opened?

    private struct Opened: Identifiable {
        let id = UUID()
        let topic: String?
    }

    func body(content: Content) -> some View {
        content
            .environment(\.lookUpGrammar, LookUpGrammarAction { opened = Opened(topic: $0) })
            .sheet(item: $opened) { GrammarSheet(topic: $0.topic).appType() }
    }
}

/// The book in the header of Practise and beside a drill in Remember's review.
struct GrammarButton: View {
    /// The rule the learner most likely needs; nil opens the list.
    let topic: String?
    @Environment(\.lookUpGrammar) private var lookUpGrammar

    var body: some View {
        Button { lookUpGrammar(topic) } label: {
            Image(systemName: "text.book.closed").font(.body.weight(.semibold)).frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Look up grammar")
        .accessibilityLabel("Look up grammar")
        .accessibilityIdentifier("practice.grammar")
    }
}

/// The grammar pages in a sheet. It has a bar of its own, since a Mac sheet has none for Back.
private struct GrammarSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Route]

    init(topic: String?) {
        _path = State(initialValue: topic.map { [.grammar($0)] } ?? [])
    }

    var body: some View {
        VStack(spacing: 0) {
            bar
            NavigationStack(path: $path) {
                page(.grammarIndex).navigationDestination(for: Route.self) { page($0) }
            }
        }
        .background(Theme.background)
        #if os(macOS)
        .frame(minWidth: 560, idealWidth: 680, minHeight: 520, idealHeight: 680)
        #else
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.background)
        #endif
    }

    private var bar: some View {
        HStack {
            if path.isEmpty {
                Text("Grammar").font(.display(.title3)).accessibilityAddTraits(.isHeader)
            } else {
                Button { path.removeLast() } label: {
                    Label(path.count == 1 ? "All grammar" : "Back", systemImage: "chevron.left")
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("grammarSheet.back")
            }
            Spacer()
            Button { dismiss() } label: {
                Text("Done").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .keyboardShortcut(.cancelAction)
            .accessibilityIdentifier("grammarSheet.done")
        }
        .buttonStyle(.plain)
        .font(.ui(.body, .semibold))
        .padding(.horizontal, 20)
        .padding(.top, 10)
    }

    /// Each page gets Practise's text sizes itself: on the Mac a pushed page doesn't get what is set on its stack.
    private func page(_ route: Route) -> some View {
        RouteView(route: route)
            .practiceFonts()
            .environment(\.linksToTexts, false)
            .navigationBarBackButtonHidden()
            #if os(iOS)
            .containerBackground(Theme.background, for: .navigation)
            .toolbarVisibility(.hidden, for: .navigationBar)
            #else
            // The page has its title, and the sheet's own bar would repeat it.
            .toolbar(removing: .title)
            #endif
    }
}
