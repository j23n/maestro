import SwiftData
import SwiftUI
import LanguageCore
import PackKit
import PracticeKit

/// Today's Comprehension row (HANDOFF.md 3.10): the questions due on a text read earlier.
struct QuestionReviewView: View {
    let textID: String

    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    /// Set once: answering takes a question off the list of those due.
    @State private var questions: [Question] = []
    @State private var readOn: Date?
    @State private var position = 0

    var body: some View {
        VStack(spacing: 0) {
            ReviewHeader(position: position, count: questions.count) { dismiss() }
            if let text = model.text(textID), questions.indices.contains(position) {
                QuestionScreen(text: text, question: questions[position], label: label(text)) {
                    if position + 1 < questions.count { position += 1 } else { dismiss() }
                }
                .id(questions[position].id)
            } else {
                Spacer()
            }
        }
        .reviewPage("Comprehension")
        .onAppear {
            guard questions.isEmpty else { return }
            let store = RememberStore(context: context, prefs: prefs, content: model.content)
            let due = Set(store.comprehensionDue { $0 == textID ? model.text($0) : nil }?.questions ?? [])
            questions = model.text(textID)?.questions.filter { due.contains($0.id) } ?? []
            readOn = store.progress(for: textID)?.finishedAt
            if questions.isEmpty { dismiss() }
        }
    }

    private func label(_ text: ReadingText) -> Text {
        let title = Text(target: text.title)
        return readOn.map { Text("\(title), read \(RelativeDay.phrase(for: $0))") } ?? title
    }
}

/// Today's Grammar row (HANDOFF.md 3.10): a few drills on the topic that needed help last, each in the sentence
/// of its own text.
struct GrammarReviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var items: [GrammarReview.Item] = []
    @State private var position = 0
    @State private var recorded: Set<String> = []
    /// Differs with each visit, so its shuffles do too.
    @State private var seed = UUID().uuidString

    private var store: RememberStore { RememberStore(context: context, prefs: prefs, content: model.content) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ReviewHeader(position: position, count: items.count) { dismiss() }
                if items.indices.contains(position) {
                    GrammarButton(topic: items[position].drill.lookupTopic(in: model.grammarTopicIDs)).padding(.trailing, 12)
                }
            }
            if items.indices.contains(position), let text = model.text(items[position].textID) {
                let item = items[position]
                DrillScreen(text: text, drill: item.drill, part: .grammar, seed: "\(item.id).\(seed)") { outcome in
                    guard recorded.insert(item.id).inserted else { return }
                    store.recordDrill(textID: item.textID, drill: item.drill, outcome: outcome)
                } onContinue: {
                    if position + 1 < items.count { position += 1 } else { dismiss() }
                }
                .id(item.id)
            } else {
                Spacer()
            }
        }
        .grammarLookup()
        .reviewPage("Grammar")
        .onAppear {
            guard items.isEmpty else { return }
            items = store.grammarDue(language: model.language) { model.text($0) }?.items ?? []
            if items.isEmpty { dismiss() }
        }
    }
}

private extension View {
    /// A review pushed on Today: its own header instead of the bar.
    func reviewPage(_ title: String) -> some View {
        background(Theme.background)
            .practiceFonts()
            .navigationTitle(title)
            .navigationBarBackButtonHidden()
            #if os(iOS)
            .toolbarVisibility(.hidden, for: .navigationBar)
            #endif
            .hidesTabBarOnPhone()
    }
}
