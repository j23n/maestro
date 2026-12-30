import SwiftData
import SwiftUI
import LanguageCore

/// One keepable item with its Remember / Added toggle (HANDOFF.md 3.1).
struct RememberRow: View {
    let item: RememberItem
    let title: String
    let detail: String?

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.kind.label).font(.ui(.footnote)).foregroundStyle(Theme.secondary)
                Group {
                    if item.kind == .grammar || item.kind == .phrase { Text(title).font(.ui(.body, .semibold)) } else { Text(target: title).font(.reading(.body, .semibold)) }
                }
                if let detail {
                    Text(detail).font(.ui(.footnote)).foregroundStyle(Theme.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            RememberButton(item: item, title: title)
        }
    }
}

/// The Remember / Added toggle: a peach capsule that turns to an outline with a check once the item is kept.
struct RememberButton: View {
    let item: RememberItem
    let title: String
    /// The screen's main action, such as "Remember this form": larger than the button in a row.
    let action: String?

    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context
    @Query private var matching: [Card]

    init(item: RememberItem, title: String, action: String? = nil) {
        self.item = item
        self.title = title
        self.action = action
        let key = item.key
        _matching = Query(filter: #Predicate<Card> { $0.itemKey == key })
    }

    private var isAdded: Bool { matching.contains { $0.isActive } }

    var body: some View {
        Button {
            RememberStore(context: context, prefs: prefs, content: model.content).toggle(item)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isAdded ? "checkmark" : "plus").font(.caption.weight(.bold))
                Text(isAdded ? "Added" : action ?? "Remember")
            }
            .font(.ui(.subheadline, .semibold))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, action == nil ? 12 : 18)
            .frame(minHeight: action == nil ? 36 : 44)
            .control(isFilled: !isAdded)
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .frame(minHeight: 44)
        .accessibilityLabel(isAdded ? "Added to Remember. Remove \(title)" : "Remember \(title)")
    }
}

extension RememberItem {
    /// Title and detail for a Remember row.
    @MainActor func rowText(model: AppModel) -> (title: String, detail: String?) {
        switch kind {
        case .word:
            let gloss = model.content?.sense(senseID)?.gloss ?? model.content?.lemma(lemmaID)?.firstGloss
            return (LemmaID.headword(of: lemmaID), gloss)
        case .verbForm:
            let tag = FormTag(formTag)
            let language = Language.of(id: lemmaID) ?? .it
            let detail = tag.map { t in
                [t.shortTenseLabel(in: language), t.person?.pronoun(in: language)].compactMap { $0 }.joined(separator: ", ")
            }
            return (surface, detail)
        case .grammar:
            return (model.grammarTitle(grammarID), model.grammarTopic(grammarID)?.summary)
        case .phrase:
            let name = model.phraseFunction(phraseFunctionID)?.name ?? phraseFunctionID
            return (name, surface)
        }
    }
}
