import SwiftData
import SwiftUI
import LanguageCore
import SRSKit
import PackKit
import PracticeKit

/// The Remember tab (HANDOFF.md 3.4). Before the review it says how many cards are due and shows none of them;
/// after it, the cards just reviewed. The learner's cards are listed by kind.
struct RememberView: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \Card.createdAt, order: .reverse) private var allCards: [Card]
    /// Watched so the page follows the review.
    @Query private var states: [ScheduleState]
    @Query(sort: \ReviewLog.reviewedAt, order: .reverse) private var logs: [ReviewLog]
    @State private var reviewing = false
    /// Drawn again when the app comes back, since cards come due meanwhile.
    @State private var now = Date.now

    var body: some View {
        let cards = allCards.kept(in: model.language)
        let stateByKey = Dictionary(states.map { ($0.itemKey, $0) }, uniquingKeysWith: { a, _ in a })
        let queue = RememberStore(context: context, prefs: prefs, content: model.content).queue(now: max(now, logs.first?.reviewedAt ?? now))
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                PageTitle("Remember")
                if cards.isEmpty {
                    EmptyState(title: "Nothing kept yet",
                               message: "Tap a word while reading and choose Remember to add it here.",
                               systemImage: "rectangle.stack.badge.plus")
                } else {
                    if queue.isEmpty {
                        done(cards, stateByKey: stateByKey)
                    } else {
                        due(queue, stateByKey: stateByKey)
                    }
                    kinds(cards)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("remember")
        .background(Theme.background)
        .ownTitle(Text("Remember"))
        .onAppear { now = .now }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { now = .now }
        }
        .reviewSheet(isPresented: $reviewing)
        #if DEBUG
        .task { if UITestLaunch.review { reviewing = true } }
        #endif
    }

    // MARK: Before the review

    private func due(_ queue: [Card], stateByKey: [String: ScheduleState]) -> some View {
        let new = queue.filter { (stateByKey[$0.itemKey]?.reps ?? 0) == 0 }.count
        let counts = [queue.count > new ? "\(queue.count - new) to review" : nil, new > 0 ? "\(new) new" : nil]
            .compactMap { $0 }.joined(separator: ", ")
        return VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(queue.count) due")
                        .font(.display(size: 46, relativeTo: .largeTitle))
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                    Text("\(counts). \(StepTime.phrase(StepTime.reviewing(cards: queue.count)).capitalizedFirst).")
                        .foregroundStyle(Theme.secondary)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                MaestroMark(width: 112)
            }
            Button("Review") { reviewing = true }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("remember.review")
        }
        .padding(20)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 28))
    }

    // MARK: After the review

    @ViewBuilder private func done(_ cards: [Card], stateByKey: [String: ScheduleState]) -> some View {
        let reviewed = reviewedToday(cards)
        VStack(alignment: .leading, spacing: 6) {
            Text(reviewed.isEmpty ? "Nothing due" : "Done for today").font(.display(.title2))
            if let next = nextCards(cards, stateByKey: stateByKey) {
                Text("Next cards \(next)").foregroundStyle(Theme.secondary)
            }
        }
        if !reviewed.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle("Reviewed today")
                VStack(spacing: 0) {
                    ForEach(reviewed) { card in
                        CardRow(card: card, showsAnswer: true, when: stateByKey[card.itemKey].map { ReviewQueue.day(of: $0.due) })
                    }
                }
            }
        }
    }

    /// The cards reviewed today, the latest first.
    private func reviewedToday(_ cards: [Card]) -> [Card] {
        let byKey = Dictionary(cards.map { ($0.itemKey, $0) }, uniquingKeysWith: { a, _ in a })
        var seen = Set<String>()
        return logs.prefix { Calendar.current.isDateInToday($0.reviewedAt) }
            .filter { seen.insert($0.itemKey).inserted }
            .compactMap { byKey[$0.itemKey] }
    }

    /// When a card is next due: new ones over the daily limit wait for tomorrow.
    private func nextCards(_ cards: [Card], stateByKey: [String: ScheduleState]) -> String? {
        let dates = cards.map { card -> Date in
            if let state = stateByKey[card.itemKey], state.reps > 0 { return state.due }
            return Calendar.current.startOfDay(for: now).addingTimeInterval(36 * 60 * 60)
        }
        return dates.min().map { ReviewQueue.day(of: $0, now: now) }
    }

    // MARK: The learner's cards

    private func kinds(_ cards: [Card]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Your cards")
            VStack(spacing: 0) {
                ForEach(ItemKind.allCases, id: \.self) { kind in
                    NavigationLink(value: Route.cards(kind)) {
                        HStack(spacing: 12) {
                            Text(kind.plural).font(.ui(.headline, .semibold)).foregroundStyle(Theme.ink)
                            Spacer(minLength: 0)
                            Text("\(cards.filter { $0.kind == kind.rawValue }.count)").monospacedDigit().foregroundStyle(Theme.secondary)
                            RowChevron()
                        }
                        .frame(minHeight: 56)
                        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("remember.cards.\(kind.rawValue)")
                }
            }
        }
    }
}

/// The learner's cards of one kind, each with its meaning hidden until it is tapped.
struct CardListView: View {
    let kind: ItemKind

    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context
    @Query(sort: \Card.createdAt, order: .reverse) private var allCards: [Card]
    @Query private var states: [ScheduleState]
    @State private var open: Set<String> = []

    private var store: RememberStore { RememberStore(context: context, prefs: prefs, content: model.content) }

    var body: some View {
        let cards = allCards.kept(in: model.language).filter { $0.kind == kind.rawValue }
        let stateByKey = Dictionary(states.map { ($0.itemKey, $0) }, uniquingKeysWith: { a, _ in a })
        let due = dueToday(stateByKey)
        let hidden = cards.filter { due.contains($0.itemKey) }.count
        List {
            Text(intro(hidden: hidden, isEmpty: cards.isEmpty))
                .font(.ui(.subheadline))
                .foregroundStyle(Theme.secondary)
                .listRowSeparator(.hidden)
            ForEach(cards.filter { !due.contains($0.itemKey) }) { card in
                row(card, state: stateByKey[card.itemKey])
            }
        }
        .plainPage()
        .navigationTitle(kind.plural)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
    }

    /// The cards in today's review, and those that come back later today.
    private func dueToday(_ stateByKey: [String: ScheduleState]) -> Set<String> {
        let calendar = Calendar.current
        let later = stateByKey.values.filter {
            $0.reps > 0 && ($0.due < .now || calendar.isDateInToday($0.due))
        }
        return Set(store.queue().map(\.itemKey)).union(later.map(\.itemKey))
    }

    private func intro(hidden: Int, isEmpty: Bool) -> String {
        if isEmpty { return "Nothing kept yet. Choose Remember on a word's help to add it here." }
        let tap = "Tap a card to see its meaning."
        switch hidden {
        case 0: return tap
        case 1: return "\(tap) The one due today stays hidden until you review it."
        default: return "\(tap) The \(hidden) due today stay hidden until you review them."
        }
    }

    private func row(_ card: Card, state: ScheduleState?) -> some View {
        let isOpen = open.contains(card.itemKey)
        return Button {
            withAnimation { open.formSymmetricDifference([card.itemKey]) }
        } label: {
            CardRow(card: card, showsAnswer: isOpen, when: state.flatMap { $0.reps > 0 ? ReviewQueue.day(of: $0.due) : nil } ?? "new",
                    hasLine: false)
        }
        .buttonStyle(.plain)
        .accessibilityHint(isOpen ? "Hides its meaning" : "Shows its meaning")
        .swipeActions { deleteButton(card) }
        .contextMenu { deleteButton(card) }
    }

    private func deleteButton(_ card: Card) -> some View {
        Button(role: .destructive) {
            store.delete(card)
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }
}

/// A card as the sentence it came from with its item in bold, its answer when asked for, and when it comes back.
private struct CardRow: View {
    let card: Card
    let showsAnswer: Bool
    let when: String?
    var hasLine = true
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            SourceTile(textID: card.sourceTextID).padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(CardText.sentence(card, model: model))
                    .font(.reading(.title3))
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    if showsAnswer, let answer = CardText.answer(card, model: model) {
                        Text(answer).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    if let when { Text(when).foregroundStyle(Theme.secondary).layoutPriority(1) }
                }
                .font(.ui(.subheadline))
                .foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, hasLine ? 14 : 6)
        .overlay(alignment: .top) { if hasLine { Rectangle().fill(Theme.hairline).frame(height: 1) } }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

extension ItemKind {
    /// What the list of the learner's cards of this kind is called.
    var plural: String {
        switch self {
        case .word: "Words"
        case .verbForm: "Verb forms"
        case .grammar: "Grammar"
        }
    }
}

extension [Card] {
    /// The language's cards the learner has, each item once (HANDOFF.md 5.3).
    func kept(in language: Language) -> [Card] {
        var seen = Set<String>()
        return filter { $0.isActive && Language.of(itemKey: $0.itemKey) == language && seen.insert($0.itemKey).inserted }
    }
}

/// How a card's item reads, from the content DB when it knows the IDs, else from the snapshot.
@MainActor enum CardText {
    static func title(_ card: Card, model: AppModel) -> String {
        switch ItemKind(rawValue: card.kind) ?? .word {
        case .word: model.content?.lemma(card.lemmaID)?.headword ?? LemmaID.headword(of: card.lemmaID)
        case .verbForm: card.surface
        case .grammar: model.grammarTitle(card.grammarID)
        }
    }

    /// What the card asks for: a word's meaning, a form's verb, tense and person, or a grammar point's name.
    static func answer(_ card: Card, model: AppModel) -> String? {
        switch ItemKind(rawValue: card.kind) ?? .word {
        case .word:
            return model.content?.sense(card.senseID)?.gloss ?? model.content?.lemma(card.lemmaID)?.firstGloss
        case .verbForm:
            guard let tag = FormTag(card.formTag) else { return nil }
            let language = Language.of(id: card.lemmaID) ?? .it
            return [LemmaID.headword(of: card.lemmaID), tag.tenseLabel(in: language), tag.person?.pronoun(in: language)]
                .compactMap { $0 }.joined(separator: ", ")
        case .grammar:
            return model.grammarTitle(card.grammarID)
        }
    }

    /// The sentence the card came from, its item in bold, or marked for a review. A card without a sentence shows
    /// its item.
    static func sentence(_ card: Card, isMarked: Bool = false, model: AppModel) -> AttributedString {
        guard !card.sentenceText.isEmpty else {
            let title = title(card, model: model)
            return card.kind == ItemKind.grammar.rawValue ? AttributedString(title) : AttributedString(target: title)
        }
        var a = AttributedString(target: card.sentenceText)
        for r in UTF16Range.list(from: card.highlightRanges) {
            if let range = Range(NSRange(location: r.start, length: r.length), in: a) {
                if isMarked { a.highlight(range) } else { a[range].inlinePresentationIntent = .stronglyEmphasized }
            }
        }
        return a
    }
}
