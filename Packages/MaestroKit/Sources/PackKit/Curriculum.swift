import LanguageCore

/// What the level plans (`content/<lang>/curriculum/<level>.md`) say about a reader's words. Compiled in, and the
/// same for every language; a test compares it with the plans.
public enum LevelPlan {
    /// Lemmas up to this frequency rank count as known to a reader at this level.
    public static func knownRank(for level: Level) -> Int {
        switch level {
        case .a1: 150
        case .a2: 700
        case .b1: 1500
        case .b2: 3000
        }
    }
}
