import Foundation

/// A topic to talk about after a text (HANDOFF.md 3.12). All of it is written and reviewed with the text:
/// the partner has a life of their own to talk from, and the points keep the conversation on one subject.
public struct TalkTopic: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    /// What the learner picks from, in English: "Games at home, with Giulia".
    public let title: String
    /// Who the partner is and what they know, in English. Only the model reads it.
    public let character: String
    /// The partner's first line.
    public let opening: String
    /// The questions the partner brings up, one at a time, in any order.
    public let points: [String]

    public init(id: String, title: String, character: String, opening: String, points: [String]) {
        self.id = id
        self.title = title
        self.character = character
        self.opening = opening
        self.points = points
    }
}

/// The text a conversation is about, as the model gets it.
public struct TalkText: Sendable, Hashable {
    public let title: String
    public let level: String
    public let body: String

    public init(title: String, level: String, body: String) {
        self.title = title
        self.level = level
        self.body = body
    }
}
