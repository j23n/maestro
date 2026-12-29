import LanguageCore

/// Which grammar topics build on which, from the `prerequisites:` of the grammar pages
/// (`content/<lang>/grammar/`), for picking Today's lesson (HANDOFF.md 3.10).
public struct GrammarGraph: Sendable {
    public struct Topic: Sendable, Hashable {
        public let id: String
        public let level: Level
        /// Topics to know before this one.
        public let prerequisites: [String]

        public init(id: String, level: Level, prerequisites: [String] = []) {
            self.id = id
            self.level = level
            self.prerequisites = prerequisites
        }
    }

    private let topics: [String: Topic]

    public init(_ topics: [Topic]) {
        self.topics = Dictionary(topics.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// The topics to know before these that the learner doesn't know yet, and what those build on in turn.
    /// A topic counts as known when it's mastered or belongs to a level below the learner's.
    public func unmetPrerequisites(of introduced: [String], mastered: Set<String>, level: Level) -> Set<String> {
        var unmet = Set<String>()
        var waiting = introduced
        while let id = waiting.popLast() {
            for prerequisite in topics[id]?.prerequisites ?? [] where !unmet.contains(prerequisite) {
                guard let topic = topics[prerequisite], !mastered.contains(prerequisite), topic.level >= level else { continue }
                unmet.insert(prerequisite)
                waiting.append(prerequisite)
            }
        }
        // A text that introduces a topic can't wait for it.
        return unmet.subtracting(introduced)
    }
}
