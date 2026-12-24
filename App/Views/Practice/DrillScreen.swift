import SwiftUI
import LanguageCore
import PackKit
import PracticeKit

/// One drill of Practise: the sentence, the answer controls for its format, and the feedback panel
/// (HANDOFF.md 3.9). A role-play runs in `RoleplayView` inside it.
struct DrillScreen: View {
    let text: ReadingText
    let drill: Drill
    let part: PracticePart
    let seed: String
    let onFinish: (Outcome) -> Void
    let onContinue: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.practiceFonts) private var fonts
    @Environment(\.lookUpGrammar) private var lookUpGrammar
    @State private var feedback = StepFeedback()
    @State private var panel: Panel?
    @State private var typed = ""
    @State private var wrongOptions: Set<String> = []
    @State private var built: [Int] = []
    @State private var matched: [String: String] = [:]
    @State private var selectedLeft: String?
    @State private var badPair: [String] = []
    @State private var missedPair = false
    @State private var picked: Set<DrillTarget> = []
    @State private var cells: [String: String] = [:]
    @State private var wrongCells: Set<String> = []
    @State private var roleplayDone: Outcome?
    @State private var revealRoleplay = false
    /// The role-play's line to scroll to, after each of the learner's turns.
    @State private var newLine: RoleplayView.LineID?
    @Environment(\.colorScheme) private var scheme
    @FocusState private var fieldFocused: Bool
    @FocusState private var focusedCell: String?

    /// What the feedback panel says.
    struct Panel: Equatable {
        enum Kind { case success, hint, shown }
        let kind: Kind
        let headline: String
        var detail: String?
        var also: [String] = []
    }

    var body: some View {
        ScrollViewReader { scroll in
            PageScroll {
                VStack(alignment: .leading, spacing: 18) {
                    heading
                    Text(drill.prompt)
                        .font(fonts.label(.semibold))
                        .foregroundStyle(Theme.secondary)
                    content
                    if let panel { panelView(panel).id(Self.panelID) }
                }
                .padding(20)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: newLine) { _, line in
                guard let line else { return }
                // The line to answer stays in view, however much room the reply and the keyboard take.
                withAnimation { scroll.scrollTo(line, anchor: .top) }
            }
            .onChange(of: panel) { _, panel in
                // With large text, the reply starts below the screen. A verb table marks its mistakes itself, and
                // with the keyboard up the reply would push them out of view.
                guard let panel, panel.kind != .hint || focusedCell == nil else { return }
                withAnimation { scroll.scrollTo(Self.panelID) }
            }
            // Focus shows the line being typed, but not the whole field once the keyboard takes its room.
            .onScrollGeometryChange(for: CGFloat.self) { $0.containerSize.height - $0.contentInsets.bottom } action: { old, new in
                if new < old, fieldFocused { withAnimation { scroll.scrollTo(Self.answerID) } }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("practice.drill")
        .safeAreaInset(edge: .bottom) { actions }
        .onAppear {
            if isFormat(.gap, .listen, .say) { fieldFocused = true }
            if drill.format == .listen, let word = drill.speak { model.speech.say(word) }
        }
    }

    private func isFormat(_ formats: DrillFormat...) -> Bool {
        drill.format.map { formats.contains($0) } ?? false
    }

    private var isDone: Bool { drill.format == .roleplay ? roleplayDone != nil : feedback.isDone }

    // MARK: Pieces

    /// The part, and the grammar topic or function the drill is about, unless that's the answer. The topic opens
    /// its rule.
    private var heading: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(part.title).font(fonts.title).accessibilityAddTraits(.isHeader)
            if let detail, drill.strandKind == .grammar, let topic = drill.lookupTopic(in: model.grammarTopicIDs) {
                Button { lookUpGrammar(topic) } label: {
                    HStack(spacing: 6) {
                        Text(detail)
                        RowChevron()
                    }
                    .font(fonts.label(.semibold))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the rule")
                .accessibilityIdentifier("practice.topic")
            } else if let detail {
                Text(detail).font(fonts.label()).foregroundStyle(Theme.secondary)
            }
        }
    }

    private var detail: String? {
        switch drill.strandKind {
        case .grammar: (drill.isRecycled ? "Review: " : "") + model.grammarTitle(drill.topic)
        case .say: drill.functionHeading(in: text.functions ?? [])
        case .words, .verbs: nil
        }
    }

    @ViewBuilder private var content: some View {
        switch drill.format {
        case .choice: choice
        case .gap: gap
        case .listen: listen
        case .match: match
        case .build: build
        case .find: find
        case .row: row
        case .say: say
        case .roleplay:
            RoleplayView(text: text, drill: drill, seed: seed, revealAll: revealRoleplay) { line in
                newLine = line
            } onDone: { outcome in
                roleplayDone = outcome
                onFinish(outcome)
            }
        case nil: EmptyView()
        }
    }

    private var sentence: Sentence? { text.sentence(drill.sentence) }
    private var sentenceText: String { sentence?.text ?? "" }
    private var focus: [UTF16Range] { drill.focus.map { [$0] } ?? [] }
    private var hasGap: Bool { drill.before != nil && drill.after != nil }

    /// The sentence: with its gap (blank while answering), or whole with the word to look at marked.
    private func stimulus(filled: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let line = text.line(of: drill.sentence), let name = line.speaker {
                HStack(spacing: 10) {
                    if let face = FaceCasting.cast(text.speakers)[name] { ArtTile(face, size: 48) }
                    Text(target: name).font(fonts.label(.semibold))
                }
                .padding(.bottom, 4)
            }
            Group {
                if hasGap {
                    PracticeText.sentence(before: drill.before ?? "", filled: filled, after: drill.after ?? "")
                } else {
                    Text(PracticeText.highlighted(sentenceText, ranges: focus))
                }
            }
            .font(fonts.sentence)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("practice.sentence")
            if let cue = drill.cue, drill.strandKind != .verbs || hasGap {
                cueText(cue)
            }
            if let translation = sentence?.translation, drill.recipe != "word-recall" || isDone {
                Text(translation).font(fonts.label()).foregroundStyle(Theme.secondary)
            }
        }
    }

    /// A gap's cue: the infinitive and person, or for a word-recall drill its English meaning.
    @ViewBuilder private func cueText(_ cue: String) -> some View {
        if drill.strandKind == .words && drill.format != .choice {
            Text("(\(cue))").font(fonts.text()).foregroundStyle(Theme.secondary)
        } else if drill.format != .choice || drill.strandKind == .grammar {
            Text(target: "(\(cue))").font(fonts.text()).foregroundStyle(Theme.secondary)
        }
    }

    // MARK: Choice

    private var choice: some View {
        let options = SeededShuffle.shuffled(drill.options ?? [], seed: seed)
        let english = drill.englishOptions
        return VStack(alignment: .leading, spacing: 14) {
            stimulus(filled: feedback.isDone ? drill.answer : nil)
            VStack(spacing: 8) {
                ForEach(Array(options.enumerated()), id: \.offset) { n, option in
                    let isWrong = wrongOptions.contains(option)
                    let isRight = feedback.isDone && (drill.answers ?? []).contains(option)
                    Button {
                        pick(option)
                    } label: {
                        HStack(spacing: 12) {
                            Text("\(n + 1)")
                                .font(.ui(.caption, .semibold).monospacedDigit())
                                .frame(width: 22, height: 22)
                                .accessibilityHidden(true)
                            if english {
                                Text(option).font(fonts.text())
                            } else {
                                Text(target: option).font(fonts.answer)
                            }
                            Spacer()
                            if isRight {
                                Image(systemName: "checkmark.circle.fill").accessibilityLabel("Right")
                            } else if isWrong {
                                Image(systemName: "xmark.circle.fill").accessibilityLabel("Wrong")
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                        .answerLook(isRight ? .right : isWrong ? .wrong : .open, cornerRadius: 18)
                    }
                    .buttonStyle(AnswerButtonStyle(isMarked: isRight || isWrong))
                    .disabled(feedback.isDone || isWrong)
                    .keyboardShortcut(KeyEquivalent(Character("\(n + 1)")), modifiers: [])
                    .accessibilityIdentifier("practice.option.\(n)")
                }
            }
        }
    }

    private func pick(_ option: String) {
        let grade = DrillGrader.grade(option: option, for: drill)
        if grade.isAccepted {
            feedback.record(accepted: true)
            succeed(accentSlip: nil)
        } else {
            wrongOptions.insert(option)
            miss(grade)
        }
    }

    // MARK: Gap and listen

    private var gap: some View {
        VStack(alignment: .leading, spacing: 14) {
            stimulus(filled: feedback.isDone ? (feedback.outcome == .shown ? drill.answer : typedOrAnswer) : nil)
            answerField
        }
    }

    private var listen: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Button {
                    model.speech.say(drill.speak ?? drill.answer)
                } label: {
                    Image(systemName: "speaker.wave.2.fill").font(.title2)
                }
                .buttonStyle(RoundButtonStyle(isFilled: true, size: 56))
                .accessibilityLabel("Play the word")
                .accessibilityIdentifier("practice.play")
                Button("Slower") { model.speech.say(drill.speak ?? drill.answer, slow: true) }
                    .buttonStyle(SecondaryButtonStyle(fullWidth: false))
                Spacer()
            }
            .padding(12)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 22))
            stimulus(filled: feedback.isDone ? drill.answer : nil)
            answerField
        }
    }

    private static let answerID = "answer"
    private static let panelID = "panel"

    private var answerField: some View {
        let prompt = "Type in \(TargetLanguage.current.name)"
        return TextField(prompt, text: $typed, prompt: .hint(prompt))
            .textFieldStyle(.plain)
            .font(fonts.answer)
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            #endif
            .focused($fieldFocused)
            .padding(.horizontal, 14)
            .frame(minHeight: 50)
            .background(RoundedRectangle(cornerRadius: 16).strokeBorder(fieldBorder, lineWidth: 1.5))
            .disabled(feedback.isDone)
            .onSubmit(check)
            .targetLanguage()
            .accessibilityIdentifier("practice.answer")
            .id(Self.answerID)
    }

    private var typedOrAnswer: String {
        let t = typed.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? drill.answer : t
    }

    private var fieldBorder: Color {
        switch panel?.kind {
        case .success: Theme.buttonEdge
        case .hint: Theme.wrongInk
        default: Theme.outline
        }
    }

    // MARK: Say

    private var say: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let cue = drill.cue {
                Text(cue).font(fonts.sentence).italic()
                    .fixedSize(horizontal: false, vertical: true)
            }
            answerField
        }
    }

    // MARK: Build

    private var tileBank: [String] {
        SeededShuffle.tileBank(tiles: drill.tiles ?? [], distractors: drill.distractors ?? [], seed: seed)
    }

    private var build: some View {
        let bank = tileBank
        return VStack(alignment: .leading, spacing: 14) {
            if let translation = drill.translation {
                Text(translation).font(fonts.answer).italic()
            }
            FlowLayout(spacing: 8) {
                ForEach(Array(built.enumerated()), id: \.offset) { position, index in
                    TileButton(title: bank[index]) {
                        if !feedback.isDone { built.remove(at: position); clearHint() }
                    }
                    .accessibilityIdentifier("practice.built.\(position)")
                }
            }
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 18)
                .strokeBorder(fieldBorder, style: StrokeStyle(lineWidth: 1.5, dash: panel == nil ? [5, 4] : [])))
            .accessibilityLabel("Your sentence")
            if !feedback.isDone {
                FlowLayout(spacing: 8) {
                    ForEach(Array(bank.enumerated()), id: \.offset) { index, tile in
                        TileButton(title: tile) {
                            built.append(index)
                            clearHint()
                        }
                        .opacity(built.contains(index) ? 0 : 1)
                        .disabled(built.contains(index))
                        .accessibilityIdentifier("practice.tile.\(index)")
                    }
                }
            }
        }
    }

    private func clearHint() {
        if panel?.kind == .hint { panel = nil }
    }

    // MARK: Match

    private var match: some View {
        let pairs = drill.pairs?.filter { $0.count == 2 } ?? []
        let right = SeededShuffle.shuffled(pairs.map { $0[1] }, seed: seed, avoidingGivenOrder: true)
        let english = drill.englishOptions
        return HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 8) {
                ForEach(pairs.map { $0[0] }, id: \.self) { left in
                    MatchTile(title: left, state: matched[left] != nil ? .matched
                              : selectedLeft == left ? .selected : badPair.first == left ? .wrong : .idle) {
                        selectedLeft = left
                        badPair = []
                    }
                    .disabled(matched[left] != nil || feedback.isDone)
                }
            }
            VStack(spacing: 8) {
                ForEach(right, id: \.self) { item in
                    let done = matched.values.contains(item)
                    MatchTile(title: item, state: done ? .matched : badPair.last == item ? .wrong : .idle,
                              english: english) {
                        pair(item, pairs: pairs)
                    }
                    .disabled(done || feedback.isDone)
                }
            }
        }
    }

    private func pair(_ item: String, pairs: [[String]]) {
        guard let left = selectedLeft, let pair = pairs.first(where: { $0[0] == left }) else { return }
        selectedLeft = nil
        if pair[1] == item {
            matched[left] = item
            badPair = []
            if matched.count == pairs.count {
                feedback.finish(missed: missedPair)
                succeed(accentSlip: nil)
            } else {
                panel = nil
            }
        } else {
            missedPair = true
            badPair = [left, item]
            panel = Panel(kind: .hint, headline: "Not a pair.", detail: "\(left) doesn't go with \(item). Try another.")
        }
    }

    // MARK: Find

    private var find: some View {
        let targets = Set(drill.targets ?? [])
        return VStack(alignment: .leading, spacing: 14) {
            ForEach(drill.sentences ?? [], id: \.self) { sid in
                if let s = text.sentence(sid) {
                    FlowLayout(spacing: 2) {
                        ForEach(s.unbrokenRuns, id: \.self) { run in
                            HStack(alignment: .firstTextBaseline, spacing: 0) {
                                ForEach(run, id: \.self) { n in
                                    findToken(s.tokens[n], DrillTarget(s: sid, t: n), targets: targets)
                                }
                            }
                        }
                    }
                    .targetLanguage()
                }
            }
            Text("\(picked.count) picked").font(fonts.label()).foregroundStyle(Theme.secondary)
        }
    }

    @ViewBuilder private func findToken(_ token: Token, _ target: DrillTarget, targets: Set<DrillTarget>) -> some View {
        if token.isWord {
            FindToken(title: token.t, look: findLook(target, targets: targets)) {
                if picked.contains(target) { picked.remove(target) } else { picked.insert(target) }
                clearHint()
            }
            .disabled(feedback.isDone)
        } else {
            Text(token.t).font(fonts.answer)
        }
    }

    private func findLook(_ target: DrillTarget, targets: Set<DrillTarget>) -> FindToken.Look {
        let isPicked = picked.contains(target)
        guard feedback.isDone else { return isPicked ? .selected : .idle }
        if targets.contains(target) { return isPicked ? .right : .missed }
        return isPicked ? .wrong : .idle
    }

    // MARK: Row

    private var row: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(PracticeText.highlighted(sentenceText, ranges: focus))
                .font(fonts.answer)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                ForEach(Array((drill.cells ?? []).enumerated()), id: \.offset) { n, cell in
                    if n > 0 { Divider() }
                    HStack(spacing: 12) {
                        Text(target: cell.label).font(fonts.label()).foregroundStyle(Theme.secondary)
                            .frame(width: labelWidth, alignment: .leading)
                        if cell.given || feedback.outcome == .shown {
                            Text(target: cell.forms.first ?? "").font(fonts.answer)
                                .underline(!cell.given)
                            Spacer()
                        } else {
                            let isWrong = wrongCells.contains(cell.p)
                            TextField(cell.label, text: Binding(get: { cells[cell.p] ?? "" },
                                                                set: { cells[cell.p] = $0; wrongCells.remove(cell.p) }),
                                      prompt: Text(""))
                                .accessibilityLabel(Text(target: cell.label))
                                .textFieldStyle(.plain)
                                .font(fonts.answer)
                                .autocorrectionDisabled()
                                #if os(iOS)
                                .textInputAutocapitalization(.never)
                                #endif
                                .focused($focusedCell, equals: cell.p)
                                .padding(.leading, 10)
                                .padding(.trailing, isWrong ? 34 : 10)
                                .frame(minHeight: 44)
                                .background(RoundedRectangle(cornerRadius: 14)
                                    .strokeBorder(isWrong ? Theme.wrongInk : feedback.isDone ? Theme.buttonEdge : Theme.outline,
                                                  lineWidth: isWrong ? 2 : 1.5))
                                .overlay(alignment: .trailing) {
                                    if isWrong {
                                        Image(systemName: "xmark")
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(Theme.wrongInk)
                                            .padding(.trailing, 12)
                                            .allowsHitTesting(false)
                                            .accessibilityHidden(true)
                                    }
                                }
                                .accessibilityHint(isWrong ? "Not right yet" : "")
                                .disabled(feedback.isDone)
                                .onSubmit { nextCell(after: cell.p) }
                                .targetLanguage()
                                .accessibilityIdentifier("practice.cell.\(cell.p)")
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            .padding(.horizontal, 12)
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Theme.hairline))
        }
        .onAppear { focusedCell = drill.cells?.first { !$0.given }?.p }
    }

    /// Wide enough for "er, sie, es".
    private var labelWidth: CGFloat { max(82, (fonts.size ?? 0) * 4.6) }

    private var blankCells: [RowCell] { (drill.cells ?? []).filter { !$0.given } }

    private func nextCell(after p: String) {
        let blanks = blankCells.map(\.p)
        if let i = blanks.firstIndex(of: p), i + 1 < blanks.count {
            focusedCell = blanks[i + 1]
        } else {
            check()
        }
    }

    // MARK: Actions

    private var canCheck: Bool {
        switch drill.format {
        case .gap, .listen, .say: !typed.trimmingCharacters(in: .whitespaces).isEmpty
        case .build: !built.isEmpty
        case .find: !picked.isEmpty
        case .row: blankCells.allSatisfy { !(cells[$0.p] ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
        default: false
        }
    }

    private var actions: some View {
        VStack(spacing: 4) {
            // Here rather than under the field, so the keyboard doesn't push them out of view.
            if !isDone && isFormat(.gap, .listen, .say, .row) {
                AccentKeys(insert: insert).padding(.bottom, 6)
            }
            if isDone {
                Button("Continue", action: onContinue)
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("practice.continue")
            } else {
                if isFormat(.gap, .listen, .say, .build, .find, .row) {
                    Button("Check", action: check)
                        .buttonStyle(PrimaryButtonStyle())
                        .keyboardShortcut(.defaultAction)
                        .disabled(!canCheck)
                        .accessibilityIdentifier("practice.check")
                }
                HStack {
                    if let hint = drill.hint, !feedback.sawHint, drill.format != .roleplay {
                        Button("Show a hint") {
                            feedback.showHint()
                            panel = Panel(kind: .hint, headline: "Hint", detail: hint)
                        }
                        .accessibilityIdentifier("practice.hint")
                        Spacer()
                    }
                    Button(drill.format == .roleplay ? "Show the conversation" : "Show answer", action: reveal)
                        .accessibilityIdentifier("practice.showAnswer")
                }
                .font(fonts.label(.semibold))
                .buttonStyle(.plain)
                .frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        .background(Theme.background)
    }

    /// Adds an accent key's letter to the answer, or to the cell being typed in.
    private func insert(_ letter: String) {
        if drill.format != .row {
            typed += letter
        } else if let p = focusedCell {
            cells[p, default: ""] += letter
        }
    }

    private func check() {
        guard !feedback.isDone, canCheck else { return }
        let grade: Grade
        switch drill.format {
        case .gap, .listen:
            grade = DrillGrader.grade(typed, for: drill)
        case .say:
            grade = PatternGrader.grade(typed, patterns: (drill.accept ?? []) + (drill.answers ?? []), german: drill.isGerman)
        case .build:
            let bank = tileBank
            grade = DrillGrader.grade(tiles: built.map { bank[$0] }, for: drill)
        case .find:
            grade = DrillGrader.grade(selection: picked, for: drill)
        case .row:
            var wrong: Set<String> = []
            for cell in blankCells {
                switch DrillGrader.grade(cells[cell.p] ?? "", cell: cell, for: drill) {
                case .wrong: wrong.insert(cell.p)
                case .accentSlip(let expected): cells[cell.p] = expected
                case .correct: break
                }
            }
            wrongCells = wrong
            grade = wrong.isEmpty ? .correct
                : .wrong(hint: wrong.count == 1 ? "Check the cell with a cross." : "Check the \(wrong.count) cells with a cross.")
        default:
            return
        }
        switch grade {
        case .correct:
            feedback.record(accepted: true)
            succeed(accentSlip: nil)
        case .accentSlip(let expected):
            feedback.record(accepted: true)
            if drill.format != .row { typed = expected }
            succeed(accentSlip: expected)
        case .wrong:
            miss(grade)
        }
    }

    private func miss(_ grade: Grade) {
        guard case .wrong(let hint) = grade else { return }
        if feedback.record(accepted: false) == .retrying {
            panel = Panel(kind: .hint, headline: "Not quite.", detail: hint)
        } else {
            showAnswerPanel()
        }
    }

    private func reveal() {
        if drill.format == .roleplay {
            revealRoleplay = true
            return
        }
        feedback.reveal()
        if drill.format == .match {
            for pair in drill.pairs ?? [] where pair.count == 2 { matched[pair[0]] = pair[1] }
        }
        showAnswerPanel()
    }

    private func succeed(accentSlip: String?) {
        let headline = accentSlip.map { "Yes. Watch the accent: \($0)." } ?? (feedback.outcome == .firstTry ? "Yes." : "That's it.")
        panel = Panel(kind: .success, headline: headline, detail: drill.format == .say ? nil : drill.rule,
                      also: drill.also ?? [])
        finish()
    }

    private func showAnswerPanel() {
        let answer: String
        switch drill.format {
        case .match: answer = (drill.pairs ?? []).filter { $0.count == 2 }.map { "\($0[0]) → \($0[1])" }.joined(separator: ", ")
        case .find, .row: answer = drill.rule ?? ""
        case .say: answer = drill.answer
        default: answer = hasGap || drill.format == .choice && drill.strandKind == .grammar ? sentenceText : drill.answer
        }
        panel = Panel(kind: .shown, headline: "Here's the answer.", detail: answer, also: drill.also ?? [])
        finish()
    }

    private func finish() {
        fieldFocused = false
        focusedCell = nil
        if let outcome = feedback.outcome { onFinish(outcome) }
    }

    private func panelView(_ panel: Panel) -> some View {
        let colors: Theme.Pair = switch panel.kind {
        case .success: Theme.right
        case .hint: Theme.hint
        case .shown: Theme.wrong
        }
        return HStack(alignment: .top, spacing: 14) {
            MaestroMark(width: 44)
                // Butter and peach stay light in the dark, so the mark stays ink on them.
                .environment(\.colorScheme, panel.kind == .hint ? scheme : .light)
            panelText(panel)
        }
        .foregroundStyle(colors.foreground)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(colors.background, in: RoundedRectangle(cornerRadius: 22))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("practice.feedback")
    }

    private func panelText(_ panel: Panel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(panel.headline).font(fonts.text(.semibold))
            if let detail = panel.detail {
                if panel.kind == .shown {
                    if drill.englishOptions && drill.format == .choice && !hasGap {
                        Text(detail).font(fonts.text())
                    } else {
                        Text(target: detail).font(fonts.line)
                    }
                    if let rule = drill.rule, !isFormat(.build, .find, .row, .say) {
                        Text(markdown: rule).font(fonts.text())
                    }
                } else {
                    Text(markdown: detail).font(fonts.text())
                }
            }
            if !panel.also.isEmpty && panel.kind != .hint {
                Text("You could also say").font(fonts.label(.semibold)).padding(.top, 4)
                ForEach(panel.also, id: \.self) { line in
                    Text(target: line).font(fonts.line)
                }
            }
        }
    }
}

// MARK: Small controls

/// How an answer to pick from looks. Right and wrong also carry a symbol or a line, never the color alone.
enum AnswerLook { case open, picked, right, wrong }

extension View {
    func answerLook(_ look: AnswerLook, cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        let colors: (fill: Color, ink: Color, edge: Color) = switch look {
        case .open: (Theme.background, Theme.ink, Theme.outline)
        case .picked: (Theme.button, Theme.inkOnPeach, Theme.buttonEdge)
        case .right: (Theme.right.background, Theme.right.foreground, Theme.buttonEdge)
        case .wrong: (Theme.wrong.background, Theme.wrong.foreground, Theme.wrongInk)
        }
        return foregroundStyle(colors.ink)
            .background(colors.fill, in: shape)
            .overlay { shape.strokeBorder(colors.edge, lineWidth: look == .open ? 1.5 : 2).allowsHitTesting(false) }
            .contentShape(shape)
    }
}

/// An answer to tap. Once it can't be tapped any more it fades, unless it's marked right or wrong: those are
/// what the learner reads next.
struct AnswerButtonStyle: ButtonStyle {
    let isMarked: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.7 : isEnabled || isMarked ? 1 : 0.5)
    }
}

/// The target language's accent keys (à è é ì ò ù for Italian), appended to the answer.
struct AccentKeys: View {
    let insert: (String) -> Void
    @Environment(\.practiceFonts) private var fonts

    var body: some View {
        HStack(spacing: 6) {
            ForEach(TargetLanguage.current.accentKeys, id: \.self) { c in
                Button { insert(c) } label: {
                    Text(c).font(fonts.answer)
                        .frame(width: 44, height: 44)
                        .control(.rect(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Type \(c)")
            }
        }
    }
}

struct TileButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.practiceFonts) private var fonts

    var body: some View {
        Button(action: action) {
            Text(target: title)
                .font(fonts.answer)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .control(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}

/// A word of a `find` drill's lines.
struct FindToken: View {
    enum Look { case idle, selected, right, wrong, missed }
    let title: String
    let look: Look
    let action: () -> Void
    @Environment(\.practiceFonts) private var fonts

    var body: some View {
        let colors: (Color, Color) = switch look {
        case .idle: (Color.clear, Theme.ink)
        case .selected: (Theme.button, Theme.inkOnPeach)
        case .right: (Theme.right.background, Theme.right.foreground)
        case .wrong: (Theme.wrong.background, Theme.wrong.foreground)
        case .missed: (Color.clear, Theme.ink)
        }
        Button(action: action) {
            Text(title)
                .font(fonts.answer.weight(look == .idle ? .regular : .semibold))
                .underline(look == .missed || look == .selected || look == .right)
                .strikethrough(look == .wrong)
                .padding(.horizontal, 3)
                .frame(minHeight: 44)
                .foregroundStyle(colors.1)
                .background(colors.0, in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(AnswerButtonStyle(isMarked: look != .idle))
        .accessibilityAddTraits(look == .selected ? .isSelected : [])
        .accessibilityValue(value)
    }

    private var value: String {
        switch look {
        case .idle: ""
        case .selected: "Picked"
        case .right: "Right"
        case .wrong: "Not one"
        case .missed: "Missed"
        }
    }
}

struct MatchTile: View {
    enum Look { case idle, selected, matched, wrong }
    let title: String
    let state: Look
    var english = false
    let action: () -> Void
    @Environment(\.practiceFonts) private var fonts

    var body: some View {
        let look: AnswerLook = switch state {
        case .idle: .open
        case .selected: .picked
        case .matched: .right
        case .wrong: .wrong
        }
        Button(action: action) {
            ZStack {
                if isAnswered {
                    marked
                } else {
                    // The mark has its room before it shows too, so that the tiles below stay in place.
                    marked.hidden()
                    text
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 48)
            .answerLook(look, cornerRadius: 16)
        }
        .buttonStyle(AnswerButtonStyle(isMarked: state != .idle))
        .accessibilityAddTraits(state == .selected ? .isSelected : [])
        .accessibilityValue(state == .matched ? "Matched" : state == .wrong ? "Not a pair" : "")
    }

    private var isAnswered: Bool { state == .matched || state == .wrong }

    /// The mark goes below a text that fills its line, since beside it, it would break a long word.
    private var marked: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { text; mark }
            VStack(spacing: 2) { text; mark }
        }
    }

    private var text: some View {
        Group {
            if english {
                Text(title).font(fonts.label())
            } else {
                Text(target: title).font(fonts.line)
            }
        }
        .strikethrough(state == .wrong)
        // A single word gets smaller rather than break.
        .lineLimit(title.contains(" ") ? nil : 1)
        .minimumScaleFactor(title.contains(" ") ? 1 : 0.5)
    }

    private var mark: some View {
        Image(systemName: state == .wrong ? "xmark" : "checkmark")
            .font(.footnote.weight(.semibold))
            .accessibilityHidden(true)
    }
}

/// Lays out tiles left to right, wrapping to new lines. A tile wider than the line gets the line's width, so
/// its text wraps.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    private func size(of view: LayoutSubview, within width: CGFloat) -> CGSize {
        let ideal = view.sizeThatFits(.unspecified)
        return ideal.width > width ? view.sizeThatFits(ProposedViewSize(width: width, height: nil)) : ideal
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = size(of: view, within: width)
            if x > 0 && x + size.width > width {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineHeight: CGFloat = 0
        for view in subviews {
            let size = size(of: view, within: bounds.width)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + spacing
                lineHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}
