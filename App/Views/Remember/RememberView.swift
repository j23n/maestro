import SwiftData
import SwiftUI
import LanguageCore
import SRSKit
import PackKit
import PracticeKit

/// The Remember tab (HANDOFF.md 3.4). Before the review it says how much is due, and lists what practice showed the
/// learner needs, without the answers; after it, what was just reviewed. The learner's cards are listed by kind.
struct RememberView: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \Card.createdAt, order: .reverse) private var allCards: [Card]
    /// Watched so the page follows the review, practice and "Got it".
    @Query private var states: [ScheduleState]
    @Query(sort: \ReviewLog.reviewedAt, order: .reverse) private var logs: [ReviewLog]
    @Query private var drillLogs: [DrillLog]
    @Query private var dismissals: [RevisitDismissal]
    @State private var reviewing = false
    @State private var showsAllPractice = false
    /// Drawn again when the app comes back, since cards come due meanwhile.
    @State private var now = Date.now

    private static let practiceLimit = 4

    private var store: RememberStore { RememberStore(context: context, prefs: prefs, content: model.content) }

    var body: some View {
        let cards = allCards.kept(in: model.language)
        let stateByKey = Dictionary(states.map { ($0.itemKey, $0) }, uniquingKeysWith: { a, _ in a })
        let time = max(now, logs.first?.reviewedAt ?? now)
        let queue = store.queue(now: time)
        let practice = practiceItems
        let count = ReviewCount(cards: queue.count, practice: practice.filter { $0.isDue(now: time) }.count)
        let reviewed = count.total == 0 ? reviewedToday(cards, stateByKey: stateByKey) : []
        // What was just reviewed is listed there.
        let open = practice.filter { item in !reviewed.contains { $0.id == Reviewed.practiceID(item.id) } }
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                PageTitle("Remember")
                if cards.isEmpty && practice.isEmpty && reviewed.isEmpty {
                    EmptyState(title: "Nothing kept yet",
                               message: "Tap a word while reading and choose Remember to add it here. What you need help with in practice comes here by itself.",
                               systemImage: "rectangle.stack.badge.plus")
                } else {
                    if count.total == 0 {
                        done(reviewed, next: nextReview(cards, stateByKey: stateByKey, practice: practice))
                    } else {
                        due(count)
                    }
                    if !open.isEmpty { fromPractice(open) }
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

    private func due(_ count: ReviewCount) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(count.total) due")
                        .font(.display(size: 46, relativeTo: .largeTitle))
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                    Text("\(count.phrase). \(StepTime.phrase(count.minutes).capitalizedFirst).")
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

    // MARK: From practice

    private var practiceItems: [RevisitItem] {
        _ = (drillLogs.count, dismissals.map(\.at))
        return store.revisitItems(language: model.language) { model.text($0) }
    }

    /// What practice showed the learner needs, each leading to the page that explains it.
    private func fromPractice(_ items: [RevisitItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                SectionTitle("From practice")
                Text("What you needed help with. It leaves once you get it right.")
                    .font(.ui(.subheadline))
                    .foregroundStyle(Theme.secondary)
            }
            VStack(spacing: 0) {
                ForEach(showsAllPractice ? items : Array(items.prefix(Self.practiceLimit))) { item in
                    NavigationLink(value: item.route) { PracticeRow(item: item) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens its page")
                        .accessibilityIdentifier("remember.practice")
                }
            }
            if items.count > Self.practiceLimit && !showsAllPractice {
                Button("All \(items.count) from practice") { showsAllPractice = true }
                    .buttonStyle(.plain)
                    .font(.ui(.subheadline, .semibold))
                    .frame(minHeight: 44)
            }
        }
    }

    // MARK: After the review

    /// A card or an item from practice reviewed today.
    private enum Reviewed: Identifiable {
        case card(Card, at: Date, when: String?)
        case practice(ReviewedItem)

        var id: String {
            switch self {
            case .card(let card, _, _): card.itemKey
            case .practice(let item): Self.practiceID(item.id)
            }
        }

        /// Apart from the card on the same grammar topic.
        static func practiceID(_ id: String) -> String { "practice|\(id)" }

        var at: Date {
            switch self {
            case .card(_, let at, _): at
            case .practice(let item): item.at
            }
        }
    }

    @ViewBuilder private func done(_ reviewed: [Reviewed], next: NextReview?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(reviewed.isEmpty ? "Nothing due" : "Done for today").font(.display(.title2))
            if let next {
                Text("Next: \(next.count.phrase) \(ReviewQueue.day(of: next.day, now: now))").foregroundStyle(Theme.secondary)
            }
        }
        if !reviewed.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle("Reviewed today")
                VStack(spacing: 0) {
                    ForEach(reviewed) { entry in
                        switch entry {
                        case .card(let card, _, let when): CardRow(card: card, showsAnswer: true, when: when)
                        case .practice(let item): ReviewedPracticeRow(reviewed: item)
                        }
                    }
                }
            }
        }
    }

    /// What was reviewed today, the latest first.
    private func reviewedToday(_ cards: [Card], stateByKey: [String: ScheduleState]) -> [Reviewed] {
        let byKey = Dictionary(cards.map { ($0.itemKey, $0) }, uniquingKeysWith: { a, _ in a })
        var seen = Set<String>()
        let done = logs.prefix { Calendar.current.isDateInToday($0.reviewedAt) }
            .filter { seen.insert($0.itemKey).inserted }
            .compactMap { log in
                byKey[log.itemKey].map {
                    Reviewed.card($0, at: log.reviewedAt, when: stateByKey[log.itemKey].map { ReviewQueue.day(of: $0.due) })
                }
            }
        let practice = store.reviewedPractice(now: now) { model.text($0) }.map(Reviewed.practice)
        return (done + practice).sorted { $0.at > $1.at }
    }

    private func nextReview(_ cards: [Card], stateByKey: [String: ScheduleState], practice: [RevisitItem]) -> NextReview? {
        let scheduled = cards.compactMap { card in
            stateByKey[card.itemKey].flatMap { $0.reps > 0 ? $0.due : nil }
        }
        return NextReview(cards: scheduled, waiting: cards.count - scheduled.count, newLimit: prefs.newItemsPerDay,
                          practice: practice.filter { $0.drill.format != nil }.count, now: now)
    }

    // MARK: The learner's cards

    private func kinds(_ cards: [Card]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Your cards")
            if cards.isEmpty {
                Text("Tap a word while reading and choose Remember to add it here.").foregroundStyle(Theme.secondary)
            } else {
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
        PlainList {
            Text(intro(hidden: hidden, isEmpty: cards.isEmpty))
                .font(.ui(.subheadline))
                .foregroundStyle(Theme.secondary)
                .listRowSeparator(.hidden)
            ForEach(cards.filter { !due.contains($0.itemKey) }) { card in
                row(card, state: stateByKey[card.itemKey])
            }
        }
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
                    if showsAnswer {
                        if let answer = CardText.answer(card, model: model) {
                            Text(answer).multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                    }
                    if let when { Text(when).foregroundStyle(Theme.secondary).layoutPriority(1) }
                }
                .font(.ui(.subheadline))
                .foregroundStyle(Theme.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, hasLine ? 14 : 6)
        .overlay(alignment: .top) { if hasLine { Rectangle().fill(Theme.hairline).frame(height: 1) } }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// An item from practice as its drill's question, with the page it leads to.
private struct PracticeRow: View {
    let item: RevisitItem
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 14) {
            SourceTile(textID: item.textID)
            VStack(alignment: .leading, spacing: 4) {
                cue
                    .font(.reading(.title3))
                    .foregroundStyle(Theme.ink)
                line
                    .font(.ui(.subheadline))
                    .foregroundStyle(Theme.secondary)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            RowChevron()
        }
        .padding(.vertical, 14)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// The page's name, or the drill's question when the name would answer it, and why it's listed.
    private var line: Text {
        let title = item.title(in: model)
        func name(_ text: Text) -> Text { text.fontWeight(.semibold).foregroundStyle(Theme.ink) }
        if item.isAnswer(String(title.characters)) {
            return Text("\(name(Text(item.drill.prompt))) \(item.reason().capitalizedFirst)")
        }
        return Text("\(name(Text(title))), \(item.reason())")
    }

    private var cue: Text {
        switch item.cue {
        case .gap(let before, let after):
            PracticeText.sentence(before: before, filled: nil, after: after)
        case .sentence(let marked):
            Text(PracticeText.highlighted(item.example.sentence.text, ranges: marked.map { [$0] } ?? []))
        case .line(let block):
            Text(target: block.speaker.map { "\($0): \(block.text)" } ?? block.text)
        case .english(let line):
            Text(line)
        }
    }
}

/// An item from practice after its review: the sentence with its answer, and whether it left the list.
private struct ReviewedPracticeRow: View {
    let reviewed: ReviewedItem
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            SourceTile(textID: reviewed.item.textID).padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(reviewed.item.example.attributed)
                    .font(.reading(.title3))
                    .foregroundStyle(Theme.ink)
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(Text(reviewed.item.title(in: model))), from practice")
                    Spacer(minLength: 0)
                    Group {
                        if reviewed.gotIt { Label("got it", systemImage: "checkmark") } else { Text("tomorrow") }
                    }
                    .layoutPriority(1)
                }
                .font(.ui(.subheadline))
                .foregroundStyle(Theme.secondary)
            }
            .multilineTextAlignment(.leading)
        }
        .padding(.vertical, 14)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("remember.reviewedPractice")
    }
}

extension ItemKind {
    /// What the list of the learner's cards of this kind is called.
    var plural: String {
        switch self {
        case .word: "Words"
        case .verbForm: "Verb forms"
        case .grammar: "Grammar"
        case .phrase: "Phrases"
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
        case .phrase: model.phraseFunction(card.phraseFunctionID)?.name ?? card.phraseFunctionID
        }
    }

    /// What the card asks for: a word's meaning (with its gender for a noun), a form's verb, tense and person,
    /// a grammar point's name, or a phrase's function and English.
    static func answer(_ card: Card, model: AppModel) -> String? {
        switch ItemKind(rawValue: card.kind) ?? .word {
        case .word:
            let gloss = model.content?.sense(card.senseID)?.gloss ?? model.content?.lemma(card.lemmaID)?.firstGloss
            guard let entry = model.content?.entry(card.lemmaID), entry.pos == "n", let gender = entry.genderLabel else {
                return gloss
            }
            let article = entry.headwordWithArticle
            return [gloss, "\(article) (\(gender))"].compactMap { $0 }.joined(separator: " — ")
        case .verbForm:
            guard let tag = FormTag(card.formTag) else { return nil }
            let language = Language.of(id: card.lemmaID) ?? .it
            return [LemmaID.headword(of: card.lemmaID), tag.tenseLabel(in: language), tag.person?.pronoun(in: language)]
                .compactMap { $0 }.joined(separator: ", ")
        case .grammar:
            return model.grammarTitle(card.grammarID)
        case .phrase:
            guard let function = model.phraseFunction(card.phraseFunctionID) else { return nil }
            let english = function.phrases.first?.english ?? ""
            return [function.name, english].filter { !$0.isEmpty }.joined(separator: " — ")
        }
    }

    /// The sentence the card came from, its item in bold, or marked for a review. A card without a sentence shows
    /// its item.
    static func sentence(_ card: Card, isMarked: Bool = false, model: AppModel) -> AttributedString {
        guard !card.sentenceText.isEmpty else {
            let title = title(card, model: model)
            return card.kind == ItemKind.grammar.rawValue || card.kind == ItemKind.phrase.rawValue
                ? AttributedString(title) : AttributedString(target: title)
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
