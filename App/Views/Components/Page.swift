import SwiftUI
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
    func ownTitle(_ title: String) -> some View {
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
}
