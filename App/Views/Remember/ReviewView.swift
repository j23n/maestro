import SwiftData
import SwiftUI
import LanguageCore
import SRSKit

/// Flashcard review (HANDOFF.md 3.4): the sentence with the item highlighted and a prompt; the
/// back shows the answer; Again / Hard / Good / Easy with the next interval. It closes after the last card.
/// Mac keys: Space shows the answer, 1 to 4 grade.
struct ReviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var queue: [Card] = []
    @State private var position = 0
    @State private var showAnswer = false
    @State private var shownAt = Date.now
    @FocusState private var focused: Bool

    private var store: RememberStore { RememberStore(context: context, prefs: prefs, content: model.content) }

    var body: some View {
        VStack(spacing: 0) {
            ReviewHeader(position: position, count: queue.count) { dismiss() }
            if queue.indices.contains(position) { card(queue[position]) } else { Spacer() }
        }
        .background(Theme.background)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.space) {
            guard !showAnswer, position < queue.count else { return .ignored }
            showAnswer = true
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "1234")) { press in
            guard showAnswer, position < queue.count, let n = Int(press.characters), let rating = Rating(rawValue: n)
            else { return .ignored }
            grade(rating)
            return .handled
        }
        .onAppear {
            guard queue.isEmpty else { return }
            queue = store.queue()
            shownAt = .now
            focused = true
            if queue.isEmpty { dismiss() }
        }
    }

    private func card(_ card: Card) -> some View {
        let kind = ItemKind(rawValue: card.kind) ?? .word
        return ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text(CardText.sentence(card, color: model.colors(of: card.sourceTextID).text, model: model))
                    .font(.system(.title, design: .serif))
                    .lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)
                Text(kind.prompt).foregroundStyle(.secondary)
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
                Text(target: CardText.title(card, model: model)).font(.system(.title2, design: .serif).weight(.semibold))
                if let gloss = CardText.answer(card, model: model) { Text(gloss).font(.title3) }
            case .verbForm:
                if let answer = CardText.answer(card, model: model) { Text(target: answer).font(.title3.weight(.semibold)) }
                if let tag = FormTag(card.formTag), let row = model.conjugator?.table(for: card.lemmaID)?.row(for: tag) {
                    Text(target: row).font(.system(.body, design: .serif)).foregroundStyle(.secondary)
                }
            case .grammar:
                Text(model.grammarTitle(card.grammarID)).font(.title3.weight(.semibold))
                if let summary = model.grammarTopic(card.grammarID)?.summary {
                    Text(markdown: summary).foregroundStyle(.secondary)
                }
            }
            if !card.sentenceTranslation.isEmpty {
                Text(card.sentenceTranslation).foregroundStyle(.secondary)
            }
            if let source = model.library.entry(for: card.sourceTextID)?.text.title {
                Text("From \(Text(target: source))").font(.subheadline).foregroundStyle(.secondary)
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
                        grade(rating)
                    } label: {
                        VStack(spacing: 2) {
                            Text(rating.label).font(.subheadline.weight(.semibold))
                            if let next { Text(next).font(.footnote).monospacedDigit().foregroundStyle(Color.secondary) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .foregroundStyle(Theme.ink)
                        .background(Theme.controlSecondary, in: RoundedRectangle(cornerRadius: 16))
                        .contentShape(Rectangle())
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

    private func grade(_ rating: Rating) {
        guard position < queue.count else { return }
        let card = queue[position]
        let ms = Int(Date.now.timeIntervalSince(shownAt) * 1000)
        store.review(card, rating: rating, durationMs: ms)
        // Again in a learning step comes back in this session.
        if let s = store.schedule(for: card.itemKey), s.due.timeIntervalSinceNow < 20 * 60 {
            queue.append(card)
        }
        guard position + 1 < queue.count else { return dismiss() }
        position += 1
        showAnswer = false
        shownAt = .now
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
                Text("\(min(position + 1, count)) of \(count)").font(.subheadline.weight(.semibold)).monospacedDigit()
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
        sheet(isPresented: isPresented) { ReviewView().frame(minWidth: 560, minHeight: 620) }
        #else
        fullScreenCover(isPresented: isPresented) { ReviewView() }
        #endif
    }
}
