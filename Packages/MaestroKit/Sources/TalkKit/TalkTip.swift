import LanguageCore

/// The tip under a learner's line (HANDOFF.md 3.12): the line as it should be. The model corrects it in one
/// request and judges the correction in a second, and a tip shows only when both agree. A wrong tip does
/// more harm than a missing one, because the learner can't tell.
public enum TalkTip {
    /// What the model fills in for the correction.
    public struct Correction: Codable, Sendable, Hashable {
        /// What the learner is trying to say, in English.
        public let meaning: String
        public let corrected: String

        public init(meaning: String, corrected: String) {
            self.meaning = meaning
            self.corrected = corrected
        }
    }

    /// What the model fills in when it judges the correction.
    public struct Judgment: Codable, Sendable, Hashable {
        public let sameMeaning: Bool
        public let correctAndNatural: Bool

        public init(sameMeaning: Bool, correctAndNatural: Bool) {
            self.sameMeaning = sameMeaning
            self.correctAndNatural = correctAndNatural
        }

        public var isGood: Bool { sameMeaning && correctAndNatural }
    }

    /// Whether the correction changes more than capitals, punctuation and accents, which a tip ignores. If
    /// not, there is nothing to judge or show.
    public static func changes(_ said: String, to corrected: String, in language: Language) -> Bool {
        let after = key(corrected, language)
        return !after.isEmpty && after != key(said, language)
    }

    /// The correction's words that the learner didn't write, in order: what a tip teaches.
    public static func newWords(in corrected: String, said: String, language: Language) -> [String] {
        var seen = Set(key(said, language))
        return corrected.words.map { String(corrected[$0]) }.filter { word in
            key(word, language).first.map { seen.insert($0).inserted } == true
        }
    }

    /// Italian without accents. German keeps its umlauts apart, since dropping one is often another word
    /// (hatte for hätte), but reads ae, oe and ue as umlauts.
    private static func key(_ line: String, _ language: Language) -> [String] {
        line.words.map { range in
            let word = Normalizer.query(String(line[range]))
            guard language == .de else { return Normalizer.fold(word) }
            return Normalizer.umlauts(word.replacingOccurrences(of: "ß", with: "ss"))
        }
    }

    // MARK: What the model is asked

    public static func correctionInstructions(in language: Language) -> String {
        """
        You are a careful \(language.name) teacher. You get a conversation and the learner's last message.
        - meaning: in English, what the learner is trying to say. They make typing errors, and the conversation \
        tells you what they mean.
        - corrected: the learner's message with every mistake in it repaired, so that it says exactly that \
        meaning: spelling, verb forms, auxiliaries, agreement, articles, cases, prepositions, word order and \
        English words. Change as few words as possible. If it is already correct, or you can't tell what they \
        mean, copy it exactly. Never answer the learner, and never make the message more elegant.

        \(examples(in: language))
        """
    }

    public static func judgmentInstructions(in language: Language) -> String {
        """
        You are a strict native speaker of \(language.name). A teacher has corrected a learner's message in a \
        conversation. Judge only the corrected version.
        - sameMeaning: true only if it says what the learner wanted to say at this point in the conversation.
        - correctAndNatural: true only if it has no mistake at all and a native speaker would say it like this \
        in this conversation.
        """
    }

    /// The prompt for the correction, and with `corrected` for judging it. `conversation` ends with the
    /// learner's line.
    public static func prompt(_ conversation: TalkConversation, corrected: String? = nil) -> String {
        guard let said = conversation.lines.last(where: { $0.speaker == .learner }) else { return "" }
        let prompt = """
            THE CONVERSATION
            \(conversation.transcript(partner: "Partner"))

            THE LEARNER'S LAST MESSAGE
            \(said.text)
            """
        return corrected.map { "\(prompt)\nCorrected version: \($0)" } ?? prompt
    }

    private static func examples(in language: Language) -> String {
        switch language {
        case .it:
            """
            Learner: Ieri ho uscito con Marco.
            Meaning: Yesterday I went out with Marco.
            Corrected: Ieri sono uscito con Marco.

            Learner: Ieri sera abbiamo visto un film.
            Meaning: Last night we watched a film.
            Corrected: Ieri sera abbiamo visto un film.

            Learner: cosa sinifica cartella
            Meaning: What does "cartella" mean?
            Corrected: Cosa significa cartella?

            Learner: Forse domani.
            Meaning: Maybe tomorrow.
            Corrected: Forse domani.

            Learner: Bevo sempre il milk.
            Meaning: I always drink milk.
            Corrected: Bevo sempre il latte.
            """
        case .de:
            """
            Learner: Er kommen morgen.
            Meaning: He is coming tomorrow.
            Corrected: Er kommt morgen.

            Learner: Wir waren gestern im Kino.
            Meaning: We were at the cinema yesterday.
            Corrected: Wir waren gestern im Kino.

            Learner: was bedeuted Gans
            Meaning: What does "Gans" mean?
            Corrected: Was bedeutet Gans?

            Learner: Vielleicht morgen.
            Meaning: Maybe tomorrow.
            Corrected: Vielleicht morgen.

            Learner: Ich trinke immer milk.
            Meaning: I always drink milk.
            Corrected: Ich trinke immer Milch.
            """
        }
    }
}
