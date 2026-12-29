import Foundation
import LanguageCore

/// A grammar topic with its prerequisites, for prerequisite-aware recommendations.
public struct GrammarNode: Sendable, Hashable {
    public let id: String
    public let level: Level
    public let order: Int
    /// Topics that should be understood before this one.
    public let prerequisites: [String]

    public init(id: String, level: Level, order: Int, prerequisites: [String] = []) {
        self.id = id
        self.level = level
        self.order = order
        self.prerequisites = prerequisites
    }
}

/// The grammar prerequisite graph for a language. Built from the level and order of each topic in
/// `content/<lang>/grammar/` and the pedagogical dependencies between them.
public struct GrammarGraph: Sendable {
    public let nodes: [String: GrammarNode]

    public init(nodes: [String: GrammarNode]) {
        self.nodes = nodes
    }

    /// The Italian graph, from `content/it/grammar/*.md` frontmatter (level, order) and the
    /// dependencies between tenses and constructions.
    public static let italian = GrammarGraph(nodes: [
        "articles": GrammarNode(id: "articles", level: .a1, order: 10),
        "presente-indicativo": GrammarNode(id: "presente-indicativo", level: .a1, order: 20),
        "preposition-contractions": GrammarNode(id: "preposition-contractions", level: .a1, order: 30, prerequisites: ["articles"]),
        "direct-object-pronouns": GrammarNode(id: "direct-object-pronouns", level: .a2, order: 35, prerequisites: ["presente-indicativo"]),
        "passato-prossimo": GrammarNode(id: "passato-prossimo", level: .a2, order: 40, prerequisites: ["presente-indicativo"]),
        "imperfetto": GrammarNode(id: "imperfetto", level: .a2, order: 50, prerequisites: ["presente-indicativo"]),
        "reflexive-verbs": GrammarNode(id: "reflexive-verbs", level: .a2, order: 55, prerequisites: ["presente-indicativo"]),
        "imperativo": GrammarNode(id: "imperativo", level: .a2, order: 60, prerequisites: ["presente-indicativo"]),
        "trapassato-prossimo": GrammarNode(id: "trapassato-prossimo", level: .b1, order: 70, prerequisites: ["passato-prossimo", "imperfetto"]),
        "futuro-semplice": GrammarNode(id: "futuro-semplice", level: .a2, order: 80, prerequisites: ["presente-indicativo"]),
        "passato-remoto": GrammarNode(id: "passato-remoto", level: .b1, order: 90, prerequisites: ["passato-prossimo"]),
        "condizionale-presente": GrammarNode(id: "condizionale-presente", level: .b1, order: 100, prerequisites: ["futuro-semplice"]),
        "condizionale-passato": GrammarNode(id: "condizionale-passato", level: .b2, order: 110, prerequisites: ["condizionale-presente", "passato-prossimo"]),
        "future-in-the-past": GrammarNode(id: "future-in-the-past", level: .b2, order: 120, prerequisites: ["condizionale-presente"]),
        "congiuntivo-presente": GrammarNode(id: "congiuntivo-presente", level: .b1, order: 130, prerequisites: ["presente-indicativo"]),
        "congiuntivo-imperfetto": GrammarNode(id: "congiuntivo-imperfetto", level: .b2, order: 140, prerequisites: ["congiuntivo-presente", "imperfetto"]),
        "congiuntivo-passato": GrammarNode(id: "congiuntivo-passato", level: .b2, order: 150, prerequisites: ["congiuntivo-presente", "passato-prossimo"]),
        "futuro-anteriore": GrammarNode(id: "futuro-anteriore", level: .b2, order: 160, prerequisites: ["futuro-semplice", "passato-prossimo"]),
        "combined-pronouns": GrammarNode(id: "combined-pronouns", level: .b1, order: 45, prerequisites: ["direct-object-pronouns"]),
        "si-impersonale": GrammarNode(id: "si-impersonale", level: .b1, order: 65, prerequisites: ["presente-indicativo"]),
    ])

    /// Topics that should be mastered before `topicID`.
    public func prerequisites(of topicID: String) -> [String] {
        nodes[topicID]?.prerequisites ?? []
    }

    /// All prerequisites, transitively.
    public func allPrerequisites(of topicID: String) -> Set<String> {
        var result = Set<String>()
        var queue = [topicID]
        while let current = queue.popLast() {
            for prereq in prerequisites(of: current) where !result.contains(prereq) {
                result.insert(prereq)
                queue.append(prereq)
            }
        }
        return result
    }

    /// The prerequisites of `topicID` (transitively) that the learner hasn't mastered yet.
    public func unmetPrerequisites(of topicID: String, mastered: Set<String>) -> [String] {
        allPrerequisites(of: topicID).filter { !mastered.contains($0) }.sorted()
    }
}
