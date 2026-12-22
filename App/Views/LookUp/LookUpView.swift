import SwiftData
import SwiftUI
import Translation
import LanguageCore
import GrammarKit
import LexiconKit
import PackKit
import PracticeKit

/// Look up's one page (HANDOFF.md 3.3): what was looked up lately, what practice showed the learner should
/// revisit and the lists to browse, or the answer to a search over all of it.
struct LookUpView: View {
    /// Beside the open page (iPad and Mac), where the page has no navigation bar of its own.
    let inColumn: Bool
    let selected: Route?

    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context
    @Environment(\.openRoute) private var openRoute
    @Query(sort: \LookupEntry.lookedUpAt, order: .reverse) private var history: [LookupEntry]
    @Query private var progress: [TextProgress]
    /// Watched so To revisit follows practice and "Got it".
    @Query private var drillLogs: [DrillLog]
    @Query private var dismissals: [RevisitDismissal]
    @State private var query = ""
    @State private var showsAllRevisits = false
    @State private var showsTranslation = false

    init(inColumn: Bool = false, selected: Route? = nil) {
        self.inColumn = inColumn
        self.selected = selected
    }

    private static let revisitLimit = 4
    private static let prompt = "Word, form or phrase"

    private var store: RememberStore { RememberStore(context: context, prefs: prefs, content: model.content) }

    var body: some View {
        page
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            #endif
            .translationPresentation(isPresented: $showsTranslation, text: query)
            #if DEBUG
            .task { if query.isEmpty, let q = UITestLaunch.query { query = q } }
            #endif
    }

    @ViewBuilder private var page: some View {
        if inColumn {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    PageTitle("Look up")
                    searchField
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                list
            }
            .background(Theme.background)
        } else {
            list
                .navigationTitle("Look up")
                .searchable(text: $query, prompt: Self.prompt)
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(Self.prompt, text: $query)
                .textFieldStyle(.plain)
                .accessibilityIdentifier("lookUp.search")
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, query.isEmpty ? 14 : 0)
        .frame(minHeight: 44)
        .background(Theme.controlSecondary, in: Capsule())
    }

    private var list: some View {
        List {
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                lately
                revisit
                browse
            } else {
                results(LookUpResults(query: query, model: model))
            }
        }
        .plainPage()
        .accessibilityIdentifier("lookUp")
    }

    // MARK: Home

    @ViewBuilder private var lately: some View {
        let lemmas = history.lemmas(in: model, limit: 8)
        if !lemmas.isEmpty {
            LabeledSection("Lately") {
                FlowLayout(spacing: 8) {
                    ForEach(lemmas) { lemma in
                        Button {
                            openRoute(.entry(lemma.id))
                        } label: {
                            Text(target: lemma.headword)
                                .font(.system(.body, design: .serif))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .background(Theme.controlSecondary, in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listRowSeparator(.hidden)
            }
        }
    }

    private var revisitItems: [RevisitItem] {
        _ = (drillLogs.count, dismissals.map(\.at))
        return store.revisitItems(language: model.language) { model.text($0) }
    }

    @ViewBuilder private var revisit: some View {
        let items = revisitItems
        if !items.isEmpty {
            LabeledSection("To revisit") {
                ForEach(showsAllRevisits ? items : Array(items.prefix(Self.revisitLimit))) { item in
                    row(item.route) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.example.attributed)
                                .font(.system(.body, design: .serif))
                                .foregroundStyle(Theme.ink)
                                .multilineTextAlignment(.leading)
                            Text("\(Text(item.title(in: model))), \(item.reason())")
                                .font(.subheadline)
                                .foregroundStyle(Color.secondary)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(.vertical, 6)
                    }
                }
                if items.count > Self.revisitLimit && !showsAllRevisits {
                    Button("All \(items.count) to revisit") { showsAllRevisits = true }
                        .buttonStyle(.plain)
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .listRowSeparator(.hidden)
                }
            }
        }
    }

    private var browse: some View {
        LabeledSection("Browse") {
            if model.hasDictionary {
                let verbs = history.lemmas(in: model, pos: "v", limit: 3)
                let examples = (verbs.isEmpty ? Array(model.commonIrregularVerbs.prefix(3)) : verbs).map(\.headword)
                link(.verbIndex, Text("Verbs"), Text(target: examples.joined(separator: ", ")).font(.system(.subheadline, design: .serif)))
                link(.grammarIndex, Text("Grammar"), Text("\(model.grammarTopics.count) topics"))
                if !model.phraseFunctions.isEmpty {
                    link(.phraseIndex, Text("Useful phrases"), Text("\(model.phraseFunctions.count) things to say"))
                }
            } else {
                Text("The dictionary isn't in this build. Run make content to build it.").foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Search

    @ViewBuilder private func results(_ results: LookUpResults) -> some View {
        if let answer = results.readings.first {
            self.answer(answer)
            let examples = model.examples(ofLemma: answer.lemma.id, form: answer.isVerbForm ? answer.formTag?.description : nil,
                                          read: progress.readTextIDs(in: model.language))
            if !examples.isEmpty {
                LabeledSection("In your texts") {
                    ForEach(examples) { example in
                        row(.page(example.textID)) { ExampleRow(example: example) }
                    }
                }
            }
            if results.readings.count > 1 {
                LabeledSection("Or it could be") {
                    ForEach(results.readings.dropFirst()) { otherReading($0) }
                }
            }
        }
        if !results.english.isEmpty {
            LabeledSection("In \(model.language.name)") {
                ForEach(results.english) { word($0) }
            }
        }
        if !results.functions.isEmpty {
            LabeledSection("Useful phrases") {
                ForEach(results.functions) { function in
                    row(.phrase(function.id)) { PhraseRow(function: function) }
                }
            }
        }
        if !results.topics.isEmpty {
            LabeledSection("Grammar") {
                ForEach(results.topics) { topic in
                    row(.grammar(topic.id)) { GrammarRow(topic: topic, showsSummary: true) }
                }
            }
        }
        if !results.texts.isEmpty {
            LabeledSection("Texts") {
                ForEach(results.texts) { entry in
                    link(.page(entry.id), Text(target: entry.text.title).font(.system(.body, design: .serif)), Text(entry.level))
                }
            }
        }
        if !results.suggestions.isEmpty {
            LabeledSection("Did you mean") {
                ForEach(results.suggestions) { word($0) }
            }
        }
        if let phrase = results.phrase {
            Button {
                showsTranslation = true
            } label: {
                Label("Translate “\(phrase)”", systemImage: "translate").frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .listRowSeparator(.hidden)
        } else if results.isEmpty {
            Text("Nothing found for “\(query)”.").foregroundStyle(.secondary).listRowSeparator(.hidden)
        }
    }

    /// What the learner typed, its meaning and analysis, then where to read more.
    private func answer(_ reading: Reading) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center) {
                    Text(target: reading.surface)
                        .font(.system(.largeTitle, design: .serif).weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Button {
                        model.speech.say(reading.surface)
                    } label: {
                        Image(systemName: "play.fill")
                            .foregroundStyle(Theme.ink)
                            .frame(width: 44, height: 44)
                            .background(Theme.controlSecondary, in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Play \(reading.surface)")
                }
                if !reading.lemma.firstGloss.isEmpty { Text(reading.lemma.firstGloss).font(.title3) }
                Text(target: reading.line).font(.subheadline).foregroundStyle(.secondary)
                if let composition = reading.composition {
                    Text(target: composition).font(.subheadline).foregroundStyle(.secondary)
                }
                if let item = reading.rememberItem(in: model) {
                    RememberButton(item: item, title: item.rowText(model: model).title,
                                   action: reading.isVerbForm ? "Remember this form" : "Remember this word")
                        .padding(.top, 8)
                }
            }
            .padding(.vertical, 8)
            .listRowSeparator(.hidden)
            .accessibilityIdentifier("lookUp.answer")
            link(reading.route, Text(target: reading.lemma.headword),
                 Text(reading.lemma.pos == "v" ? "the verb and its forms" : "the full entry"), lemmaID: reading.lemma.id)
            if let tag = reading.formTag, let topic = model.topic(teaching: tag.mood, tag.tense) {
                link(.grammar(topic.id), Text(topic.title), Text("when to use it"))
            }
        }
    }

    /// Another way to read what was typed.
    private func otherReading(_ reading: Reading) -> some View {
        HStack(alignment: .top, spacing: 8) {
            row(reading.route, lemmaID: reading.lemma.id, hasChevron: false) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(target: reading.lemma.headword).font(.system(.body, design: .serif).weight(.semibold))
                    Text(reading.lemma.firstGloss).font(.subheadline).lineLimit(2)
                    Text(target: reading.line).font(.subheadline).foregroundStyle(Color.secondary)
                }
                .multilineTextAlignment(.leading)
            }
            if let item = reading.rememberItem(in: model) {
                RememberButton(item: item, title: item.rowText(model: model).title)
            }
        }
    }

    private func word(_ lemma: LemmaSummary) -> some View {
        row(.entry(lemma.id), lemmaID: lemma.id) { LemmaRow(lemma: lemma) }
    }

    // MARK: Rows

    /// A row that names a page and says what is on it.
    private func link(_ route: Route, _ title: Text, _ detail: Text, lemmaID: String? = nil) -> some View {
        row(route, lemmaID: lemmaID) {
            HStack(spacing: 10) {
                title.fontWeight(.semibold).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                detail.font(.subheadline).foregroundStyle(Color.secondary).lineLimit(1)
            }
        }
    }

    /// A row that opens a page: pushed on the iPhone, in the detail column on the iPad and the Mac.
    /// - Parameter lemmaID: the word this looks up, for Lately.
    private func row(_ route: Route, lemmaID: String? = nil, hasChevron: Bool = true,
                     @ViewBuilder content: () -> some View) -> some View {
        Button {
            if let lemmaID { store.recordLookup(query: Normalizer.query(query), lemmaID: lemmaID) }
            openRoute(route)
        } label: {
            HStack(spacing: 10) {
                content()
                Spacer(minLength: 0)
                if hasChevron { RowChevron() }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(selected == route ? Theme.selectionFill : Color.clear)
    }
}

/// What a search finds: words, forms and English, grammar, useful phrases and the titles of texts.
@MainActor private struct LookUpResults {
    /// The ways to read what was typed.
    var readings: [Reading] = []
    /// Words with this in their English meaning.
    let english: [LemmaSummary]
    let topics: [GrammarTopicRow]
    let functions: [PhraseFunction]
    let texts: [PackText]
    /// Several words that aren't in the dictionary together, to translate.
    var phrase: String?
    /// Close spellings, only when nothing else matches.
    var suggestions: [LemmaSummary] = []

    private static let englishLimit = 5

    init(query: String, model: AppModel) {
        english = model.content?.englishMatches(query, limit: Self.englishLimit) ?? []
        topics = ReferenceSearch.topics(query, in: model.grammarTopics)
        functions = ReferenceSearch.functions(query, in: model.phraseFunctions)
        let needle = Normalizer.fold(Normalizer.query(query))
        texts = needle.count < 2 ? [] : model.library.entries.filter { Normalizer.fold($0.text.title).contains(needle) }
        switch model.lookup?.lookup(query) ?? .empty {
        case .readings(let found): readings = found
        case .phrase(let words): phrase = words
        case .suggestions(let close): if isEmpty { suggestions = close }
        case .empty: break
        }
    }

    var isEmpty: Bool {
        readings.isEmpty && english.isEmpty && topics.isEmpty && functions.isEmpty && texts.isEmpty && suggestions.isEmpty
    }
}

/// A sentence of a text that uses the word, with its translation.
private struct ExampleRow: View {
    let example: TextExample

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            CollectionSwatch(textID: example.textID).padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(example.attributed).font(.system(.body, design: .serif)).foregroundStyle(Theme.ink)
                Text(example.sentence.translation).font(.subheadline).foregroundStyle(Color.secondary)
            }
            .multilineTextAlignment(.leading)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}
