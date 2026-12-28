import LanguageCore

/// What the learner can talk about after a text (HANDOFF.md 3.12), from content/<lang>/talk/<text>.yaml.
public struct TextTalk: Codable, Sendable, Hashable {
    /// The last frequency rank of the core vocabulary of the text's level, which the partner's words are
    /// checked against.
    public let coreRank: Int
    public let topics: [TalkTopic]
}

/// A topic to talk about. All of it is written and reviewed with the text: the partner has a life of their
/// own to talk from, and the points keep the conversation on one subject.
public struct TalkTopic: Codable, Sendable, Hashable, Identifiable {
    /// The text's ID and a name, such as `natale-04.games`.
    public let id: String
    /// What the learner picks from, in English: "Games at home".
    public let title: String
    /// Who the learner talks to: somebody from the text, or somebody who knows the place.
    public let partner: String
    /// The partner's gender, which picks their voice.
    public let gender: SpeakerGender
    /// Who the partner is and what they know, in English. Only the model reads it.
    public let character: String
    /// The partner's first line.
    public let opening: String
    /// The questions the partner brings up, one at a time, in any order. The pipeline checks that there are
    /// enough for a conversation.
    public let points: [String]

    public init(id: String, title: String, partner: String, gender: SpeakerGender, character: String, opening: String,
                points: [String]) {
        self.id = id
        self.title = title
        self.partner = partner
        self.gender = gender
        self.character = character
        self.opening = opening
        self.points = points
    }
}
