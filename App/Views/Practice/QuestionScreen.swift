import SwiftData
import SwiftUI
import LanguageCore
import PackKit

/// One comprehension question (HANDOFF.md 3.7), in the text's language with an English toggle. The text can be
/// opened at any time, so nothing has to be remembered. After an answer it shows the sentence that proves it; a
/// wrong one can be corrected.
struct QuestionScreen: View {
    let text: ReadingText
    let question: Question
    /// What stands above the question, such as "Question 2 of 4".
    let label: Text
    let onContinue: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context
    @Environment(\.practiceFonts) private var fonts
    @State private var english = false
    @State private var showsText = false
    /// The choices picked, in order.
    @State private var picks: [Int] = []

    private static let answerID = "answer"

    private var isRight: Bool { picks.last.map(question.isCorrect) ?? false }

    var body: some View {
        ScrollViewReader { scroll in
            PageScroll {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        label.font(fonts.label(.semibold)).foregroundStyle(Theme.secondary)
                        Text(marked(english ? question.promptEN : question.prompt))
                            .font(fonts.question)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                    }
                    let choices = question.choices(english: english, language: Language.of(id: text.id) ?? .it)
                    VStack(spacing: 10) {
                        ForEach(Array(choices.enumerated()), id: \.offset) { index, choice in
                            choiceButton(index, choice)
                        }
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 24) { helpButtons }
                        VStack(alignment: .leading, spacing: 0) { helpButtons }
                    }
                    .buttonStyle(.plain)
                    .font(fonts.label(.semibold))
                    if !picks.isEmpty { answer.id(Self.answerID) }
                }
                .padding(20)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: picks) {
                // With large text, what the text says starts below the screen.
                withAnimation { scroll.scrollTo(Self.answerID) }
            }
        }
        .sheet(isPresented: $showsText) { TextSheet(textID: text.id) }
        .safeAreaInset(edge: .bottom) {
            if isRight {
                Button("Continue", action: onContinue)
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("question.continue")
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                    .background(Theme.background)
            }
        }
    }

    @ViewBuilder private var helpButtons: some View {
        Button { showsText = true } label: {
            Label("Look at the text", systemImage: "doc.text").frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityIdentifier("question.text")
        Button { english.toggle() } label: {
            Text(english ? "Show in \(TargetLanguage.current.name)" : "Show in English")
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
    }

    private func choiceButton(_ index: Int, _ choice: String) -> some View {
        let picked = picks.contains(index)
        let right = picked && question.isCorrect(index)
        return Button {
            pick(index)
        } label: {
            HStack(spacing: 12) {
                Text(marked(choice))
                    .font(fonts.answer)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if picked {
                    Image(systemName: right ? "checkmark" : "xmark")
                        .font(.body.weight(.semibold))
                        .accessibilityLabel(right ? "Right" : "Wrong")
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .answerLook(right ? .right : picked ? .wrong : .open, cornerRadius: 20)
        }
        .buttonStyle(AnswerButtonStyle(isMarked: picked))
        .disabled(isRight || picked)
        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [])
        .accessibilityIdentifier("question.choice.\(index)")
    }

    private var answer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(isRight ? "Right. The text says:" : "Not quite. Look at what the text says:").font(fonts.text())
            ForEach(question.answerSentences, id: \.self) { id in
                if let sentence = text.sentence(id) {
                    Text(target: sentence.text).font(fonts.answer)
                    if english { Text(sentence.translation).font(fonts.label()).foregroundStyle(Theme.secondary) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("question.answer")
    }

    /// Only the first pick counts as the learner's answer.
    private func pick(_ index: Int) {
        if picks.isEmpty {
            RememberStore(context: context, prefs: prefs, content: model.content)
                .recordAnswer(textID: text.id, questionID: question.id, choice: index)
        }
        picks.append(index)
    }

    private func marked(_ string: String) -> AttributedString {
        english ? AttributedString(string) : AttributedString(target: string)
    }
}
