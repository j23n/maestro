import SwiftData
import SwiftUI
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
        .environment(\.collectionColors, model.colors(of: textID))
        .navigationTitle("Practise")
        .navigationBarBackButtonHidden(model.text(textID) != nil)
        #if os(iOS)
        .toolbar(model.text(textID) == nil ? .automatic : .hidden, for: .navigationBar)
        #endif
        .hidesTabBarOnPhone()
    }

    // MARK: Header

    /// Close, a bar for each part, and Skip.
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
                Button("Skip") { finish(current.part, skipped: true) }
                    .font(.subheadline.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel("Skip \(current.part.title)")
                    .accessibilityIdentifier("practice.skip")
            } else {
                Spacer()
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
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
                    screen = .drill(0)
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

/// One part's share of the bar at the top of Practise.
private struct PartBar: View {
    let fraction: Double
    @Environment(\.collectionColors) private var colors

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.hairline)
                Capsule().fill(colors.text).frame(width: geometry.size.width * fraction)
            }
        }
        .frame(height: 4)
    }
}

// MARK: Part intro

/// The page before a part's drills: what it practises, and what from the text it uses.
struct PartIntroView: View {
    let text: ReadingText
    let section: PracticeSection
    let introduces: [String]
    /// Whether this part stands in for Grammar's intro.
    let introducesPoint: Bool
    let start: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.collectionColors) private var colors

    private var about: String {
        switch section.part {
        case .questions: "Check you followed the text."
        case .words: "New words from the text: what they mean, how they're spelled and how they sound."
        case .grammar: "The text's grammar point, in its own sentences."
        case .verbs: "The text's verbs: spot them, conjugate them, recall them."
        case .say: "Say what the people in the text say, then take a part in their conversation."
        }
    }

    /// The grammar topics the intro explains: the Grammar part's own, or the introduced ones when this part
    /// stands in for it.
    private var topics: [String] {
        guard section.part == .grammar else { return introducesPoint ? introduces : [] }
        var seen: Set<String> = []
        let own = section.drills.filter { !$0.isRecycled }.map(\.topic).filter { seen.insert($0).inserted }
        return own.isEmpty ? introduces : own
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(section.part.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(about).foregroundStyle(.secondary)
                }
                ForEach(topics, id: \.self) { topic in
                    grammar(topic)
                }
                details
            }
            .padding(20)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 4) {
                Button("Start", action: start)
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("practice.start")
                if let topic = topics.first {
                    NavigationLink(value: Route.grammar(topic)) {
                        Text("Open the grammar page").font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .background(Theme.background)
        }
    }

    /// A grammar point: its title and summary, and up to three of the text's sentences that carry it.
    private func grammar(_ topic: String) -> some View {
        var seen: Set<String> = []
        let examples = text.practice.filter { $0.topic == topic && $0.r != nil && seen.insert($0.sentence).inserted }.prefix(3)
        return VStack(alignment: .leading, spacing: 10) {
            Text(model.grammarTitle(topic)).font(.title3.weight(.semibold))
            if let summary = model.grammarTopic(topic)?.summary {
                Text(markdown: summary).foregroundStyle(.secondary)
            }
            if !examples.isEmpty {
                SectionLabel("In this text")
                ForEach(Array(examples)) { drill in
                    if let sentence = text.sentence(drill.sentence) {
                        exampleRow(sentence, range: drill.r)
                    }
                }
            }
        }
    }

    private func exampleRow(_ sentence: Sentence, range: UTF16Range?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(PracticeText.highlighted(sentence.text, range: range, color: colors.text))
                .font(.system(.title3, design: .serif))
            Text(sentence.translation).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
    }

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
                        Text(function.name).font(.body)
                        Text(target: function.label).font(.footnote).foregroundStyle(.secondary)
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
            Text(target: target).font(.system(.body, design: .serif))
            Spacer(minLength: 12)
            Text(english).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Text helpers

enum PracticeText {
    /// Target-language text with one range in the collection's colour, semibold.
    static func highlighted(_ string: String, range: UTF16Range?, color: Color) -> AttributedString {
        var a = AttributedString(string)
        a.languageIdentifier = TargetLanguage.current.bcp47
        if let r = range, let span = Range(NSRange(location: r.start, length: r.length), in: a) {
            a[span].foregroundColor = color
            a[span].inlinePresentationIntent = .stronglyEmphasized
        }
        return a
    }

    /// The sentence with its gap: blank while answering, filled once the drill is done.
    static func gapped(before: String, filled: String?, after: String, color: Color) -> AttributedString {
        var a = AttributedString(before)
        var gap = AttributedString(filled ?? "\u{2007}\u{2007}\u{2007}\u{2007}\u{2007}\u{2007}")
        gap.underlineStyle = Text.LineStyle(pattern: .solid)
        gap.foregroundColor = color
        gap.inlinePresentationIntent = .stronglyEmphasized
        a += gap
        a += AttributedString(after)
        a.languageIdentifier = TargetLanguage.current.bcp47
        return a
    }
}
