import SwiftUI
import PracticeKit
import PackKit

/// A tab's title, drawn by the page itself.
struct PageTitle: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title).font(.display(.largeTitle)).accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// For a tab's first page, which draws its own title: the bar would only repeat it. Pages pushed on it
    /// still name it on their Back button.
    func ownTitle(_ title: Text) -> some View {
        navigationTitle(title)
            #if os(iOS)
            .toolbarVisibility(.hidden, for: .navigationBar)
            #endif
    }
}

/// At the end of a row that opens a page.
struct RowChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.secondary)
            .accessibilityHidden(true)
    }
}

/// The picture of the collection a sentence comes from, beside it.
struct SourceTile: View {
    let textID: String
    @Environment(AppModel.self) private var model

    var body: some View { ArtTile(.of(model.library.entry(for: textID)?.pack.id), size: 28) }
}

extension AppModel {
    /// The text's first sentence, which introduces it on Today.
    func opening(of entry: PackText) -> String {
        entry.text.opening ?? text(entry.id)?.sentences.first?.text ?? entry.text.title
    }

    /// About how long it takes to read a text and practise it.
    func minutes(for entry: PackText) -> Int {
        if let known = minutesCache[entry.id] { return known }
        let reading = StepTime.reading(words: entry.text.words)
        guard let text = text(entry.id) else { return reading }
        let sections = PracticeBuilder.sections(for: text, introduces: introduces(entry.id))
        let minutes = sections.isEmpty ? reading : reading + StepTime.practising(sections, questions: text.questions.count)
        minutesCache[entry.id] = minutes
        return minutes
    }

    /// "A2, about 6 minutes".
    func detail(of entry: PackText) -> String { "\(entry.level), \(StepTime.phrase(minutes(for: entry)))" }
}

/// A scrolling page with a bar of buttons under it. On the Mac, a scroll bar that always shows takes room from the
/// page but not from the bar. The page is laid out in its full width all the same, so it stays in line with the
/// buttons and doesn't move when it grows too long for the window. The scroll bar only covers the page's margin.
struct PageScroll<Content: View>: View {
    @ViewBuilder let content: Content
    #if os(macOS)
    @State private var width: CGFloat?
    #endif

    var body: some View {
        #if os(macOS)
        ScrollView {
            content
                .frame(width: width)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        #else
        ScrollView { content }
        #endif
    }
}
