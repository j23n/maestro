import SwiftData
import SwiftUI
import PackKit
import PracticeKit

/// A text's page (HANDOFF.md 3.11): the steps the learner can take with it, in any order, and a button that
/// names the next one.
struct TextPageView: View {
    let textID: String

    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query private var progress: [TextProgress]
    @Query private var logs: [StepLog]
    @Query private var cards: [Card]
    /// Worked out once, since it goes through every text's words.
    @State private var knownPercent: Int?

    init(textID: String) {
        self.textID = textID
        _progress = Query(filter: #Predicate<TextProgress> { $0.textID == textID },
                          sort: \TextProgress.updatedAt, order: .reverse)
        _logs = Query(filter: #Predicate<StepLog> { $0.textID == textID })
        _cards = Query(filter: #Predicate<Card> { $0.sourceTextID == textID }, sort: \Card.createdAt)
    }

    var body: some View {
        if let text = model.text(textID) {
            page(text)
        } else {
            EmptyState(title: "Text not available", message: "This text isn't in the packs on this device.",
                       systemImage: "doc.questionmark")
        }
    }

    private func page(_ text: ReadingText) -> some View {
        let introduces = model.introduces(text.id)
        let steps = TextSteps(text: text, introduces: introduces, progress: progress.first, logs: logs,
                              canTalk: model.talk.status == .ready)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header(text)
                VStack(alignment: .leading, spacing: 0) {
                    row("Read", line: steps.readLine() ?? time(StepTime.reading(words: text.wordCount)),
                        isDone: steps.isRead, route: .text(text.id))
                    row("Listen", line: steps.listenLine() ?? time(StepTime.listening(words: text.wordCount)),
                        isDone: steps.lastHeard != nil, route: .listen(text.id))
                    if !steps.parts.isEmpty {
                        row("Practise", line: practiseLine(text, introduces: introduces, steps: steps),
                            isDone: steps.isPractised, route: .practice(text.id))
                    }
                    if text.talk != nil, model.talk.status != .absent {
                        row("Talk", line: talkLine(steps), isDone: steps.lastTalked != nil, route: .talk(text.id))
                    }
                    kept
                }
                .padding(.horizontal, 20)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityIdentifier("textPage")
        .background(Theme.background)
        .safeAreaInset(edge: .bottom) { nextButton(steps.next) }
        .navigationTitle(text.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .toolbar {
            // The header has the title.
            ToolbarItem(placement: .principal) { Text(verbatim: "").accessibilityHidden(true) }
        }
        #endif
        .hidesTabBarOnPhone()
        .onAppear {
            let cards = (try? context.fetch(FetchDescriptor<Card>())) ?? []
            let progress = (try? context.fetch(FetchDescriptor<TextProgress>())) ?? []
            knownPercent = KnownWordsModel(model: model, cards: cards, progress: progress).percent(textID)
        }
    }

    // MARK: Header

    private func header(_ text: ReadingText) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(target: text.title)
                .font(.display(.largeTitle))
                .accessibilityAddTraits(.isHeader)
            Text("\(Text(target: collectionTitle(text))), \(text.level), \(text.wordCount) words\(knownPercent.map { ", \($0)% known" } ?? "")")
                .font(.ui(.subheadline))
                .foregroundStyle(Theme.secondary)
            if let entry = model.library.entry(for: text.id) {
                TextArt(entry: entry, size: 60, limit: 5).padding(.top, 12)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 18)
        .frame(maxWidth: 640, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    private func collectionTitle(_ text: ReadingText) -> String {
        model.library.entry(for: text.id)?.pack.title ?? text.collection
    }

    // MARK: Steps

    private func row(_ name: String, line: String, isDone: Bool, route: Route) -> some View {
        NavigationLink(value: route) {
            HStack(spacing: 14) {
                StepMark(isDone: isDone)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.ui(.body, .semibold)).foregroundStyle(Theme.ink)
                    Text(line).font(.ui(.subheadline)).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 0)
                RowChevron()
            }
            .padding(.vertical, 13)
            .frame(minHeight: 70)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isDone ? "Done" : "")
        .accessibilityIdentifier("textPage.\(name.lowercased())")
    }

    private func time(_ minutes: Int) -> String { StepTime.phrase(minutes).capitalizedFirst }

    /// The grammar point, then how far the learner is: "The imperative, 1 of 5 parts done".
    private func practiseLine(_ text: ReadingText, introduces: [String], steps: TextSteps) -> String {
        if steps.isPractised, let line = steps.practiseLine() { return line }
        let sections = PracticeBuilder.sections(for: text, introduces: introduces)
        let line = steps.practiseLine() ?? StepTime.phrase(StepTime.practising(sections, questions: text.questions.count))
        return introduces.first.map { "\(model.grammarTitle($0)), \(line)" } ?? line.capitalizedFirst
    }

    private func talkLine(_ steps: TextSteps) -> String {
        switch model.talk.status {
        case .ready, .absent: steps.talkLine() ?? time(StepTime.talking)
        case .offline: "Needs a connection. Practise has a role-play."
        case .notReady: "Needs Apple Intelligence. Practise has a role-play."
        }
    }

    private func nextButton(_ next: TextSteps.Next) -> some View {
        let button: (title: String, route: Route) = switch next {
        case .startReading: ("Start reading", .text(textID))
        case .continueReading: ("Continue reading", .text(textID))
        case .practise(let part): (part.action, .practice(textID))
        case .talk: ("Talk about it", .talk(textID))
        case .talkAgain: ("Talk again", .talk(textID))
        case .practiseAgain: ("Practise again", .practice(textID))
        case .readAgain: ("Read again", .text(textID))
        }
        return NavigationLink(value: button.route) { Text(button.title) }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("textPage.next")
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .background(Theme.background)
    }

    // MARK: Kept

    /// The cards the learner kept from this text.
    private var keptCards: [Card] {
        var seen = Set<String>()
        return cards.filter { $0.isActive && seen.insert($0.itemKey).inserted }
    }

    @ViewBuilder private var kept: some View {
        let own = keptCards
        if !own.isEmpty {
            Button {
                model.selectedTab = .remember
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Kept from here").font(.ui(.footnote, .semibold)).foregroundStyle(Theme.secondary)
                    Text(own.map { CardText.title($0, model: model) }.joined(separator: ", "))
                        .font(.reading(.body))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 20)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens Remember")
        }
    }
}

/// An empty circle, or a check once the step is done.
private struct StepMark: View {
    let isDone: Bool

    var body: some View {
        Group {
            if isDone {
                Image(systemName: "checkmark").font(.footnote.weight(.bold)).frame(width: 32, height: 32)
                    .control(.circle, isFilled: true)
            } else {
                Circle().strokeBorder(Theme.outline, lineWidth: 2).frame(width: 32, height: 32)
            }
        }
        .accessibilityHidden(true)
    }
}

extension PracticePart {
    /// What the text's page calls starting this part.
    var action: String {
        switch self {
        case .questions: "Answer the questions"
        case .words: "Practise the words"
        case .grammar: "Practise the grammar"
        case .verbs: "Practise the verbs"
        case .say: "Practise the conversation"
        }
    }
}

extension String {
    /// "about a minute" as "About a minute".
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

extension View {
    /// On the iPhone a text's screens have their own button at the bottom, where the tabs would be.
    func hidesTabBarOnPhone() -> some View { modifier(HidesTabBarOnPhone()) }
}

private struct HidesTabBarOnPhone: ViewModifier {
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    func body(content: Content) -> some View {
        #if os(iOS)
        content.toolbar(sizeClass == .compact ? .hidden : .automatic, for: .tabBar)
        #else
        content
        #endif
    }
}
