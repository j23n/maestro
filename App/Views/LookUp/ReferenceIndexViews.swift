import SwiftData
import SwiftUI
import LexiconKit
import PackKit

/// Every grammar topic by level (HANDOFF.md 3.3). The ones the learner has met show an example.
struct GrammarIndexView: View {
    @Environment(AppModel.self) private var model
    @Query private var progress: [TextProgress]

    var body: some View {
        let met = Dictionary(model.metTopics(read: progress.readTextIDs(in: model.language)).map { ($0.id, $0.example) },
                             uniquingKeysWith: { a, _ in a })
        PlainList {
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
        PlainList {
            IndexIntro("What you want to say, and a common way to say it.")
            ForEach(situations, id: \.self) { situation in
                LabeledSection(situation) {
                    ForEach(model.phraseFunctions.filter { $0.situation == situation }) { function in
                        NavigationLink(value: Route.phrase(function.id)) { PhraseRow(function: function) }
                    }
                }
            }
        }
        .navigationTitle("Useful phrases")
        .indexTitle()
    }
}

/// The verbs looked up last, and the most used irregular ones.
struct VerbIndexView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \LookupEntry.lookedUpAt, order: .reverse) private var history: [LookupEntry]

    var body: some View {
        let lately = history.lemmas(in: model, pos: "v", limit: 8)
        PlainList {
            if !lately.isEmpty {
                LabeledSection("Lately") { rows(lately) }
            }
            LabeledSection("Common irregular verbs") { rows(model.commonIrregularVerbs) }
        }
        .navigationTitle("Verbs")
        .indexTitle()
    }

    private func rows(_ lemmas: [LemmaSummary]) -> some View {
        ForEach(lemmas) { lemma in
            NavigationLink(value: Route.verb(lemmaID: lemma.id, formTag: nil)) { LemmaRow(lemma: lemma) }
        }
    }
}

/// A grammar topic in a list, with an example of it from the learner's texts.
struct GrammarRow: View {
    let topic: GrammarTopicRow
    var example: TextExample? = nil
    var showsSummary = false
    /// Grey when the learner hasn't met it, in the list of every topic.
    var isDimmed = false
    @Environment(\.practiceFonts) private var fonts

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                // The list sets its rows' font, so Practise's size doesn't reach them.
                Text(topic.title).font(fonts.text()).foregroundStyle(isDimmed ? Theme.secondary : Theme.ink)
                if showsSummary {
                    Text(markdown: topic.summary).font(fonts.label()).foregroundStyle(Theme.secondary).lineLimit(2)
                }
            }
            if let example {
                Spacer(minLength: 0)
                Text(target: example.snippet)
                    .font(fonts.line)
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A communicative function in a list, with a common way to say it.
struct PhraseRow: View {
    let function: PhraseFunction

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // On the Mac, the list's font doesn't reach the text inside a link.
            Text(function.name).font(.ui(.body)).foregroundStyle(Theme.ink)
            if let phrase = function.phrases.first {
                Text(target: phrase.text)
                    .font(.reading(.body))
                    .foregroundStyle(Theme.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

struct LemmaRow: View {
    let lemma: LemmaSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(target: lemma.headword).font(.reading(.body, .semibold))
                Text(lemma.posLabel).font(.ui(.caption)).foregroundStyle(Theme.secondary)
            }
            if !lemma.firstGloss.isEmpty {
                Text(lemma.firstGloss).font(.ui(.subheadline)).foregroundStyle(Theme.secondary).lineLimit(2)
            }
        }
        .padding(.vertical, 2)
    }
}

private struct IndexIntro: View {
    let text: String
    @Environment(\.practiceFonts) private var fonts
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(fonts.label())
            .foregroundStyle(Theme.secondary)
            .listRowSeparator(.hidden)
    }
}

private extension View {
    /// The title in the bar, as on the pages: beside Look up's column a large one starts at the divider,
    /// left of the rows.
    func indexTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}
