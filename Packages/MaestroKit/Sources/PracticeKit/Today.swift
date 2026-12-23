import Foundation
import LanguageCore
import PackKit

/// A text Today can suggest (HANDOFF.md 3.10).
public struct LessonCandidate: Sendable, Hashable {
    public let id: String
    public let level: Level
    /// Its feature window holds today.
    public let isInSeason: Bool
    /// The share of its running words the learner knows.
    public let known: Double
    public let isRead: Bool
    /// When a text begun but not finished was last open; nil for the others.
    public let begunAt: Date?
    /// When a finished text was last read to its end.
    public let lastRead: Date?

    public init(id: String, level: Level, isInSeason: Bool = false, known: Double = 0, isRead: Bool = false,
                begunAt: Date? = nil, lastRead: Date? = nil) {
        self.id = id
        self.level = level
        self.isInSeason = isInSeason
        self.known = known
        self.isRead = isRead
        self.begunAt = begunAt
        self.lastRead = lastRead
    }
}

/// Today's next lesson.
public struct NextLesson: Sendable, Hashable {
    public enum Kind: Sendable, Hashable { case start, resume, readAgain }

    public let id: String
    public let kind: Kind

    public init(id: String, kind: Kind) {
        self.id = id
        self.kind = kind
    }
}

public enum LessonPicker {
    /// The first of these there is, so only an empty library has no lesson:
    ///
    /// 1. a text begun but not finished, the last one opened;
    /// 2. an unread text at the learner's level that is a good fit, one in season first;
    /// 3. the unread text at that level with the most known words;
    /// 4. the same two a level up, then further up, then down;
    /// 5. the text whose last reading is the longest ago.
    ///
    /// - Parameter candidates: the library in the order Texts shows it, which decides ties.
    public static func pick(_ candidates: [LessonCandidate], level: Level) -> NextLesson? {
        let begun = candidates.filter { !$0.isRead && $0.begunAt != nil }
        if let last = first(begun, by: { ($0.begunAt ?? .distantPast) > ($1.begunAt ?? .distantPast) }) {
            return NextLesson(id: last.id, kind: .resume)
        }
        let unread = candidates.filter { !$0.isRead }
        for level in levels(from: level) {
            let texts = unread.filter { $0.level == level }
            let good = texts.filter { KnownWords.goodFit.contains($0.known) }
            if let pick = good.first(where: \.isInSeason) ?? good.first ?? first(texts, by: { $0.known > $1.known }) {
                return NextLesson(id: pick.id, kind: .start)
            }
        }
        return first(candidates, by: { ($0.lastRead ?? .distantPast) < ($1.lastRead ?? .distantPast) })
            .map { NextLesson(id: $0.id, kind: .readAgain) }
    }

    /// The learner's level, those above it from the nearest, then those below it from the nearest.
    static func levels(from level: Level) -> [Level] {
        Level.allCases.filter { $0 >= level } + Level.allCases.filter { $0 < level }.reversed()
    }

    /// The first candidate no other comes before.
    private static func first(_ candidates: [LessonCandidate],
                              by comesBefore: (LessonCandidate, LessonCandidate) -> Bool) -> LessonCandidate? {
        candidates.reduce(nil) { best, next in
            guard let best else { return next }
            return comesBefore(next, best) ? next : best
        }
    }
}

// MARK: Comprehension

/// A text the learner read, with when each of its questions was last answered.
public struct ReadText: Sendable, Hashable {
    public let id: String
    public let finishedAt: Date
    public let questions: [String]
    public let answered: [String: Date]

    public init(id: String, finishedAt: Date, questions: [String], answered: [String: Date]) {
        self.id = id
        self.finishedAt = finishedAt
        self.questions = questions
        self.answered = answered
    }
}

/// A text's questions come back twice after it was first read (HANDOFF.md 3.10).
public enum ComprehensionReview {
    /// Days after the first reading.
    public static let days = [5, 35]

    public struct Due: Sendable, Hashable {
        public let textID: String
        /// The start of the day of the text's latest return. An answer from then on settles it, and with it
        /// the returns before it.
        public let since: Date
        /// The questions without such an answer, in the text's order.
        public let questions: [String]
    }

    /// The text whose questions are due the longest.
    public static func due(_ texts: [ReadText], now: Date = .now, calendar: Calendar = .current) -> Due? {
        var longest: (due: Due, day: Date)?
        for text in texts {
            let start = calendar.startOfDay(for: text.finishedAt)
            let returns = days.compactMap { calendar.date(byAdding: .day, value: $0, to: start) }.filter { $0 <= now }
            func unanswered(since day: Date) -> [String] {
                text.questions.filter { id in text.answered[id].map { $0 < day } ?? true }
            }
            guard let first = returns.first(where: { !unanswered(since: $0).isEmpty }), let last = returns.last else { continue }
            if let longest, longest.day <= first { continue }
            longest = (Due(textID: text.id, since: last, questions: unanswered(since: last)), first)
        }
        return longest?.due
    }
}

// MARK: Remember

/// What Remember's review holds: the cards due, then the items from practice (HANDOFF.md 3.4).
public struct ReviewCount: Sendable, Hashable {
    public let cards: Int
    public let practice: Int

    public init(cards: Int, practice: Int) {
        self.cards = cards
        self.practice = practice
    }

    public var total: Int { cards + practice }
    /// About how long it takes, in minutes.
    public var minutes: Int { StepTime.reviewing(cards: cards, drills: practice) }

    /// "6 cards and 3 from practice", "1 card".
    public var phrase: String {
        [cards > 0 ? "\(cards) \(cards == 1 ? "card" : "cards")" : nil, practice > 0 ? "\(practice) from practice" : nil]
            .compactMap { $0 }.joined(separator: " and ")
    }
}

/// The next day with something to review, once nothing is due.
public struct NextReview: Sendable, Hashable {
    public let day: Date
    public let count: ReviewCount

    /// - Parameters:
    ///   - cards: when each card comes back.
    ///   - waiting: new cards over today's limit. They wait for tomorrow, up to its limit.
    ///   - practice: items from practice missed today, which come back tomorrow.
    public init?(cards: [Date], waiting: Int, newLimit: Int, practice: Int, now: Date = .now, calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) else { return nil }
        let new = min(waiting, max(0, newLimit))
        let days = cards.map { max(today, calendar.startOfDay(for: $0)) } + Array(repeating: tomorrow, count: new)
        guard let day = (days + (practice > 0 ? [tomorrow] : [])).min() else { return nil }
        self.day = day
        count = ReviewCount(cards: days.filter { $0 == day }.count, practice: day == tomorrow ? practice : 0)
    }
}
