import SwiftData
import SwiftUI
import LanguageCore
import GrammarKit
import LexiconKit
import PackKit
import PracticeKit

/// The Reference tab's one page (HANDOFF.md 3.3): a search over verbs, grammar and useful phrases, what
/// sessions showed the learner should revisit, and a way into each kind of page.
struct ReferenceHomeView: View {
    /// Beside the open page (iPad and Mac), where the page has no navigation bar of its own.
    let inColumn: Bool
    let selected: Route?

    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context
    @Environment(\.openRoute) private var openRoute
    @Query(sort: \LookupEntry.lookedUpAt, order: .reverse) private var history: [LookupEntry]
    @Query private var progress: [TextProgress]
    /// Watched so To revisit follows sessions and "Got it".
    @Query private var drillLogs: [DrillLog]
    @Query private var dismissals: [RevisitDismissal]
    @State private var query = ""
    @State private var showsAllRevisits = false

    init(inColumn: Bool = false, selected: Route? = nil) {
        self.inColumn = inColumn
        self.selected = selected
    }

    private static let revisitLimit = 4
    private static let prompt = "Verb form, topic or phrase"

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        page
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            #endif
            #if DEBUG
            .task { if query.isEmpty, let q = UITestLaunch.query { query = q } }
            #endif
    }

    @ViewBuilder private var page: some View {
        if inColumn {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Reference").font(.title.bold()).accessibilityAddTraits(.isHeader)
                    searchField
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                list
            }
            .background(Theme.background)
        } else {
            list
                .navigationTitle("Reference")
                .searchable(text: $query, prompt: Self.prompt)
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(Self.prompt, text: $query)
                .textFieldStyle(.plain)
                .accessibilityIdentifier("reference.search")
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
        .padding(.leading, 12)
        .padding(.trailing, query.isEmpty ? 12 : 0)
        .frame(minHeight: 44)
        .background(Theme.chip, in: RoundedRectangle(cornerRadius: 12))
    }

    private var list: some View {
        List {
            if isSearching {
                searchResults
            } else {
                let read = progress.readTextIDs(in: model.language)
                revisitSection
                verbsSection
                grammarSection(read: read)
                phrasesSection(read: read)
            }
        }
        .plainPage()
        .accessibilityIdentifier("reference")
    }

    // MARK: To revisit

    private var revisitItems: [RevisitItem] {
        _ = (drillLogs.count, dismissals.map(\.at))
        return RememberStore(context: context, prefs: prefs, content: model.content)
            .revisitItems(language: model.language) { model.text($0) }
    }

    @ViewBuilder private var revisitSection: some View {
        let items = revisitItems
        LabeledSection("To revisit") {
            if items.isEmpty {
                Text("Nothing right now. When you need a hint in a session, the sentence shows up here with the page that explains it.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            }
            ForEach(showsAllRevisits ? items : Array(items.prefix(Self.revisitLimit))) { item in
                row(item.route) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.example.attributed)
                            .font(Theme.readingFont(size: 19 * prefs.textScale))
                            .foregroundStyle(Theme.ink)
                        Text("\(Text(item.title(in: model)).fontWeight(.semibold).foregroundStyle(Theme.ink)) · \(item.reason())")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                }
            }
            if items.count > Self.revisitLimit && !showsAllRevisits {
                more("All \(items.count) to revisit") { showsAllRevisits = true }
            }
        }
    }

    // MARK: Verbs

    /// The verbs looked up last, or the most common irregular ones when there are none.
    private var verbs: [LemmaSummary] {
        var seen = Set<String>()
        var out: [LemmaSummary] = []
        for entry in history where entry.language == model.language.rawValue && seen.insert(entry.lemmaID).inserted {
            if let lemma = model.content?.lemma(entry.lemmaID), lemma.pos == "v" { out.append(lemma) }
            if out.count == 6 { break }
        }
        return out.isEmpty ? Array(model.commonIrregularVerbs.prefix(6)) : out
    }

    private var verbsSection: some View {
        LabeledSection("Verbs") {
            let shown = verbs
            if shown.isEmpty {
                Text("The dictionary isn't in this build.").foregroundStyle(.secondary)
            } else {
                Grid(horizontalSpacing: 20, verticalSpacing: 0) {
                    ForEach(Array(stride(from: 0, to: shown.count, by: 2)), id: \.self) { i in
                        GridRow {
                            verbCell(shown[i])
                            if i + 1 < shown.count { verbCell(shown[i + 1]) } else { Color.clear.frame(height: 1) }
                        }
                    }
                }
                .listRowSeparator(.hidden)
                more("Common irregular verbs") { openRoute(.verbIndex) }
            }
        }
    }

    /// A button, not a NavigationLink: the grid is one List row, and a row with several links
    /// pushes every one of them on a tap.
    private func verbCell(_ lemma: LemmaSummary) -> some View {
        Button {
            openRoute(.verb(lemmaID: lemma.id, formTag: nil))
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(target: lemma.headword)
                    .font(.system(.body, design: .serif).weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .layoutPriority(1)
                // Color.secondary: a borderless button draws plain .secondary in its tint.
                Text(lemma.firstGloss).font(.footnote).foregroundStyle(Color.secondary).lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
    }

    // MARK: Grammar and useful phrases

    @ViewBuilder private func grammarSection(read: [String]) -> some View {
        let met = model.metTopics(read: read).prefix(5)
        LabeledSection("Grammar") {
            if met.isEmpty {
                ForEach(model.grammarTopics.prefix(5)) { topic in
                    row(.grammar(topic.id)) { GrammarRow(topic: topic) }
                }
            } else {
                ForEach(met) { item in
                    row(.grammar(item.topic.id)) { GrammarRow(topic: item.topic, example: item.example) }
                }
            }
            more("All \(model.grammarTopics.count) topics") { openRoute(.grammarIndex) }
        }
    }

    @ViewBuilder private func phrasesSection(read: [String]) -> some View {
        if !model.phraseFunctions.isEmpty {
            let met = model.metFunctions(read: read)
            LabeledSection("Useful phrases") {
                ForEach((met.isEmpty ? model.phraseFunctions : met).prefix(4)) { function in
                    row(.phrase(function.id)) { PhraseRow(function: function) }
                }
                more("All \(model.phraseFunctions.count) things to say") { openRoute(.phraseIndex) }
            }
        }
    }

    // MARK: Search

    @ViewBuilder private var searchResults: some View {
        let topics = ReferenceSearch.topics(query, in: model.grammarTopics)
        let functions = ReferenceSearch.functions(query, in: model.phraseFunctions)
        let verbs = verbReadings(suggesting: topics.isEmpty && functions.isEmpty)
        if verbs.isEmpty && topics.isEmpty && functions.isEmpty {
            Text("Nothing found for “\(query)”. Search any verb form, a grammar topic or what you want to say.")
                .foregroundStyle(.secondary)
                .listRowSeparator(.hidden)
        }
        if !verbs.isEmpty {
            LabeledSection("Verbs") {
                ForEach(verbs) { reading in
                    row(.verb(lemmaID: reading.lemma.id, formTag: reading.formTag?.description)) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(target: reading.lemma.headword).font(.system(.body, design: .serif).weight(.semibold))
                                Text(reading.lemma.firstGloss).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                            }
                            if let form = reading.formLine {
                                Text("\(Text(target: reading.surface).font(.system(.subheadline, design: .serif))): \(form)")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        if !topics.isEmpty {
            LabeledSection("Grammar") {
                ForEach(topics) { topic in
                    row(.grammar(topic.id)) { GrammarRow(topic: topic, showsSummary: true) }
                }
            }
        }
        if !functions.isEmpty {
            LabeledSection("Useful phrases") {
                ForEach(functions) { function in
                    row(.phrase(function.id)) { PhraseRow(function: function) }
                }
            }
        }
    }

    /// The verbs the query is a form of; close spellings only when nothing else was found.
    private func verbReadings(suggesting: Bool) -> [Reading] {
        switch model.lookup?.lookup(query) ?? .empty {
        case .readings(let readings):
            return readings.filter { $0.lemma.pos == "v" }
        case .suggestions(let lemmas) where suggesting:
            return lemmas.filter { $0.pos == "v" }.map {
                Reading(lemma: $0, formTag: nil, genderNumber: nil, surface: $0.headword, via: .headword)
            }
        default:
            return []
        }
    }

    // MARK: Rows

    /// A row that opens a page: pushed on the iPhone, in the detail column on the iPad and the Mac.
    private func row(_ route: Route, @ViewBuilder content: () -> some View) -> some View {
        Button {
            openRoute(route)
        } label: {
            HStack(spacing: 10) {
                content()
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(selected == route ? Theme.selectionFill : Color.clear)
    }

    private func more(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowSeparator(.hidden)
    }
}

/// A grammar topic in a list, with an example of it from the learner's texts.
struct GrammarRow: View {
    let topic: GrammarTopicRow
    var example: TextExample? = nil
    var showsSummary = false
    /// Grey when the learner hasn't met it, in the list of every topic.
    var isDimmed = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(topic.title).foregroundStyle(isDimmed ? Color.secondary : Theme.ink)
                if showsSummary {
                    Text(markdown: topic.summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            if let example {
                Spacer(minLength: 0)
                Text(target: example.snippet)
                    .font(.system(.body, design: .serif))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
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
            Text(function.name).foregroundStyle(Theme.ink)
            if let phrase = function.phrases.first {
                Text(target: phrase.text)
                    .font(.system(.body, design: .serif))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
