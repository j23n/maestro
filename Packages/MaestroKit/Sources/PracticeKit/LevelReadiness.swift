import Foundation
import LanguageCore

/// How ready the learner is to move from their current level to the next (HANDOFF.md 6.4.6).
/// Never auto-advances: the app suggests a level-up and the learner decides.
public struct LevelReadiness: Sendable, Hashable {
    public let currentLevel: Level
    public let nextLevel: Level?
    /// Share of the current level's texts read with strong comprehension (0.0 to 1.0).
    public let textsReadRatio: Double
    /// Share of the current level's core vocabulary at strength 0.7 or above (0.0 to 1.0).
    public let vocabularyRatio: Double
    /// Share of the current level's grammar topics at mastery 0.7 or above (0.0 to 1.0).
    public let grammarRatio: Double

    public init(currentLevel: Level, nextLevel: Level?, textsReadRatio: Double,
                vocabularyRatio: Double, grammarRatio: Double) {
        self.currentLevel = currentLevel
        self.nextLevel = nextLevel
        self.textsReadRatio = textsReadRatio
        self.vocabularyRatio = vocabularyRatio
        self.grammarRatio = grammarRatio
    }

    /// Overall readiness, 0.0 to 1.0: a weighted average of the three signals.
    public var overall: Double {
        textsReadRatio * 0.3 + vocabularyRatio * 0.4 + grammarRatio * 0.3
    }

    /// Whether the learner is ready to try the next level.
    public var isReady: Bool { overall >= 0.75 && nextLevel != nil }

    /// What's holding the learner back, in words.
    public var blockers: [String] {
        var result: [String] = []
        if textsReadRatio < 0.7 { result.append("Read more texts at \(currentLevel.rawValue)") }
        if vocabularyRatio < 0.7 { result.append("Build vocabulary at \(currentLevel.rawValue)") }
        if grammarRatio < 0.6 { result.append("Practice grammar at \(currentLevel.rawValue)") }
        return result
    }
}

/// Computes level readiness from counts the app derives from the learner's records.
public enum LevelReadinessModel {
    public static func readiness(level: Level, totalTextsAtLevel: Int, strongComprehensionTexts: Int,
                                 coreVocabTotal: Int, coreVocabKnown: Int,
                                 grammarTopicsAtLevel: Int, grammarTopicsMastered: Int) -> LevelReadiness {
        let nextLevel = Level.allCases.first { $0 > level }
        return LevelReadiness(
            currentLevel: level,
            nextLevel: nextLevel,
            textsReadRatio: totalTextsAtLevel > 0 ? Double(strongComprehensionTexts) / Double(totalTextsAtLevel) : 0,
            vocabularyRatio: coreVocabTotal > 0 ? Double(coreVocabKnown) / Double(coreVocabTotal) : 0,
            grammarRatio: grammarTopicsAtLevel > 0 ? Double(grammarTopicsMastered) / Double(grammarTopicsAtLevel) : 0
        )
    }
}
