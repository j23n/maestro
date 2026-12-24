import SwiftData
import SwiftUI
import Translation
import LanguageCore
import GrammarKit
import LexiconKit
import PackKit
import PracticeKit

/// Look up's one page (HANDOFF.md 3.3): the lists to browse, what the learner's latest texts use and what was looked
/// up lately, or the answer to a search over all of it.
struct LookUpView: View {
    /// The texts opened last, the latest first.
    let recent: [RecentText]
    /// Beside the open page (iPad and Mac), where the page has no navigation bar of its own.
    let inColumn: Bool
    let selected: Route?

    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context
    @Environment(\.openRoute) private var openRoute
    @Query(sort: \LookupEntry.lookedUpAt, order: .reverse) private var history: [LookupEntry]
    @Query private var progress: [TextProgress]
    @State private var query = ""
    @State private var showsTranslation = false

    init(recent: [RecentText], inColumn: Bool = false, selected: Route? = nil) {
        self.recent = recent
        self.inColumn = inColumn
        self.selected = selected
    }

    #if os(macOS)
    private static let margin: CGFloat = 16
    #else
    private static let margin: CGFloat = 20
    #endif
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

    /// The page has its own search field everywhere: since iOS 27 the system's stays hidden on a search tab,
    /// unless it brings up the keyboard over the page.
    @ViewBuilder private var page: some View {
        let page = VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                PageTitle("Look up")
                searchField
            }
            .padding(.horizontal, Self.margin)
            .padding(.vertical, 12)
            list
        }
        .background(Theme.background)
        if inColumn { page } else { page.ownTitle(Text("Look up")) }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondary).accessibilityHidden(true)
            TextField(Self.prompt, text: $query, prompt: .hint(Self.prompt))
                .textFieldStyle(.plain)
                .submitLabel(.search)
                .accessibilityIdentifier("lookUp.search")
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondary)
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
        .control()
    }

    private var list: some View {
        PlainList {
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                browse
                fromTexts
                lately
            } else {
                results(LookUpResults(query: query, model: model))
            }
        }
        .accessibilityIdentifier("lookUp")
        .scrollDismissesKeyboard(.interactively)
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
                                .font(.reading(.body))
                                .lineLimit(1)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .control()
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listRowSeparator(.hidden)
            }
        }
    }

    /// The texts opened last: rows beside the open page, or on the iPhone what the first one uses.
    @ViewBuilder private var fromTexts: some View {
        if let first = recent.first {
            LabeledSection("From your texts") {
                if inColumn {
                    ForEach(recent) { text in
                        row(.references(text.id)) { title(of: text) }
                    }
                } else {
                    let uses = model.uses(in: first.id)
                    title(of: first).listRowSeparator(.hidden, edges: .top)
                    if let topic = uses.topics.first {
                        row(.grammar(topic.id)) { UseText(name: Text(topic.topic.title), example: topic.example) }
                    }
                    if let verb = uses.verbs.first {
                        row(verb.route) { UseText(name: Text(target: verb.lemma.headword), example: verb.use.example) }
                    }
                    if let phrase = uses.functions.first {
                        row(.phrase(phrase.id)) { UseText(name: Text(phrase.function.name), example: phrase.example) }
                    }
                    if !uses.isEmpty {
                        row(.references(first.id), hasChevron: false) {
                            Text("All from this text").font(.ui(.body, .semibold)).foregroundStyle(Theme.ink)
                        }
                        .accessibilityIdentifier("lookUp.allFromText")
                    }
                }
            }
        }
    }

    @ViewBuilder private func title(of text: RecentText) -> some View {
        if let entry = model.library.entry(for: text.id) {
            HStack(spacing: 12) {
                TextArt(entry: entry, size: 38, limit: 1).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(target: entry.text.title).font(.ui(.body, .semibold)).foregroundStyle(Theme.ink)
                    Text(text.line).font(.ui(.subheadline)).foregroundStyle(Theme.secondary)
                }
                .multilineTextAlignment(.leading)
            }
            .padding(.vertical, 6)
            .accessibilityElement(children: .combine)
        }
    }

    private var browse: some View {
        LabeledSection("Browse") {
            if model.hasDictionary {
                let verbs = history.lemmas(in: model, pos: "v", limit: 3)
                let examples = (verbs.isEmpty ? Array(model.commonIrregularVerbs.prefix(3)) : verbs).map(\.headword)
                link(.verbIndex, Text("Verbs"), Text(target: examples.joined(separator: ", ")).font(.reading(.subheadline)))
                link(.grammarIndex, Text("Grammar"), Text("\(model.grammarTopics.count) topics"))
                if !model.phraseFunctions.isEmpty {
                    link(.phraseIndex, Text("Useful phrases"), Text("\(model.phraseFunctions.count) things to say"))
                }
            } else {
                Text("The dictionary isn't in this build. Run make content to build it.").foregroundStyle(Theme.secondary)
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
                    link(.page(entry.id), Text(target: entry.text.title).font(.reading(.body)), Text(entry.level))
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
                Label {
                    Text("Translate “\(phrase)”").font(.ui(.body))
                } icon: {
                    Image(systemName: "translate")
                }
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .listRowSeparator(.hidden)
        } else if results.isEmpty {
            Text("Nothing found for “\(query)”.").foregroundStyle(Theme.secondary).listRowSeparator(.hidden)
        }
    }

    /// What the learner typed, its meaning and analysis, then where to read more.
    private func answer(_ reading: Reading) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center) {
                    Text(target: reading.surface)
                        .font(.reading(.largeTitle, .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Button {
                        model.speech.say(reading.surface)
                    } label: {
                        Image(systemName: "play.fill")
                    }
                    .buttonStyle(RoundButtonStyle())
                    .accessibilityLabel("Play \(reading.surface)")
                }
                if !reading.lemma.firstGloss.isEmpty { Text(reading.lemma.firstGloss).font(.ui(.title3)) }
                Text(target: reading.line).font(.ui(.subheadline)).foregroundStyle(Theme.secondary)
                if let composition = reading.composition {
                    Text(target: composition).font(.ui(.subheadline)).foregroundStyle(Theme.secondary)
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
                    Text(target: reading.lemma.headword).font(.reading(.body, .semibold))
                    Text(reading.lemma.firstGloss).font(.ui(.subheadline)).lineLimit(2)
                    Text(target: reading.line).font(.ui(.subheadline)).foregroundStyle(Theme.secondary)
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
                // On the Mac, the list's font doesn't reach the text inside a button. A title with its own font keeps it.
                title.font(.ui(.body)).fontWeight(.semibold).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                detail.font(.ui(.subheadline)).foregroundStyle(Theme.secondary).lineLimit(1)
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
            SourceTile(textID: example.textID).padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(example.attributed).font(.reading(.body)).foregroundStyle(Theme.ink)
                Text(example.sentence.translation).font(.ui(.subheadline)).foregroundStyle(Theme.secondary)
            }
            .multilineTextAlignment(.leading)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}
