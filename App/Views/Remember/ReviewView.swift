import SwiftData
import SwiftUI
import LanguageCore
import PracticeKit
import SRSKit

/// The review (HANDOFF.md 3.4): the cards due, then the items from practice due. It closes after the last one.
///
/// A card is its sentence with the item highlighted and a prompt; the back shows the answer, then Again / Hard /
/// Good / Easy with the next interval. Mac keys: Space shows the answer, 1 to 4 grade. An item from practice is
/// the drill that was missed.
struct ReviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    /// Set once: a review takes an item off the list of those due.
    @State private var queue: [Entry] = []
    @State private var position = 0
    @State private var showAnswer = false
    @State private var shownAt = Date.now
    @State private var recorded: Set<String> = []
    /// Differs with each review, so its drills' shuffles do too.
    @State private var seed = UUID().uuidString
    @FocusState private var focused: Bool

    private enum Entry {
        case card(Card)
        case practice(RevisitItem)
    }

    private var store: RememberStore { RememberStore(context: context, prefs: prefs, content: model.content) }
    private var current: Entry? { queue.indices.contains(position) ? queue[position] : nil }

    var body: some View {
        VStack(spacing: 0) {
            header
            switch current {
            case .card(let card)?: cardPage(card)
            case .practice(let item)?: practice(item)
            case nil: Spacer()
            }
        }
        .grammarLookup()
        .background(Theme.background)
        .onAppear {
            guard queue.isEmpty else { return }
            let due = store.revisitItems(language: prefs.language) { model.text($0) }.filter { $0.isDue() }
            queue = store.queue().map(Entry.card) + due.map(Entry.practice)
            shownAt = .now
            if queue.isEmpty { dismiss() }
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            ReviewHeader(position: position, count: queue.count) { dismiss() }
            if case .practice(let item)? = current {
                GrammarButton(topic: item.drill.lookupTopic(in: model.grammarTopicIDs)).padding(.trailing, 12)
            }
        }
    }

    private func next() {
        guard position + 1 < queue.count else { return dismiss() }
        position += 1
        showAnswer = false
        shownAt = .now
    }

    // MARK: From practice

    @ViewBuilder private func practice(_ item: RevisitItem) -> some View {
        if let text = model.text(item.textID) {
            VStack(spacing: 0) {
                PracticeReason(item: item)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .frame(maxWidth: 640, alignment: .leading)
                    .accessibilityIdentifier("review.practice")
                DrillScreen(text: text, drill: item.drill, part: item.drill.strandKind.part, seed: "\(item.id).\(seed)") { outcome in
                    guard recorded.insert(item.id).inserted else { return }
                    store.recordDrill(textID: item.textID, drill: item.drill, outcome: outcome)
                } onContinue: {
                    next()
                }
            }
            .practiceFonts()
            .id(item.id)
        }
    }

    // MARK: Cards

    /// It has the keyboard's focus, which a drill needs for its own fields.
    private func cardPage(_ card: Card) -> some View {
        self.card(card)
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
            .onKeyPress(.space) {
                guard !showAnswer else { return .ignored }
                showAnswer = true
                return .handled
            }
            .onKeyPress(characters: CharacterSet(charactersIn: "1234")) { press in
                guard showAnswer, let n = Int(press.characters), let rating = Rating(rawValue: n) else { return .ignored }
                grade(card, rating)
                return .handled
            }
            .onAppear { focused = true }
    }

    private func card(_ card: Card) -> some View {
        let kind = ItemKind(rawValue: card.kind) ?? .word
        return PageScroll {
            VStack(alignment: .leading, spacing: 22) {
                if let source = model.library.entry(for: card.sourceTextID) {
                    HStack(spacing: 12) {
                        ArtTile(.of(source.pack.id), size: 44)
                        Text(target: source.text.title).font(.ui(.subheadline, .semibold))
                    }
                    .accessibilityElement(children: .combine)
                }
                Text(CardText.sentence(card, isMarked: true, model: model))
                    .font(.reading(.title))
                    .lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)
                Text(kind.prompt).foregroundStyle(Theme.secondary)
                if showAnswer {
                    Divider()
                    back(card, kind: kind)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 28)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            controls(card)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
                .background(Theme.background)
        }
    }

    private func back(_ card: Card, kind: ItemKind) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch kind {
            case .word:
                Text(target: CardText.title(card, model: model)).font(.reading(.title2, .semibold))
                if let answer = CardText.answer(card, model: model) { Text(answer).font(.ui(.title3)) }
            case .verbForm:
                if let answer = CardText.answer(card, model: model) { Text(target: answer).font(.ui(.title3, .semibold)) }
                if let tag = FormTag(card.formTag),
                   let row = model.conjugator?.table(for: card.lemmaID, auxiliary: tag.auxiliary)?.row(for: tag) {
                    Text(target: row).font(.reading(.body)).foregroundStyle(Theme.secondary)
                }
            case .grammar:
                Text(model.grammarTitle(card.grammarID)).font(.ui(.title3, .semibold))
                if let summary = model.grammarTopic(card.grammarID)?.summary {
                    Text(markdown: summary).foregroundStyle(Theme.secondary)
                }
            case .phrase:
                if let answer = CardText.answer(card, model: model) { Text(answer).font(.ui(.title3, .semibold)) }
                if let function = model.phraseFunction(card.phraseFunctionID) {
                    ForEach(function.phrases, id: \.self) { phrase in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(target: phrase.text).font(.reading(.body))
                            Text(phrase.english).font(.ui(.subheadline)).foregroundStyle(Theme.secondary)
                        }
                    }
                }
            }
            if !card.sentenceTranslation.isEmpty {
                Text(card.sentenceTranslation).foregroundStyle(Theme.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("review.answer")
    }

    @ViewBuilder private func controls(_ card: Card) -> some View {
        if showAnswer {
            let previews = store.scheduler.preview(store.schedule(for: card.itemKey) ?? Schedule(), at: .now,
                                                   tzOffsetMinutes: TimeZone.current.secondsFromGMT() / 60)
            HStack(spacing: 8) {
                ForEach(Rating.allCases, id: \.self) { rating in
                    let next = previews[rating].map { ReviewQueue.label(from: .now, to: $0) }
                    Button {
                        grade(card, rating)
                    } label: {
                        VStack(spacing: 2) {
                            Text(rating.label).font(.ui(.subheadline, .semibold))
                            if let next { Text(next).font(.ui(.footnote)).monospacedDigit().foregroundStyle(Theme.secondary) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .control(.rect(cornerRadius: 20))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(next.map { "\(rating.label), next in \($0)" } ?? rating.label)
                }
            }
        } else {
            Button("Show the answer") { showAnswer = true }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("review.showAnswer")
        }
    }

    private func grade(_ card: Card, _ rating: Rating) {
        let ms = Int(Date.now.timeIntervalSince(shownAt) * 1000)
        store.review(card, rating: rating, durationMs: ms)
        // Again in a learning step comes back in this review, after the other cards.
        if let s = store.schedule(for: card.itemKey), s.due.timeIntervalSinceNow < 20 * 60 {
            let end = queue.firstIndex { if case .practice = $0 { true } else { false } } ?? queue.count
            queue.insert(.card(card), at: end)
        }
        next()
    }
}

/// Why the review asks for a drill, in Practise's text size like the drill below it.
private struct PracticeReason: View {
    let item: RevisitItem
    @Environment(\.practiceFonts) private var fonts

    var body: some View {
        Text("From practice, \(item.reason())").font(fonts.label()).foregroundStyle(Theme.secondary)
    }
}

/// Above every review: close, and how far along it is.
struct ReviewHeader: View {
    let position: Int
    let count: Int
    let close: () -> Void

    var body: some View {
        HStack {
            Button(action: close) {
                Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("review.close")
            Spacer()
            if count > 0 {
                Text("\(min(position + 1, count)) of \(count)").font(.ui(.subheadline, .semibold)).monospacedDigit()
                    .padding(.trailing, 10)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }
}

extension View {
    /// Presents the Remember review: over the whole screen on iOS, as a sheet on the Mac.
    func reviewSheet(isPresented: Binding<Bool>) -> some View {
        #if os(macOS)
        sheet(isPresented: isPresented) { ReviewView().appType().frame(minWidth: 560, minHeight: 620) }
        #else
        fullScreenCover(isPresented: isPresented) { ReviewView().appType() }
        #endif
    }
}
