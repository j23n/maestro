import SwiftUI
import LanguageCore
import PackKit
import PracticeKit

/// A text in a list: why it's there, its title, its first sentence and how long it takes (HANDOFF.md 3.5).
struct TextRow: View {
    let entry: PackText
    /// Why the text is offered, such as "From the news".
    var reason: Text?
    var isRead = false
    /// Whether to say that no native speaker has reviewed the text yet, or that only builds for testing hold it.
    var showsStatus = true
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationLink(value: Route.page(entry.id)) {
            HStack(spacing: 14) {
                // The largest text sizes need the room.
                if !typeSize.isAccessibilitySize { TextArt(entry: entry, size: 64, limit: 1) }
                VStack(alignment: .leading, spacing: 1) {
                    if let reason { reason.font(.ui(.footnote, .semibold)).foregroundStyle(Theme.secondary) }
                    Text(target: entry.text.title).font(.ui(.body, .semibold))
                    Text(target: model.opening(of: entry)).font(.reading(.subheadline)).lineLimit(3)
                    Text(model.detail(of: entry) + status).font(.ui(.footnote)).foregroundStyle(Theme.secondary)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if isRead {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .frame(width: 26, height: 26)
                        .control(.circle, isFilled: true)
                        .accessibilityLabel("Read")
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("cover.\(entry.id)")
    }

    private var status: String {
        guard showsStatus else { return "" }
        return (entry.text.isDraft ? ", draft" : "") + (entry.text.isReleased ? "" : ", unreleased")
    }
}

/// Texts in one column, or in more where the page is wide.
struct TextGrid<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row
    @ScaledMetric(relativeTo: .body) private var minimum: CGFloat = 320

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum), spacing: 28, alignment: .topLeading)], alignment: .leading, spacing: 4) {
            ForEach(items) { row($0) }
        }
    }
}

/// A text on its collection's color, beside others like it.
struct TextCard: View {
    let entry: PackText
    let label: String?
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationLink(value: Route.page(entry.id)) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    TextArt(entry: entry, size: 56)
                    Spacer(minLength: 0)
                    if let label { Tag(text: label, colors: Theme.onArt) }
                }
                Text(target: model.opening(of: entry)).font(.reading(.body))
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 1) {
                    Text(target: entry.text.title).font(.ui(.body, .semibold))
                    Text(model.detail(of: entry)).font(.ui(.footnote))
                }
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(Theme.inkOnPeach)
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(CollectionArt.of(entry.pack.id).background, in: RoundedRectangle(cornerRadius: 24))
            .contentShape(RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("cover.\(entry.id)")
    }
}

/// A page's own search field. Since iOS 27 the system's stays hidden on a search tab, unless it brings up the
/// keyboard over the page.
struct SearchField: View {
    let prompt: String
    @Binding var query: String
    let identifier: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondary).accessibilityHidden(true)
            TextField(prompt, text: $query, prompt: .hint(prompt))
                .textFieldStyle(.plain)
                .submitLabel(.search)
                .accessibilityIdentifier(identifier)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, query.isEmpty ? 14 : 0)
        .frame(minHeight: 44)
        .control()
    }
}

extension TodayPick {
    /// "New, in season until January 6", "From the news", or for a text without an occasion what it is.
    @MainActor var line: Text {
        switch reason {
        case .news: return Text(isNew ? "New, from the news" : "From the news")
        case .inSeason:
            guard let ends else { return Text("In season") }
            let day = ends.formatted(.dateTime.day().month(.wide))
            return Text(isNew ? "New, in season until \(day)" : "In season until \(day)")
        case .new: return Text("New")
        case .refresh: return Text("Practices words you're forgetting")
        case .unopened:
            return (entry.text.speakers ?? []).count > 1 ? Text("A conversation") : Text(target: entry.pack.title)
        }
    }

    /// The same in a word or two, for a card.
    func label(level: Level) -> String? {
        switch reason {
        case .news: return "News"
        case .inSeason: return "In season"
        case .new: return "New"
        case .refresh: return "Refresh"
        case .unopened:
            guard let own = Level(rawValue: entry.level), own != level else { return nil }
            return own > level ? "A bit harder" : "Easier"
        }
    }
}
