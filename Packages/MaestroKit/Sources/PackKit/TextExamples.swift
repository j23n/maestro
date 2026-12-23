import Foundation
import LanguageCore

/// A sentence of a text that shows something, with the words that show it.
public struct TextExample: Sendable, Hashable, Identifiable {
    public let textID: String
    public let textTitle: String
    public let sentence: Sentence
    /// The words to mark, as UTF-16 ranges in the sentence; empty when the whole sentence is the example.
    public let ranges: [UTF16Range]

    public var id: String { "\(textID)#\(sentence.id)" }

    /// The first marked word alone, with the rest of its unit, for a list: "sono andata". An Italian word that
    /// opens the sentence loses its capital; a German one keeps it, since it may be a noun's.
    public var snippet: String {
        let words = firstUse.compactMap(sentence.text.substring).joined(separator: " ")
        guard ranges.first?.start == 0, Language.of(id: textID) != .de else { return words }
        return words.prefix(1).lowercased() + words.dropFirst()
    }

    /// The first marked range, and the marked ones in the same unit.
    private var firstUse: [UTF16Range] {
        guard let first = ranges.first else { return [] }
        guard let i = sentence.tokens.firstIndex(where: { $0.r == first }), let unit = sentence.unit(containing: i) else { return [first] }
        let members = Set(unit.tokens.filter(sentence.tokens.indices.contains).map { sentence.tokens[$0].r })
        return ranges.filter(members.contains)
    }

    public init(textID: String, textTitle: String, sentence: Sentence, ranges: [UTF16Range]) {
        self.textID = textID
        self.textTitle = textTitle
        self.sentence = sentence
        self.ranges = ranges
    }
}

/// A verb of a text, with a sentence that uses it.
public struct VerbInText: Sendable, Hashable, Identifiable {
    public let lemmaID: String
    public let form: String
    public let example: TextExample

    public var id: String { lemmaID }
}

/// What the reference pages find in the learner's texts (HANDOFF.md 3.3).
extension ReadingText {
    /// The sentences that use a grammar topic: words and units tagged with it, and verbs in the forms it
    /// teaches (`ind.impf`), since the packs only tag what a reader's tap should explain.
    public func examples(ofTopic topic: String, forms: Set<String>) -> [TextExample] {
        sentences.compactMap { sentence in
            let ranges = sentence.ranges(ofTopic: topic, forms: forms)
            return ranges.isEmpty ? nil : example(sentence, ranges)
        }
    }

    /// The sentences that use a word, or with a form tag, the word in that form.
    public func examples(ofLemma lemmaID: String, form: String? = nil) -> [TextExample] {
        sentences.compactMap { sentence in
            let ranges = sentence.ranges(ofLemma: lemmaID, form: form)
            return ranges.isEmpty ? nil : example(sentence, ranges)
        }
    }

    /// The text's verbs, each once with the use most worth a look: a form of `tenses` (`ind.impf`), then any other
    /// tense but the present, then the rest. The verbs are in that order too, then in the text's.
    public func verbExamples(tenses: Set<String>) -> [VerbInText] {
        var found: [String: (rank: Int, verb: VerbInText)] = [:]
        var order: [String] = []
        for sentence in sentences {
            for use in sentence.verbUses {
                guard let tag = FormTag(use.form) else { continue }
                let rank = if tenses.contains(tag.tenseKey) { 0 } else if tag.mood.isFinite && tag.tenseKey != "ind.pres" { 1 } else { 2 }
                if found[use.lemmaID] == nil { order.append(use.lemmaID) }
                if let best = found[use.lemmaID], best.rank <= rank { continue }
                found[use.lemmaID] = (rank, VerbInText(lemmaID: use.lemmaID, form: use.form, example: example(sentence, use.ranges)))
            }
        }
        let verbs = order.compactMap { found[$0] }
        return (0...2).flatMap { rank in verbs.filter { $0.rank == rank }.map(\.verb) }
    }

    /// The sentences in which someone does this, such as ordering.
    public func examples(ofFunction id: String) -> [TextExample] {
        sentences.filter { $0.fn?.contains(id) == true }.map { example($0, []) }
    }

    /// The functions of the next line of dialogue after each line with this one: what an order is met with.
    public func functions(after id: String) -> [String] {
        zip(blocks, blocks.dropFirst()).flatMap { block, next -> [String] in
            guard block.type == .dialogue, next.type == .dialogue, block.speaker != next.speaker,
                  block.sentences.contains(where: { $0.fn?.contains(id) == true }) else { return [] }
            return next.sentences.flatMap { $0.fn ?? [] }
        }
    }

    /// The dialogue line a sentence answers: the block before its own, when someone else says it.
    public func lineBefore(_ sentenceID: String) -> Block? {
        guard let i = blocks.firstIndex(where: { $0.sentences.contains { $0.id == sentenceID } }), i > 0 else { return nil }
        let own = blocks[i], previous = blocks[i - 1]
        guard own.type == .dialogue, previous.type == .dialogue, own.speaker != previous.speaker else { return nil }
        return previous
    }

    private func example(_ sentence: Sentence, _ ranges: [UTF16Range]) -> TextExample {
        TextExample(textID: id, textTitle: title, sentence: sentence, ranges: ranges)
    }
}

extension Sentence {
    /// The verbs in it, in order: one use for a compound tense, which leaves out its auxiliary.
    var verbUses: [(lemmaID: String, form: String, ranges: [UTF16Range])] {
        var found: [(start: Int, use: (lemmaID: String, form: String, ranges: [UTF16Range]))] = []
        var inUnit = Set<Int>()
        for unit in units ?? [] {
            guard let form = unit.form else { continue }
            let members = unit.tokens.filter(tokens.indices.contains).sorted()
            inUnit.formUnion(members)
            guard let first = members.first, let lemmaID = unit.lemmaID else { continue }
            found.append((first, (lemmaID, form, members.map { tokens[$0].r })))
        }
        for (i, token) in tokens.enumerated() where !inUnit.contains(i) {
            if let form = token.form, let lemmaID = token.lemmaID { found.append((i, (lemmaID, form, [token.r]))) }
        }
        return found.sorted { $0.start < $1.start }.map(\.use)
    }

    /// The words that use a grammar topic, in order.
    func ranges(ofTopic topic: String, forms: Set<String>) -> [UTF16Range] {
        var found = Set<Int>()
        var inVerbUnit = Set<Int>()
        for unit in units ?? [] {
            let members = unit.tokens.filter(tokens.indices.contains)
            if let tag = unit.form {
                inVerbUnit.formUnion(members)
                if Self.tense(of: tag, isIn: forms) { found.formUnion(members) }
            }
            if unit.grammar?.contains(topic) == true { found.formUnion(members) }
        }
        for (i, token) in tokens.enumerated() {
            if token.grammar?.contains(topic) == true { found.insert(i) }
            // The auxiliary of a compound tense is that tense, not a present of its own.
            if let tag = token.form, !inVerbUnit.contains(i), Self.tense(of: tag, isIn: forms) { found.insert(i) }
        }
        return found.sorted().map { tokens[$0].r }
    }

    /// The words that are a lemma, in order: tokens, contractions with a part that is, and units.
    func ranges(ofLemma lemmaID: String, form: String?) -> [UTF16Range] {
        var found = Set<Int>()
        for (i, token) in tokens.enumerated() {
            let uses = [(token.lemmaID, token.form)] + (token.parts ?? []).map { ($0.lemmaID, $0.form) }
            if uses.contains(where: { $0.0 == lemmaID && (form == nil || $0.1 == form) }) { found.insert(i) }
        }
        for unit in units ?? [] where unit.lemmaID == lemmaID && (form == nil || unit.form == form) {
            found.formUnion(unit.tokens.filter(tokens.indices.contains))
        }
        return found.sorted().map { tokens[$0].r }
    }

    private static func tense(of tag: String, isIn forms: Set<String>) -> Bool {
        FormTag(tag).map { forms.contains($0.tenseKey) } ?? false
    }

    /// The form tag of the verb at a range: its compound tense when it is part of one.
    public func formTag(at range: UTF16Range) -> String? {
        guard let i = tokens.firstIndex(where: { $0.r == range }) else { return nil }
        return unit(containing: i)?.form ?? tokens[i].form
    }
}
