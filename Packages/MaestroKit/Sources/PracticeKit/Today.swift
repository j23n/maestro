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

// MARK: Grammar

/// Drills that needed help come back in Today's Grammar row, from the next day on.
public enum GrammarReview {
    public static let limit = 3

    public struct Item: Sendable, Hashable, Identifiable {
        public let textID: String
        public let drill: Drill
        public var id: String { "\(textID)|\(drill.stableKey)" }

        public init(textID: String, drill: Drill) {
            self.textID = textID
            self.drill = drill
        }
    }

    public struct Due: Sendable, Hashable {
        /// The grammar topic the drills share.
        public let topic: String
        public let items: [Item]
    }

    /// Up to three drills on the topic missed last: grammar and verb drills whose latest outcome wasn't a
    /// first try, the most recent first. A drill then right on the first try drops out.
    /// - Parameter drill: a record's drill; nil when its text or the drill is gone.
    public static func due(_ records: [DrillRecord], now: Date = .now, calendar: Calendar = .current,
                           drill: (DrillRecord) -> Drill?) -> Due? {
        let today = calendar.startOfDay(for: now)
        var latest: [String: DrillRecord] = [:]
        for record in records {
            let id = "\(record.textID)|\(record.drillKey)"
            if let seen = latest[id], seen.at >= record.at { continue }
            latest[id] = record
        }
        let missed = latest.values
            .filter { $0.outcome != .firstTry && $0.at < today }
            .sorted { ($0.at, $0.textID, $0.drillKey) > ($1.at, $1.textID, $1.drillKey) }
            .compactMap { record in
                drill(record).flatMap { canReview($0) ? Item(textID: record.textID, drill: $0) : nil }
            }
        guard let topic = missed.first?.drill.topic else { return nil }
        return Due(topic: topic, items: Array(missed.filter { $0.drill.topic == topic }.prefix(limit)))
    }

    /// Whether a drill can come back: one about a grammar topic, not a role-play, and with a stable `key`,
    /// since the `d<n>` ID of an older pack's drill may name another one after a rebuild.
    static func canReview(_ drill: Drill) -> Bool {
        [.grammar, .verbs].contains(drill.strandKind) && !drill.topic.isEmpty && drill.key != nil
            && drill.format != nil && drill.format != .roleplay
    }
}
