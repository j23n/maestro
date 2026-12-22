import Foundation
import NaturalLanguage
import Observation
import LanguageCore
import LexiconKit
import GrammarKit
import PackKit

/// One language's read-only content (HANDOFF.md 5.3): its bundled dictionary database and text
/// packs, from `Content/<lang>/`, plus the services on top of them.
struct LanguageContent {
    let language: Language
    let content: ContentDatabase?
    let lookup: Lookup?
    let conjugator: Conjugator?
    let library: PackLibrary
    let textLemmas: [String: [String: Int]]
    let grammarTopics: [GrammarTopicRow]
    let phraseFunctions: [PhraseFunction]
    let contentVersion: String

    init(language: Language, directory: URL?) {
        var db: ContentDatabase?
        if let directory {
            let path = directory.appendingPathComponent("content.sqlite").path
            if FileManager.default.fileExists(atPath: path) {
                db = try? ContentDatabase(path: path)
            }
        }
        self.language = language
        content = db
        lookup = db.map { Lookup(content: $0, lemmatizer: AppModel.taggerLemma(language)) }
        conjugator = db.map { Conjugator(content: $0) }
        grammarTopics = db?.grammarTopics() ?? []
        phraseFunctions = db?.phraseFunctions() ?? []
        // The bundled packs. Downloaded ones will be a second source.
        library = PackLibrary(sources: directory.map { [FolderPackSource(directory: $0.appendingPathComponent("packs"))] } ?? [],
                              topics: db == nil ? nil : Set(grammarTopics.map(\.id)))
        textLemmas = library.lemmaCounts
        contentVersion = db?.meta("content_version") ?? "none"
    }
}

/// The read-only content the app is built around, for the active language: the bundled dictionary
/// database and the text packs, plus the services on top of them. Learner data lives in SwiftData
/// (RememberStore).
@MainActor @Observable final class AppModel {
    let prefs: Preferences
    let speech = SpeechPlayer()
    /// Languages whose content is in the bundle, in Language order. The language choice only
    /// appears when there is more than one.
    let languages: [Language]
    /// The active language's content.
    private(set) var current: LanguageContent

    /// Set to jump to a tab from elsewhere (onboarding, a widget later).
    var selectedTab: AppTab = .read

    private let contentRoot: URL?
    @ObservationIgnored private var loaded: [Language: LanguageContent] = [:]
    private var textCache: [String: ReadingText] = [:]
    @ObservationIgnored private var referenceCache: [String: TextReferences] = [:]

    /// - Parameter contentRoot: the folder holding one folder per language (`it/content.sqlite`, `it/packs/`).
    init(contentRoot: URL? = AppModel.bundledContentRoot, prefs: Preferences = Preferences()) {
        self.prefs = prefs
        self.contentRoot = contentRoot
        let bundled = Language.allCases.filter { language in
            guard let root = contentRoot else { return false }
            let db = root.appendingPathComponent(language.rawValue).appendingPathComponent("content.sqlite")
            return FileManager.default.fileExists(atPath: db.path)
        }
        let available = bundled.isEmpty ? [Language.it] : bundled
        let start = available.contains(prefs.language) ? prefs.language : available[0]
        let content = LanguageContent(language: start, directory: contentRoot?.appendingPathComponent(start.rawValue))
        languages = available
        current = content
        loaded[start] = content
        TargetLanguage.current = start
        speech.language = start
        if prefs.language != start { prefs.language = start }
        saveBaseline()
    }

    /// The bundle's content folder, `Content/`, with one folder per language (HANDOFF.md 5.3).
    static var bundledContentRoot: URL? {
        Bundle.main.url(forResource: "Content", withExtension: nil)
    }

    /// The language the learner is studying now.
    var language: Language { current.language }

    /// Switches every tab to another language. Its content loads on first use and stays loaded.
    func activate(_ language: Language) {
        guard languages.contains(language), language != current.language else { return }
        let next = loaded[language]
            ?? LanguageContent(language: language, directory: contentRoot?.appendingPathComponent(language.rawValue))
        loaded[language] = next
        TargetLanguage.current = language
        speech.language = language
        current = next
        prefs.language = language
        saveBaseline()
    }

    var content: ContentDatabase? { current.content }
    var lookup: Lookup? { current.lookup }
    var conjugator: Conjugator? { current.conjugator }
    var library: PackLibrary { current.library }
    var textLemmas: [String: [String: Int]] { current.textLemmas }
    var grammarTopics: [GrammarTopicRow] { current.grammarTopics }
    /// Communicative functions and ways to say them, the Reference tab's useful phrases.
    var phraseFunctions: [PhraseFunction] { current.phraseFunctions }
    var contentVersion: String { current.contentVersion }

    var hasDictionary: Bool { content != nil }

    func text(_ id: String) -> ReadingText? {
        if let cached = textCache[id] { return cached }
        guard let text = try? library.load(id) else { return nil }
        textCache[id] = text
        return text
    }

    /// Where a text of the active language uses the grammar topics and communicative functions.
    func references(in textID: String) -> TextReferences? {
        if let cached = referenceCache[textID] { return cached }
        guard let text = text(textID) else { return nil }
        let references = TextReferences(text: text, topics: grammarTopics)
        referenceCache[textID] = references
        return references
    }

    /// Every text in the library, with its level, for lists.
    var entries: [LibraryEntry] {
        library.entries.map(LibraryEntry.init)
    }

    /// Texts that only a newer version of the app can show.
    var entriesNeedingUpdate: [LibraryEntry] {
        library.needsUpdate.map(LibraryEntry.init)
    }

    /// The texts released since the learner started that are still new, newest release first, and what
    /// their releases say about them.
    func news(opened: Set<String>, on date: Date = .now) -> (texts: [LibraryEntry], notes: [String]) {
        let news = PackNews(baseline: prefs.packBaseline(for: language) ?? [:])
        let fresh = library.entries.filter { !opened.contains($0.id) && news.isNew($0, on: date) }
            .compactMap { entry in
                entry.pack.releases.first { $0.version == entry.text.since }.map { (entry: entry, release: $0) }
            }
            .sorted { $0.release.date > $1.release.date }
        var notes: [String] = []
        for item in fresh where !notes.contains(item.release.note) && !item.release.note.isEmpty {
            notes.append(item.release.note)
        }
        return (fresh.map { LibraryEntry($0.entry) }, notes)
    }

    /// Every pack release, newest first, for What's new.
    var releases: [PackRelease] {
        library.packs.flatMap { pack in
            pack.releases.map { release in
                PackRelease(pack: pack, release: release,
                            titles: library.entries.filter { $0.pack.id == pack.id && $0.text.since == release.version }
                                .map(\.text.title))
            }
        }
        .sorted { ($1.release.date, $0.pack.title) < ($0.release.date, $1.pack.title) }
    }

    /// The first time a language opens on this device, remembers the pack versions it opened with, so
    /// that only later releases count as new.
    private func saveBaseline() {
        guard prefs.packBaseline(for: language) == nil, !library.packs.isEmpty else { return }
        prefs.setPackBaseline(PackNews.firstBaseline(for: library, usedBefore: prefs.usedBeforeBaselines), for: language)
    }

    /// IDs of the texts for this time of year, such as the winter texts in December.
    func featuredIDs(on date: Date = .now) -> Set<String> {
        Set(library.featured(on: date).map(\.text.id))
    }

    /// The grammar topics a text introduces, from its pack's manifest.
    func introduces(_ id: String) -> [String] {
        library.entry(for: id)?.text.grammar?.introduces ?? []
    }

    func grammarTopic(_ id: String) -> GrammarTopicRow? {
        grammarTopics.first { $0.id == id } ?? content?.grammarTopic(id)
    }

    func grammarTitle(_ id: String) -> String {
        grammarTopic(id)?.title ?? id.replacingOccurrences(of: "-", with: " ").capitalized
    }

    /// NLTagger's lemma in the given language, the cascade's last resort before fuzzy matching
    /// (HANDOFF.md 3.2).
    nonisolated static func taggerLemma(_ language: Language) -> @Sendable (String) -> String? {
        let nlLanguage = NLLanguage(rawValue: language.rawValue)
        return { word in
            let tagger = NLTagger(tagSchemes: [.lemma])
            tagger.string = word
            tagger.setLanguage(nlLanguage, range: word.startIndex..<word.endIndex)
            let (tag, _) = tagger.tag(at: word.startIndex, unit: .word, scheme: .lemma)
            // German nouns keep their capital; Italian lemmas are lower case.
            return language == .de ? tag?.rawValue : tag?.rawValue.lowercased()
        }
    }
}

struct LibraryEntry: Identifiable, Hashable {
    let id: String
    let title: String
    let level: String
    let collection: String
    let words: Int
    let order: Int
    /// Not yet reviewed by a native speaker.
    let isDraft: Bool
    /// In a pack release. Only builds for testing hold texts that aren't (HANDOFF.md 6.3).
    let isReleased: Bool

    init(_ item: PackText) {
        id = item.id
        title = item.text.title
        level = item.level
        collection = item.pack.title
        words = item.text.words
        order = item.text.order
        isDraft = item.text.isDraft
        isReleased = item.text.isReleased
    }
}

/// A pack's release, as What's new lists it.
struct PackRelease: Identifiable {
    let pack: PackManifest
    let release: PackManifest.Release
    /// The titles of the texts it added.
    let titles: [String]

    var id: String { "\(pack.id)#\(release.version)" }
}

enum AppTab: Hashable {
    case read, dictionary, reference, remember, listen, settings
}

/// Places a NavigationStack can go.
enum Route: Hashable {
    /// A text's page, with its steps.
    case page(String)
    /// The reader.
    case text(String)
    case listen(String)
    case practice(String)
    case entry(String)
    case verb(lemmaID: String, formTag: String?)
    /// The common irregular verbs.
    case verbIndex
    case grammar(String)
    case grammarIndex
    /// Ways to say something, by communicative function ID.
    case phrase(String)
    case phraseIndex
    case settings
    case whatsNew
}
