import SwiftData
import SwiftUI
import LexiconKit

/// Every grammar topic by level (HANDOFF.md 3.3). The ones the learner has met show an example.
struct GrammarIndexView: View {
    @Environment(AppModel.self) private var model
    @Query private var progress: [TextProgress]

    var body: some View {
        let met = Dictionary(model.metTopics(read: progress.readTextIDs(in: model.language)).map { ($0.id, $0.example) },
                             uniquingKeysWith: { a, _ in a })
        List {
            IndexIntro("Topics you've met in your texts show an example from them.")
            ForEach(["A1", "A2", "B1", "B2"], id: \.self) { level in
                let topics = model.grammarTopics.filter { $0.level == level }
                if !topics.isEmpty {
                    LabeledSection(level) {
                        ForEach(topics) { topic in
                            NavigationLink(value: Route.grammar(topic.id)) {
                                GrammarRow(topic: topic, example: met[topic.id], isDimmed: met[topic.id] == nil)
                            }
                        }
                    }
                }
            }
        }
        .plainPage()
        .navigationTitle("Grammar")
        .indexTitle()
    }
}

/// Every communicative function, by situation, with a common way to say it.
struct PhraseIndexView: View {
    @Environment(AppModel.self) private var model

    private var situations: [String] {
        var seen = Set<String>()
        return model.phraseFunctions.map(\.situation).filter { seen.insert($0).inserted }
    }

    var body: some View {
        List {
            IndexIntro("What you want to say, and a common way to say it.")
            ForEach(situations, id: \.self) { situation in
                LabeledSection(situation) {
                    ForEach(model.phraseFunctions.filter { $0.situation == situation }) { function in
                        NavigationLink(value: Route.phrase(function.id)) { PhraseRow(function: function) }
                    }
                }
            }
        }
        .plainPage()
        .navigationTitle("Useful phrases")
        .indexTitle()
    }
}

/// The most used irregular verbs.
struct VerbIndexView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List(model.commonIrregularVerbs) { lemma in
            NavigationLink(value: Route.verb(lemmaID: lemma.id, formTag: nil)) { LemmaRow(lemma: lemma) }
        }
        .plainPage()
        .navigationTitle("Common irregular verbs")
        .indexTitle()
    }
}

private struct IndexIntro: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .listRowSeparator(.hidden)
    }
}

private extension View {
    /// The title in the bar, as on the pages: beside the Reference column a large one starts at the divider,
    /// left of the rows.
    func indexTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}
