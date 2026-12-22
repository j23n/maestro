import SwiftData
import SwiftUI
import LanguageCore
import PackKit

/// One comprehension question (HANDOFF.md 3.7), in the text's language with an English toggle. After an
/// answer it shows the sentence that proves it; a wrong one can be corrected.
struct QuestionScreen: View {
    let text: ReadingText
    let question: Question
    /// What stands above the question, such as "Question 2 of 4".
    let label: String
    let onContinue: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context
    @Environment(\.collectionColors) private var colors
    @State private var english = false
    /// The choices picked, in order.
    @State private var picks: [Int] = []

    private var isRight: Bool { picks.last.map(question.isCorrect) ?? false }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(label).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    Text(marked(english ? question.promptEN : question.prompt))
                        .font(.system(.title, design: .serif))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                let choices = question.choices(english: english, language: Language.of(id: text.id) ?? .it)
                VStack(spacing: 10) {
                    ForEach(Array(choices.enumerated()), id: \.offset) { index, choice in
                        choiceButton(index, choice)
                    }
                }
                Button(english ? "Show in \(TargetLanguage.current.name)" : "Show in English") { english.toggle() }
                    .buttonStyle(.plain)
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                if !picks.isEmpty { answer }
            }
            .padding(20)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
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

    private func choiceButton(_ index: Int, _ choice: String) -> some View {
        let picked = picks.contains(index)
        let right = picked && question.isCorrect(index)
        return Button {
            pick(index)
        } label: {
            HStack(spacing: 12) {
                Text(marked(choice))
                    .font(.system(.title3, design: .serif))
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
            .foregroundStyle(picked && !right ? Color.secondary : Theme.ink)
            .background(RoundedRectangle(cornerRadius: 16).fill(right ? colors.tint : picked ? Theme.surface : Theme.background))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(right ? colors.text : Theme.hairline, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isRight || picked)
        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [])
        .accessibilityIdentifier("question.choice.\(index)")
    }

    private var answer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(isRight ? "Right. The text says:" : "Not quite. Look at what the text says:").font(.body)
            ForEach(question.answerSentences, id: \.self) { id in
                if let sentence = text.sentence(id) {
                    Text(target: sentence.text).font(.system(.title3, design: .serif))
                    if english { Text(sentence.translation).font(.subheadline).foregroundStyle(.secondary) }
                }
            }
            NavigationLink(value: Route.text(text.id)) {
                Text("Show in text").font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
            .buttonStyle(.plain)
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
