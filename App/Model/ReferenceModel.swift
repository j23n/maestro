import Foundation
import LanguageCore
import LexiconKit
import PackKit
import PracticeKit

/// What one text has for the Reference pages, worked out once.
struct TextReferences {
    /// Examples by grammar topic ID.
    let topics: [String: [TextExample]]
    /// Examples by communicative function ID.
    let functions: [String: [TextExample]]
    /// For each function, the functions of the lines that answer it.
    let following: [String: [String]]

    init(text: ReadingText, topics grammarTopics: [GrammarTopicRow]) {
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
    }
}

/// A grammar topic the learner has met in a text, with an example from it.
struct MetTopic: Identifiable {
    let topic: GrammarTopicRow
    let example: TextExample
    var id: String { topic.id }
}

/// What the Reference tab finds in the learner's texts (HANDOFF.md 3.3).
extension AppModel {
    static let examplesOnAPage = 8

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

    private func examples(read: [String], _ found: (TextReferences) -> [TextExample]?) -> [TextExample] {
        var out: [TextExample] = []
        let rest = entries.map(\.id).filter { !read.contains($0) }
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
        for entry in entries {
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
