import SwiftUI
import LanguageCore
import PackKit
import PracticeKit

/// A role-play (HANDOFF.md 3.9): the text's conversation, with the learner taking one side. The other
/// side's lines appear on their own; at each of the learner's turns they pick a reply or type one.
/// `RoleplayState` grades it; this view only renders it.
struct RoleplayView: View {
    let text: ReadingText
    let drill: Drill
    let seed: String
    /// Set by the drill's "Show the conversation": plays every remaining turn out with the text's lines.
    let revealAll: Bool
    /// After each of the learner's turns: the other side's first new line, or the learner's own when that's the last.
    let onTurn: (LineID) -> Void
    let onDone: (Outcome) -> Void

    /// A line's place in the conversation, to scroll to.
    struct LineID: Hashable {
        let index: Int
    }

    @Environment(AppModel.self) private var model
    @Environment(\.practiceFonts) private var fonts
    @State private var state: RoleplayState
    @State private var typed = ""
    @State private var reported = false
    private let faces: [String: Face]
    @FocusState private var fieldFocused: Bool

    init(text: ReadingText, drill: Drill, seed: String, revealAll: Bool, onTurn: @escaping (LineID) -> Void,
         onDone: @escaping (Outcome) -> Void) {
        self.text = text
        self.drill = drill
        self.seed = seed
        self.revealAll = revealAll
        self.onTurn = onTurn
        self.onDone = onDone
        faces = FaceCasting.cast(text.speakers)
        let lines: @Sendable ([String]) -> String = { ids in
            ids.compactMap { text.sentence($0)?.text }.joined(separator: " ")
        }
        _state = State(initialValue: RoleplayState(drill: drill, text: lines))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            goals
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(state.transcript.enumerated()), id: \.offset) { index, line in
                    bubble(line).id(LineID(index: index))
                }
            }
            .accessibilityIdentifier("roleplay.transcript")
            if !state.isDone {
                reply
            }
        }
        .onChange(of: revealAll) { _, reveal in
            guard reveal else { return }
            while !state.isDone { state.reveal() }
            report()
        }
        .onChange(of: state.transcript.count) { answered, count in
            if !revealAll { onTurn(LineID(index: min(answered + 1, count - 1))) }
        }
        .onChange(of: state.isDone) { _, done in
            if done { report() }
        }
        .onAppear {
            if state.isDone { report() }
        }
    }

    private func report() {
        guard state.isDone, !reported else { return }
        reported = true
        fieldFocused = false
        onDone(state.outcome)
    }

    // MARK: Goals

    @ViewBuilder private var goals: some View {
        let goals = drill.goals ?? []
        if !goals.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Your goals").font(fonts.label(.semibold)).foregroundStyle(Theme.secondary)
                ForEach(goals) { goal in
                    let done = state.reached.contains(goal.id)
                    Label {
                        Text(goal.label).strikethrough(done)
                    } icon: {
                        Image(systemName: done ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(done ? Theme.ink : Theme.outline)
                    }
                    .font(fonts.label())
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(done ? "Done" : "Not yet")
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
        }
    }

    // MARK: Lines

    private func bubble(_ line: RoleplayState.Line) -> some View {
        HStack(alignment: .bottom) {
            if line.isLearner { Spacer(minLength: 40) } else if let face = faces[line.who] { ArtTile(face, size: 32) }
            VStack(alignment: line.isLearner ? .trailing : .leading, spacing: 3) {
                Text(line.isLearner ? "You" : line.who)
                    .font(fonts.label(.semibold))
                    .foregroundStyle(line.isLearner ? Theme.inkOnPeach : Theme.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(target: line.text)
                        .font(fonts.line)
                        .fixedSize(horizontal: false, vertical: true)
                    if !line.isLearner {
                        Button {
                            model.speech.say(line.text)
                        } label: {
                            Image(systemName: "speaker.wave.2")
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Play \(line.who)'s line")
                    }
                }
                if line.shown {
                    Text("You could say this").font(fonts.label())
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, line.isLearner ? 10 : 2)
            .foregroundStyle(line.isLearner ? Theme.inkOnPeach : Theme.ink)
            .background(RoundedRectangle(cornerRadius: 20)
                .fill(line.isLearner ? (line.shown ? Theme.wrong.background : Theme.right.background) : Theme.card))
            if !line.isLearner { Spacer(minLength: 40) }
        }
    }

    // MARK: Reply

    private var reply: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your turn").font(fonts.label(.semibold)).foregroundStyle(Theme.secondary)
            let chips = state.chips(seed: seed)
            FlowLayout(spacing: 8) {
                ForEach(Array(chips.enumerated()), id: \.offset) { n, chip in
                    let wrong = state.wrongChips.contains(chip)
                    Button {
                        state.pick(chip)
                        typed = ""
                    } label: {
                        Text(target: chip)
                            .font(fonts.line)
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(minHeight: 44)
                            .strikethrough(wrong)
                            .answerLook(wrong ? .wrong : .open, cornerRadius: 22)
                    }
                    .buttonStyle(AnswerButtonStyle(isMarked: wrong))
                    .disabled(wrong)
                    .accessibilityIdentifier("roleplay.chip.\(n)")
                }
            }
            HStack(spacing: 8) {
                TextField("Or type your reply", text: $typed, prompt: .hint("Or type your reply"))
                    .textFieldStyle(.plain)
                    .font(fonts.line)
                    .autocorrectionDisabled()
                    .focused($fieldFocused)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.outline, lineWidth: 1.5))
                    .onSubmit(send)
                    .targetLanguage()
                    .accessibilityIdentifier("roleplay.reply")
                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill").font(.title)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityLabel("Send")
                .accessibilityIdentifier("roleplay.send")
            }
            if let hint = state.hint {
                Text(hint)
                    .font(fonts.text())
                    .foregroundStyle(Theme.hint.foreground)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.hint.background, in: RoundedRectangle(cornerRadius: 16))
            }
            Button("Show me this line") {
                state.reveal()
                typed = ""
            }
            .font(fonts.label(.semibold))
            .buttonStyle(.plain)
            .frame(minHeight: 44)
            .accessibilityIdentifier("roleplay.showLine")
        }
        .padding(12)
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.hairline))
    }

    private func send() {
        let reply = typed.trimmingCharacters(in: .whitespaces)
        guard !reply.isEmpty, !state.isDone else { return }
        let turn = state.current
        let grade = state.say(reply)
        if case .wrong = grade, state.current == turn { return }
        typed = ""
    }
}
