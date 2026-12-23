import SwiftUI
import PackKit

/// The one thing from the library that Today puts forward (HANDOFF.md 3.10), on its collection's color. It opens the
/// text's page, or the collection when it has several texts.
struct NewTextsCard: View {
    let card: TodayCard
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    private var heading: String {
        switch card.reason {
        case .news: "From the news"
        case .new: "New texts"
        case .inSeason: "In season"
        case .unopened: "More to read"
        }
    }

    private var route: Route {
        if card.texts.count == 1 { return .page(card.texts[0].id) }
        // The collection shows at least one of the card's texts.
        let shown = model.shownLevel(among: model.library.entries.filter { $0.pack.id == card.pack.id })
        return .collection(card.pack.id, allLevels: card.texts.at(shown).isEmpty)
    }

    /// How many texts it has, or the level when it is one.
    private var detail: String {
        card.texts.count == 1 ? card.texts[0].level : "\(card.texts.count) texts"
    }

    var body: some View {
        let art = CollectionArt.of(card)
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(heading)
            NavigationLink(value: route) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(target: card.title).font(.display(.title3))
                        if let line = card.line { Text(line).font(.ui(.subheadline)) }
                        Text(detail).font(.ui(.subheadline))
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // The largest text sizes need the room.
                    if !typeSize.isAccessibilitySize { ArtTile(art, size: 98) }
                }
                .foregroundStyle(Theme.inkOnPeach)
                .padding(.leading, 20)
                .padding(.trailing, 8)
                .padding(.vertical, 7)
                .frame(minHeight: 112)
                .background(art.background, in: RoundedRectangle(cornerRadius: 26))
                .contentShape(RoundedRectangle(cornerRadius: 26))
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("today.newTexts")
        }
    }
}
