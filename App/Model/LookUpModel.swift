import Foundation
import LanguageCore
import LexiconKit
import PackKit
import PracticeKit

/// What one text has for the reference pages, worked out once.
struct TextReferences {
    /// Examples by grammar topic ID.
    let topics: [String: [TextExample]]
    /// Examples by communicative function ID.
    let functions: [String: [TextExample]]
    /// For each function, the functions of the lines that answer it.
    let following: [String: [String]]
    /// Each of its verbs once, those in a form the text introduces first.
    let verbs: [VerbInText]

    init(text: ReadingText, topics grammarTopics: [GrammarTopicRow], introduces: [String]) {
        var topics: [String: [TextExample]] = [:]
        for topic in grammarTopics {
            let found = text.examples(ofTopic: topic.id, forms: topic.forms)
            if !found.isEmpty { topics[topic.id] = found }
        }
        self.topics = topics
        var functions: [String: [TextExample]] = [:]
        var following: [String: [String]] = [:]
        for id in Set(text.sentences.flatMap { $0.fn ?? [] }) {
            functions[id] = text.examples(ofFunction: id)
            following[id] = text.functions(after: id)
        }
        self.functions = functions
        self.following = following
        verbs = text.verbExamples(tenses: grammarTopics.filter { introduces.contains($0.id) }.reduce(into: []) { $0.formUnion($1.forms) })
    }
}

/// A grammar topic the learner has met in a text, with an example from it.
struct MetTopic: Identifiable {
    let topic: GrammarTopicRow
    let example: TextExample
    var id: String { topic.id }
}

/// The reference pages one text leads to, each with its own sentence.
struct TextUses {
    struct Verb: Identifiable {
        let lemma: LemmaSummary
        let use: VerbInText
        var id: String { lemma.id }
        var route: Route { .verb(lemmaID: lemma.id, formTag: use.form) }
    }

    struct Function: Identifiable {
        let function: PhraseFunction
        let example: TextExample
        var id: String { function.id }
    }

    let topics: [MetTopic]
    let verbs: [Verb]
    let functions: [Function]

    var isEmpty: Bool { topics.isEmpty && verbs.isEmpty && functions.isEmpty }
}

/// What Look up finds in the learner's texts (HANDOFF.md 3.3).
extension AppModel {
    static let examplesOnAPage = 8
    static let examplesOfAWord = 4
    /// How many of a common word's texts are looked through, since search does it at every letter.
    private static let textsSearched = 12

    func phraseFunction(_ id: String) -> PhraseFunction? { phraseFunctions.first { $0.id == id } }

    /// The topic that teaches a tense, for a verb table's "When to use it".
    func topic(teaching mood: Mood, _ tense: Tense) -> GrammarTopicRow? {
        grammarTopics.first { $0.teaches(mood, tense) }
    }

    /// Examples of a topic, from the texts the learner read first.
    func examples(ofTopic id: String, read: [String]) -> [TextExample] {
        examples(read: read) { $0.topics[id] }
    }

    func examples(ofFunction id: String, read: [String]) -> [TextExample] {
        examples(read: read) { $0.functions[id] }
    }

    /// Sentences that use a word, in the form given when a text has it, from the texts the learner read first.
    func examples(ofLemma id: String, form: String?, read: [String]) -> [TextExample] {
        let using = library.texts(using: id)
        let texts = (read.filter(using.contains) + using.filter { !read.contains($0) }).prefix(Self.textsSearched)
        func found(_ form: String?) -> [TextExample] {
            var out: [TextExample] = []
            for textID in texts where out.count < Self.examplesOfAWord {
                out += text(textID)?.examples(ofLemma: id, form: form) ?? []
            }
            return Array(out.prefix(Self.examplesOfAWord))
        }
        let exact = form.map { found($0) } ?? []
        return exact.isEmpty ? found(nil) : exact
    }

    private func examples(read: [String], _ found: (TextReferences) -> [TextExample]?) -> [TextExample] {
        var out: [TextExample] = []
        let rest = library.entries.map(\.id).filter { !read.contains($0) }
        for id in read + rest {
            guard let references = references(in: id) else { continue }
            out += found(references) ?? []
            if out.count >= Self.examplesOnAPage { break }
        }
        return Array(out.prefix(Self.examplesOnAPage))
    }

    /// What people say next in the texts' conversations, the most common first. It goes through every text,
    /// so it lets the screen draw between them.
    func functions(after id: String) async -> [PhraseFunction] {
        var counts: [String: Int] = [:]
        for entry in library.entries {
            await Task.yield()
            if Task.isCancelled { return [] }
            for next in references(in: entry.id)?.following[id] ?? [] where next != id { counts[next, default: 0] += 1 }
        }
        return phraseFunctions.filter { counts[$0.id] != nil }
            .sorted { (counts[$0.id] ?? 0) > (counts[$1.id] ?? 0) }
            .prefix(4).map { $0 }
    }

    /// The topics the learner has met, each with an example: those of the latest text first, and in a text
    /// the ones it introduces, then the more advanced.
    func metTopics(read: [String]) -> [MetTopic] {
        var seen = Set<String>()
        var out: [MetTopic] = []
        for id in read {
            guard let references = references(in: id) else { continue }
            let introduced = Set(introduces(id))
            let found = Array(grammarTopics.reversed())
            for topic in found.filter({ introduced.contains($0.id) }) + found.filter({ !introduced.contains($0.id) }) {
                if let example = references.topics[topic.id]?.first, seen.insert(topic.id).inserted {
                    out.append(MetTopic(topic: topic, example: example))
                }
            }
        }
        return out
    }

    /// The functions of the texts the learner read, those of the latest text first.
    func metFunctions(read: [String]) -> [PhraseFunction] {
        var seen = Set<String>()
        return read.flatMap { id in
            phraseFunctions.filter { references(in: id)?.functions[$0.id] != nil && seen.insert($0.id).inserted }
        }
    }

    /// What a text uses, the most worth a look first (HANDOFF.md 3.3).
    func uses(in textID: String) -> TextUses {
        let references = references(in: textID)
        return TextUses(
            topics: metTopics(read: [textID]),
            verbs: (references?.verbs ?? []).compactMap { use in content?.lemma(use.lemmaID).map { .init(lemma: $0, use: use) } },
            functions: phraseFunctions.compactMap { function in
                references?.functions[function.id]?.first.map { .init(function: function, example: $0) }
            })
    }

    /// The most used irregular verbs, for a learner who hasn't looked any up.
    var commonIrregularVerbs: [LemmaSummary] {
        let headwords = switch language {
        case .it: ["essere", "avere", "andare", "fare", "venire", "volere", "dire", "stare", "dare", "potere", "dovere",
                   "sapere", "uscire", "bere", "vedere", "prendere", "mettere", "rimanere", "tenere", "scegliere"]
        case .de: ["sein", "haben", "gehen", "werden", "kommen", "wollen", "können", "müssen", "fahren", "sehen", "geben",
                   "nehmen", "sprechen", "lesen", "essen", "schlafen", "finden", "bleiben", "wissen", "bringen"]
        }
        return headwords.compactMap { headword in
            content?.lemmas(headword: headword).first { $0.pos == "v" }
        }
    }
}

extension [TextProgress] {
    /// The active language's texts the learner has read, or most of one, the latest first.
    @MainActor func readTextIDs(in language: Language) -> [String] {
        var seen = Set<String>()
        return filter { $0.language == language.rawValue && ($0.finishedAt != nil || $0.maxFractionRead >= 0.5) }
            .sorted { $0.updatedAt > $1.updatedAt }
            .map(\.textID)
            .filter { seen.insert($0).inserted }
    }
}

extension [LookupEntry] {
    /// The words looked up last in the active language, each once.
    @MainActor func lemmas(in model: AppModel, pos: String? = nil, limit: Int) -> [LemmaSummary] {
        var seen = Set<String>()
        var out: [LemmaSummary] = []
        for entry in self where entry.language == model.language.rawValue && seen.insert(entry.lemmaID).inserted {
            if let lemma = model.content?.lemma(entry.lemmaID), pos == nil || lemma.pos == pos { out.append(lemma) }
            if out.count == limit { break }
        }
        return out
    }
}

extension Reading {
    /// The verb's page for a verb, else the word's entry.
    var route: Route {
        lemma.pos == "v" ? .verb(lemmaID: lemma.id, formTag: formTag?.description) : .entry(lemma.id)
    }

    /// Whether the form itself is worth a card: any of a verb's but its infinitive.
    var isVerbForm: Bool {
        guard let formTag, lemma.pos == "v" else { return false }
        return !(formTag.mood == .inf && formTag.tense == .pres)
    }

    /// The verb form for a conjugated verb, otherwise the word in its first sense.
    @MainActor func rememberItem(in model: AppModel) -> RememberItem? {
        if isVerbForm, let formTag {
            return .verbForm(lemmaID: lemma.id, formTag: formTag.description, surface: surface)
        }
        guard let sense = model.content?.entry(lemma.id)?.senses.first(where: { !$0.retired }) else { return nil }
        let word = RememberItem.word(lemmaID: lemma.id, senseID: sense.id, surface: lemma.headword)
        guard let example = sense.examples.first else { return word }
        return word.inSentence(textID: "", sentenceID: "", text: example.italian, translation: example.english ?? "", ranges: [])
    }

    /// "andare, indicativo imperfetto, noi", or a headword's part of speech.
    var line: String {
        formLine.map { "\(lemma.headword), \($0.replacing(" · ", with: ", "))" } ?? lemma.posLabel
    }

    /// How the typed word is put together: "dammelo = dai + mi + lo".
    var composition: String? {
        switch via {
        case .clitics(let base, let clitics): "\(surface) = \(([base] + clitics).joined(separator: " + "))"
        case .contraction(let parts), .compound(let parts): "\(surface) = \(parts.joined(separator: " + "))"
        default: nil
        }
    }
}

extension RevisitItem {
    /// "Imperfetto", "andare, presente", "Ordering food or drink".
    @MainActor func title(in model: AppModel) -> AttributedString {
        switch page {
        case .grammar(let id):
            return AttributedString(model.grammarTitle(id))
        case .verb(let lemmaID, _):
            let headword = LemmaID.headword(of: lemmaID)
            guard let tag = formTag.flatMap(FormTag.init) else { return AttributedString(target: headword) }
            let language = Language.of(id: lemmaID) ?? .it
            let tense = tag.mood == .ind ? tag.tense.name(in: tag.mood, language: language) : tag.shortTenseLabel(in: language)
            return AttributedString(target: "\(headword), \(tense)")
        case .function(let id):
            return AttributedString(model.phraseFunction(id)?.name ?? id)
        }
    }

    var route: Route {
        switch page {
        case .grammar(let id): .grammar(id)
        case .verb(let lemmaID, _): .verb(lemmaID: lemmaID, formTag: formTag)
        case .function(let id): .phrase(id)
        }
    }
}
