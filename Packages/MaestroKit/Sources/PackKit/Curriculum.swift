import Foundation
import LanguageCore

/// A level's vocabulary targets from `content/<lang>/curriculum/<level>.md` (HANDOFF.md 6.4).
/// Compiled in so the app works offline without parsing YAML at runtime.
public struct LevelPlan: Sendable, Hashable {
    public let level: Level
    /// Lemmas up to this frequency rank count as known to a reader at this level.
    public let knownRank: Int
    /// The level's core vocabulary: lemmas up to this rank.
    public let coreRank: Int
    /// Share of a text's running words its reader must know.
    public let knownShare: Double

    public init(level: Level, knownRank: Int, coreRank: Int, knownShare: Double) {
        self.level = level
        self.knownRank = knownRank
        self.coreRank = coreRank
        self.knownShare = knownShare
    }

    /// The level plans, matching `content/it/curriculum/*.md` and `content/de/curriculum/*.md`.
    public static let all: [Level: LevelPlan] = [
        .a1: LevelPlan(level: .a1, knownRank: 150, coreRank: 700, knownShare: 0.92),
        .a2: LevelPlan(level: .a2, knownRank: 700, coreRank: 1500, knownShare: 0.95),
        .b1: LevelPlan(level: .b1, knownRank: 1500, coreRank: 3000, knownShare: 0.96),
        .b2: LevelPlan(level: .b2, knownRank: 3000, coreRank: 5000, knownShare: 0.97),
    ]

    public static func plan(for level: Level) -> LevelPlan {
        all[level] ?? all[.a1]!
    }
}
