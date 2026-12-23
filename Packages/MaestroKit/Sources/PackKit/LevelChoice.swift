import LanguageCore

/// The level Texts and the collections show (HANDOFF.md 3.5): the learner's own, until they pick another one
/// or all of them.
///
/// A pick holds for the language and the level it was made at: after a change of either, the learner's level
/// shows again.
public struct LevelChoice: Sendable, Equatable {
    private struct Pick: Equatable {
        /// Nil for every level.
        let level: Level?
        let learner: Level
        let language: Language
    }

    private var pick: Pick?

    public init() {}

    /// The level to show, or nil for every level. A level that none of the texts has shows them all, so that a
    /// collection for beginners isn't empty for everyone else.
    public func level(for learner: Level, language: Language, among texts: [PackText]) -> Level? {
        var level: Level? = learner
        if let pick, pick.learner == learner, pick.language == language { level = pick.level }
        return texts.contains { $0.level == level?.rawValue } ? level : nil
    }

    public mutating func choose(_ level: Level?, for learner: Level, language: Language) {
        pick = Pick(level: level, learner: learner, language: language)
    }
}

extension Sequence where Element == PackText {
    /// The texts of a level, or all of them for nil.
    public func at(_ level: Level?) -> [PackText] {
        filter { level == nil || $0.level == level?.rawValue }
    }

    /// The levels the texts have, the easiest first.
    public var levels: [Level] {
        let found = Set(map(\.level))
        return Level.allCases.filter { found.contains($0.rawValue) }
    }
}
