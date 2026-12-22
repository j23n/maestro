import LanguageCore
import LexiconKit
import PackKit

/// Checks the partner's lines against the dictionary, so that every word the learner can tap has an entry
/// and few are above the text's level (HANDOFF.md 3.12). The model never names entries: the app looks the
/// words up itself, as it does for a tap.
public struct ReplyCheck: Sendable {
    public struct Result: Sendable, Hashable {
        /// Words the dictionary doesn't have.
        public let unknown: [String]
        /// Words rarer than the level's core vocabulary that nobody has used yet.
        public let hard: [String]

        public init(unknown: [String], hard: [String]) {
            self.unknown = unknown
            self.hard = hard
        }

        /// One hard word is fine: a tap explains it.
        public var isFine: Bool { unknown.isEmpty && hard.count <= 1 }
    }

    let lookup: Lookup
    /// The last frequency rank of the level's core vocabulary (`coreRank` in content/<lang>/curriculum).
    let coreRank: Int
    /// The words of the text and the topic, names included. They were reviewed, so they always pass.
    private let reviewed: Set<String>
    /// Names the learner gave, as they wrote them.
    private var names: Set<String> = []
    private var familiar: Set<String>

    public init(lookup: Lookup, coreRank: Int, text: TalkText, topic: TalkTopic) {
        self.lookup = lookup
        self.coreRank = coreRank
        let lines = [text.title, text.body, topic.opening] + topic.points
        let words = lines.flatMap(Self.words(of:))
        reviewed = Set(words.map(Normalizer.query))
        familiar = Set(words.flatMap { lookup.readingsInText(of: $0).map(\.lemma.id) })
    }

    /// The partner may use the learner's own words back. One the dictionary lacks passes only when
    /// both write it with a capital, as a name (Kevin). Otherwise it is a typing mistake, which the partner
    /// shouldn't repeat; a keyboard gives it a capital at the start of a line, so the learner's isn't enough.
    public mutating func learnerSaid(_ line: String) {
        for word in Self.words(of: line) {
            let lemmas = lookup.readingsInText(of: word).map(\.lemma.id)
            familiar.formUnion(lemmas)
            if lemmas.isEmpty, word.first?.isUppercase == true { names.insert(word) }
        }
    }

    public func check(_ line: String) -> Result {
        var unknown: [String] = [], hard: [String] = []
        // Two forms of one rare word (gazza, gazze) are one hard word.
        var hardLemmas: Set<String> = []
        for word in Self.words(of: line) where !reviewed.contains(Normalizer.query(word)) && !names.contains(word) {
            let lemmas = lookup.readingsInText(of: word).map(\.lemma)
            if lemmas.isEmpty {
                if !unknown.contains(word) { unknown.append(word) }
            } else if !isName(word, lemmas), !lemmas.contains(where: { familiar.contains($0.id) || isCore($0) }) {
                if hardLemmas.isDisjoint(with: lemmas.map(\.id)) { hard.append(word) }
                hardLemmas.formUnion(lemmas.map(\.id))
            }
        }
        return Result(unknown: unknown, hard: hard)
    }

    private func isCore(_ lemma: LemmaSummary) -> Bool {
        lookup.content.frequencyRank(lemma.id).map { $0 <= coreRank } == true
    }

    /// Names of places and people have no rank worth checking. German nouns have a capital too, so there
    /// only a word that can be nothing else is a name.
    private func isName(_ word: String, _ lemmas: [LemmaSummary]) -> Bool {
        guard word.first?.isUppercase == true else { return false }
        return lookup.content.language == .de ? lemmas.allSatisfy { $0.pos == "propn" } : lemmas.contains { $0.pos == "propn" }
    }

    static func words(of line: String) -> [String] { line.words.map { String(line[$0]) } }
}

extension TalkConversation {
    public enum Verdict: Sendable, Hashable {
        case show(TalkReply)
        /// Ask the model once more, without these words.
        case askAgain(avoiding: [String])
        /// Nothing can be shown: the conversation ends here.
        case end
    }

    /// What to do with a reply. A second reply is shown even when it is a little hard, but never with a word
    /// the dictionary lacks, or empty: a line written for the topic takes its place. A reply to somebody in
    /// distress is in English and is shown whatever its words; when it has none, a fixed one takes its place.
    public func verdict(on reply: TalkReply, _ check: ReplyCheck.Result, isSecond: Bool) -> Verdict {
        let isEmpty = Self.isEmpty(reply.reply)
        if reply.concern { return .show(isEmpty ? Self.kindAnswer(meaning: reply.meaning) : reply) }
        if !isEmpty, check.isFine { return .show(reply) }
        if !isSecond { return .askAgain(avoiding: check.unknown + check.hard) }
        if !isEmpty, check.unknown.isEmpty { return .show(reply) }
        return fallback(for: reply).map(Verdict.show) ?? .end
    }

    /// What somebody in distress reads when the model wrote nothing.
    private static func kindAnswer(meaning: String) -> TalkReply {
        TalkReply(meaning: meaning, concern: true, needsHelp: false, point: "", reply: """
            I'm sorry, that sounds hard. Let's stop here. Please talk to someone you trust, and if you are in \
            danger, call your local emergency number.
            """)
    }

    /// The model wrote no words.
    private static func isEmpty(_ line: String) -> Bool { line.words.isEmpty }
}
