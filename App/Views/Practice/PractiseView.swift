import SwiftData
import SwiftUI
import GrammarKit
import LanguageCore
import PackKit
import PracticeKit

/// Practise (HANDOFF.md 3.9): a text's questions and drills, part by part, from the first part neither
/// finished nor skipped. The first time through uses each part's core drills; once every part is done,
/// opening it again runs them all. Every drill's outcome is kept on this device (`DrillLog`), and so is
/// every part finished or skipped (`StepLog`). No scores.
struct PractiseView: View {
    let textID: String

    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.closePractice) private var closePractice
    @State private var run: PracticeRun?
    @State private var screen: Screen = .done
    /// The questions the part asks: those without an answer the first time, all of them after that.
    @State private var questions: [Question] = []
    /// By drill ID.
    @State private var outcomes: [String: Outcome] = [:]
    @State private var isAgain = false
    /// Goes up with "Practise again", so its shuffles differ.
    @State private var round = 0

    enum Screen: Hashable {
        case question(Int)
        case intro
        case drill(Int)
        case done
    }

    private var store: RememberStore { RememberStore(context: context, prefs: prefs, content: model.content) }

    var body: some View {
        Group {
            if let text = model.text(textID) {
                VStack(spacing: 0) {
                    header
                    if let run { content(text, run: run) } else { Spacer() }
                }
                .onAppear { if run == nil { start(text) } }
            } else {
                EmptyState(title: "Text not available", message: "This text isn't in the packs on this device.",
                           systemImage: "doc.questionmark")
            }
        }
        .background(Theme.background)
        .practiceFonts()
        .grammarLookup()
        .navigationTitle("Practise")
        .navigationBarBackButtonHidden(model.text(textID) != nil)
        #if os(iOS)
        .toolbar(model.text(textID) == nil ? .automatic : .hidden, for: .navigationBar)
        #endif
        .hidesTabBarOnPhone()
    }

    // MARK: Header

    /// Close, a bar for each part, the grammar rules, and Skip.
    private var header: some View {
        HStack(spacing: 8) {
            Button { close() } label: {
                Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Close")
            .accessibilityIdentifier("practice.close")
            if let run, let current = run.current {
                HStack(spacing: 4) {
                    ForEach(run.sections) { section in
                        PartBar(fraction: run.finished.contains(section.part) ? 1 : section.part == current.part ? fraction(of: current) : 0)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(position(of: current, in: run))
                GrammarButton(topic: lookupTopic(in: current))
                SkipButton(part: current.part) { finish(current.part, skipped: true) }
            } else {
                Spacer()
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }

    /// The rule the book in the header opens: the one being explained or drilled. Without one it opens the list.
    private func lookupTopic(in section: PracticeSection) -> String? {
        switch screen {
        case .intro:
            // A part that stands in for a skipped Grammar shows the introduced rule too.
            run?.introducesPoint(section.part) == true ? model.introduces(textID).first
                : section.rules(introduces: model.introduces(textID)).first
        case .drill(let n) where section.drills.indices.contains(n): section.drills[n].lookupTopic(in: model.grammarTopicIDs)
        case .question, .drill, .done: nil
        }
    }

    private func position(of section: PracticeSection, in run: PracticeRun) -> String {
        let index = run.sections.firstIndex(of: section) ?? 0
        return "Part \(index + 1) of \(run.sections.count), \(section.part.title)"
    }

    private func fraction(of section: PracticeSection) -> Double {
        switch screen {
        case .question(let n): Double(n) / Double(max(questions.count, 1))
        case .drill(let n): Double(n) / Double(max(section.drills.count, 1))
        case .intro, .done: 0
        }
    }

    // MARK: Content

    @ViewBuilder private func content(_ text: ReadingText, run: PracticeRun) -> some View {
        let current = run.current
        switch screen {
        case .question(let n):
            if questions.indices.contains(n) {
                QuestionScreen(text: text, question: questions[n], label: Text("Question \(n + 1) of \(questions.count)")) {
                    if n + 1 < questions.count { screen = .question(n + 1) } else { finish(.questions) }
                }
                .id("\(round).\(questions[n].id)")
            }
        case .intro:
            if let current {
                PartIntroView(text: text, section: current, introduces: model.introduces(text.id),
                              introducesPoint: run.introducesPoint(current.part)) {
                    if current.drills.isEmpty { finish(current.part) } else { screen = .drill(0) }
                }
                .id("\(round).\(current.part.rawValue)")
            }
        case .drill(let n):
            if let current, current.drills.indices.contains(n) {
                let drill = current.drills[n]
                DrillScreen(text: text, drill: drill, part: current.part,
                            seed: "\(text.id)|\(drill.stableKey).\(round)") { outcome in
                    record(drill, outcome)
                } onContinue: {
                    if n + 1 < current.drills.count { screen = .drill(n + 1) } else { finish(current.part) }
                }
                .id("\(round).\(drill.id)")
            }
        case .done:
            if run.sections.isEmpty {
                EmptyState(title: "Nothing to practise", message: "This text has no drills.", systemImage: "checkmark.circle")
            } else {
                PracticeDoneView(text: text, run: run, outcomes: outcomes, close: { close(isDone: true) }) {
                    again(text)
                }
            }
        }
    }

    // MARK: Flow

    private func start(_ text: ReadingText) {
        let introduces = model.introduces(text.id)
        let steps = store.steps(of: text, introduces: introduces)
        if steps.isPractised {
            again(text)
        } else {
            run = PracticeRun(sections: PracticeBuilder.sections(for: text, introduces: introduces), introduces: introduces,
                              finished: steps.finished, skipped: steps.skipped)
            openCurrentPart()
        }
    }

    /// From the start, with every drill.
    private func again(_ text: ReadingText) {
        let introduces = model.introduces(text.id)
        isAgain = true
        round += 1
        outcomes = [:]
        run = PracticeRun(sections: PracticeBuilder.sections(for: text, introduces: introduces, everyDrill: true),
                          introduces: introduces)
        openCurrentPart()
    }

    private func openCurrentPart() {
        guard let part = run?.current?.part else {
            screen = .done
            return
        }
        guard part == .questions, let text = model.text(textID) else {
            screen = .intro
            return
        }
        let answered = isAgain ? [] : store.answeredQuestions(textID: textID)
        questions = text.questions.filter { !answered.contains($0.id) }
        screen = .question(0)
    }

    private func finish(_ part: PracticePart, skipped: Bool = false) {
        if skipped {
            run?.skip(part)
            store.logStep(textID: textID, TextStep(part), skipped: true)
        } else {
            run?.finish(part)
            // The answers themselves say that the questions are finished.
            if part != .questions { store.logStep(textID: textID, TextStep(part)) }
        }
        openCurrentPart()
    }

    private func record(_ drill: Drill, _ outcome: Outcome) {
        guard outcomes[drill.id] == nil else { return }
        outcomes[drill.id] = outcome
        // Only a drill with a stable key can be found again for Review.
        if drill.key != nil { store.recordDrill(textID: textID, drill: drill, outcome: outcome) }
    }

    private func close(isDone: Bool = false) {
        if !isDone || !closePractice(textID) { dismiss() }
    }
}

/// Leaves a finished Practise for the page it was started from, past the reader if the learner came
/// through it. Returns false where nothing handles it, in a stack of its own such as help's.
struct ClosePracticeAction {
    let action: @MainActor (String) -> Bool
    @MainActor func callAsFunction(_ textID: String) -> Bool { action(textID) }
}

extension EnvironmentValues {
    @Entry var closePractice = ClosePracticeAction { _ in false }
}

extension [Route] {
    /// The stack without a text's Practise and what it was opened over: the reader, when it led there.
    func closingPractice(_ textID: String) -> [Route] {
        guard let index = firstIndex(of: .practice(textID)) else { return self }
        let before = prefix(index)
        return Array(before.last == .text(textID) ? before.dropLast() : before)
    }
}

private struct SkipButton: View {
    let part: PracticePart
    let action: () -> Void
    @Environment(\.practiceFonts) private var fonts

    var body: some View {
        Button(action: action) {
            Text("Skip").font(fonts.label(.semibold)).fixedSize()
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Skip \(part.title)")
        .accessibilityIdentifier("practice.skip")
    }
}

/// One part's share of the bar at the top of Practise.
private struct PartBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().strokeBorder(Theme.outline, lineWidth: 1)
                Capsule().fill(Theme.ink).frame(width: geometry.size.width * fraction)
            }
        }
        .frame(height: 7)
    }
}

// MARK: Part intro

/// The page before a part's drills: what it practises, and what from the text it uses. The Grammar part's is a
/// step of its own: it explains the rule in full, which is all the part has when the text has no drills for it.
struct PartIntroView: View {
    let text: ReadingText
    let section: PracticeSection
    let introduces: [String]
    /// Whether this part stands in for Grammar's intro.
    let introducesPoint: Bool
    let start: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.practiceFonts) private var fonts
    @Environment(\.lookUpGrammar) private var lookUpGrammar

    private var about: String {
        switch section.part {
        case .questions: "Check you followed the text."
        case .words: "New words from the text: what they mean, how they're spelled and how they sound."
        case .grammar: section.drills.isEmpty ? "A rule this text uses." : "A rule this text uses, then drills in its own sentences."
        case .verbs: "The text's verbs: spot them, conjugate them, recall them."
        case .say: "Say what the people in the text say, then take a part in their conversation."
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                MaestroMark(width: 64)
                VStack(alignment: .leading, spacing: 6) {
                    Text(section.part.title).font(fonts.title).accessibilityAddTraits(.isHeader)
                    Text(about).foregroundStyle(Theme.secondary)
                }
                ForEach(section.rules(introduces: introduces), id: \.self) { topic in
                    point(topic)
                    rule(topic)
                }
                otherTopics
                if introducesPoint {
                    ForEach(introduces, id: \.self) { topic in
                        point(topic)
                        lookupRow(topic, title: "See the whole rule")
                    }
                }
                details
            }
            .padding(20)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("practice.intro")
        .safeAreaInset(edge: .bottom) {
            Button(section.drills.isEmpty ? "Continue" : "Start", action: start)
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("practice.start")
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
                .background(Theme.background)
        }
        .wordHelp()
        .environment(\.linksToTexts, false)
    }

    // MARK: Grammar

    /// A grammar point: its title and summary, and up to three of the text's sentences that carry it.
    private func point(_ topic: String) -> some View {
        let examples = examples(of: topic)
        return VStack(alignment: .leading, spacing: 10) {
            SectionTitle(model.grammarTitle(topic))
            if let summary = model.grammarTopic(topic)?.summary {
                Text(markdown: summary).foregroundStyle(Theme.secondary)
            }
            if !examples.isEmpty {
                SectionLabel("In this text")
                ForEach(examples) { example in
                    exampleRow(example)
                }
            }
        }
    }

    /// The rest of the topic's grammar page: when it's used, how it's formed, what to watch out for.
    private func rule(_ topic: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(MarkdownBlock.parse(model.grammarTopic(topic)?.body ?? "").enumerated()), id: \.offset) { _, block in
                MarkdownBlockView(block: block)
            }
        }
    }

    /// The sentences the drills are made from, or without drills the first that use the topic.
    private func examples(of topic: String) -> [TextExample] {
        var seen: Set<String> = []
        let drilled = text.practice.compactMap { drill -> TextExample? in
            guard drill.topic == topic, let range = drill.r, let sentence = text.sentence(drill.sentence),
                  seen.insert(sentence.id).inserted else { return nil }
            return TextExample(textID: text.id, textTitle: text.title, sentence: sentence, ranges: [range])
        }
        return Array((drilled.isEmpty ? model.references(in: text.id)?.topics[topic] ?? [] : drilled).prefix(3))
    }

    private func exampleRow(_ example: TextExample) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(PracticeText.highlighted(example.sentence.text, ranges: example.ranges))
                .font(fonts.answer)
            Text(example.sentence.translation).font(fonts.label()).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
    }

    /// What else the drills are on, which the learner can look up first.
    @ViewBuilder private var otherTopics: some View {
        let topics = section.otherTopics(introduces: introduces)
        if !topics.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionTitle("Also in the drills").padding(.top, 12)
                ForEach(topics, id: \.self) { topic in
                    lookupRow(topic, title: model.grammarTitle(topic))
                }
            }
        }
    }

    private func lookupRow(_ topic: String, title: String) -> some View {
        Button { lookUpGrammar(topic) } label: {
            HStack {
                Text(title)
                Spacer(minLength: 8)
                RowChevron()
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the rule")
    }

    // MARK: Details

    /// What the part uses from the text: its new words, its verbs or its functions.
    @ViewBuilder private var details: some View {
        switch section.part {
        case .words:
            if let words = text.newWords, !words.isEmpty {
                SectionLabel("New in this text")
                ForEach(words, id: \.self) { word in
                    pairRow(word.word, word.gloss)
                }
            }
        case .verbs:
            if let verbs = text.verbs, !verbs.isEmpty {
                SectionLabel("Verbs in this text")
                ForEach(verbs, id: \.self) { verb in
                    pairRow("\(verb.word) → \(verb.surface)",
                            FormTag(verb.form)?.label(in: TargetLanguage.current) ?? "")
                }
            }
        case .say:
            if let functions = text.functions, !functions.isEmpty {
                SectionLabel("In this conversation")
                ForEach(functions, id: \.self) { function in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(function.name)
                        Text(target: function.label).font(fonts.label()).foregroundStyle(Theme.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        case .questions, .grammar:
            EmptyView()
        }
    }

    private func pairRow(_ target: String, _ english: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(target: target).font(fonts.answer)
            Spacer(minLength: 12)
            Text(english).font(fonts.label()).foregroundStyle(Theme.secondary).multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Text helpers

enum PracticeText {
    /// Target-language text with words marked.
    static func highlighted(_ string: String, ranges: [UTF16Range]) -> AttributedString {
        var a = AttributedString(target: string)
        for r in ranges {
            if let span = Range(NSRange(location: r.start, length: r.length), in: a) { a.highlight(span) }
        }
        return a
    }

    /// An empty gap: wide spaces between characters without width. Spaces alone would count as the space between
    /// two words, which isn't drawn where a line ends, and has no underline where one starts.
    private static let blank = "\u{200C}\u{2060}" + String(repeating: "\u{2007}", count: 6) + "\u{2060}"

    /// The sentence with its gap: blank while answering, filled once the drill is done.
    static func gapped(before: String, filled: String?, after: String) -> AttributedString {
        var a = AttributedString(before)
        var gap = AttributedString(filled ?? blank)
        gap.highlight(gap.startIndex..<gap.endIndex)
        a += gap
        a += AttributedString(after)
        a.languageIdentifier = TargetLanguage.current.bcp47
        return a
    }

    /// The sentence with its gap, for the screen. VoiceOver would pass over an empty gap, so it reads `spoken`.
    static func sentence(before: String, filled: String?, after: String) -> Text {
        let text = Text(gapped(before: before, filled: filled, after: after))
        return filled == nil ? text.accessibilityLabel(Text(spoken(before: before, after: after))) : text
    }

    /// The sentence with "blank" for its gap, a word of its own also after an apostrophe, in an English voice.
    static func spoken(before: String, after: String) -> AttributedString {
        var gap = AttributedString("blank")
        gap.languageIdentifier = "en-US"
        let joinsBefore = before.last.map { !$0.isWhitespace } ?? false
        let joinsAfter = after.first?.isLetter ?? false
        return AttributedString(target: before + (joinsBefore ? " " : "")) + gap
            + AttributedString(target: (joinsAfter ? " " : "") + after)
    }
}
