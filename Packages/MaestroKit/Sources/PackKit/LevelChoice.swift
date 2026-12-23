import LanguageCore

/// The level Texts and the collections show (HANDOFF.md 3.5): the learner's own, until they pick another one
/// or all of them. A pick is dropped for good once the learner's level or the language changes.
public struct LevelChoice: Sendable, Equatable {
    /// What the learner studies, which a pick belongs to.
    private var learner: Level
    private var language: Language
    /// Nil for every level.
    private var shown: Level?

    public init(learner: Level, language: Language) {
        self.learner = learner
        self.language = language
        shown = learner
    }

    /// Call this whenever the learner's level or the language may have changed.
    public mutating func follow(learner: Level, language: Language) {
        guard learner != self.learner || language != self.language else { return }
        self = LevelChoice(learner: learner, language: language)
    }

    public mutating func choose(_ level: Level?) { shown = level }

    /// The level to show, or nil for every level. A level that none of the texts has shows them all, so that a
    /// collection for beginners isn't empty for everyone else.
    public func level(among texts: [PackText]) -> Level? {
        texts.contains { $0.level == shown?.rawValue } ? shown : nil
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
