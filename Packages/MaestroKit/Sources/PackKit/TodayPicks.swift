import Foundation
import LanguageCore

/// A text Today offers besides its lesson, and why (HANDOFF.md 3.10).
public struct TodayPick: Sendable, Identifiable {
    public enum Reason: Sendable, Hashable, CaseIterable {
        /// A story from the news, inside its dates.
        case news
        /// Its time of year.
        case inSeason
        /// Released since the learner started.
        case new
        /// Practices words the learner is forgetting.
        case refresh
        /// None of these: a text the learner hasn't opened.
        case unopened
    }

    public let entry: PackText
    public let reason: Reason
    public let isNew: Bool
    /// The start of its window's last day; nil for a text without dates.
    public let ends: Date?

    public init(entry: PackText, reason: Reason, isNew: Bool, ends: Date?) {
        self.entry = entry
        self.reason = reason
        self.isNew = isNew
        self.ends = ends
    }

    public var id: String { entry.id }
}

extension PackLibrary {
    /// Unopened texts to choose from beside the lesson, each for a reason of its own where there are enough:
    /// first one from the news, one in season, one new and one other, then the next of each.
    ///
    /// Among texts with the same reason, one from a collection that isn't on the page yet comes first, then the one
    /// nearest to the learner's level, new ones, and the one whose window closes first. A text is only offered
    /// inside its window, and at most one level above the learner's.
    ///
    /// - Parameters:
    ///   - opened: the texts the learner has opened.
    ///   - lesson: the text Today shows as the next lesson.
    public func todayPicks(_ limit: Int, on date: Date = .now, news: PackNews, opened: Set<String>, lesson: String? = nil,
                           level: Level, calendar: Calendar = .current) -> [TodayPick] {
        var waiting: [(pick: TodayPick, distance: Int)] = entries.compactMap { entry in
            guard entry.id != lesson, !opened.contains(entry.id),
                  let distance = level.reach(to: Level(rawValue: entry.level) ?? .b2),
                  let pick = pick(entry, on: date, news: news, calendar: calendar) else { return nil }
            return (pick, distance)
        }
        var shown = Set(lesson.flatMap { entry(for: $0)?.pack.id }.map { [$0] } ?? [])
        var picks: [TodayPick] = []
        while picks.count < limit, !waiting.isEmpty {
            for reason in TodayPick.Reason.allCases where picks.count < limit {
                // In the library's order, which decides ties: `min` keeps the first.
                let best = waiting.indices.filter { waiting[$0].pick.reason == reason }.min { a, b in
                    let (a, b) = (waiting[a], waiting[b])
                    return (shown.contains(a.pick.entry.pack.id) ? 1 : 0, a.distance, a.pick.isNew ? 0 : 1, a.pick.ends ?? .distantFuture)
                        < (shown.contains(b.pick.entry.pack.id) ? 1 : 0, b.distance, b.pick.isNew ? 0 : 1, b.pick.ends ?? .distantFuture)
                }
                guard let best else { continue }
                let pick = waiting.remove(at: best).pick
                picks.append(pick)
                shown.insert(pick.entry.pack.id)
            }
        }
        return picks
    }

    /// A text with its reason, or nil outside its window.
    public func pick(_ entry: PackText, on date: Date = .now, news: PackNews, calendar: Calendar = .current) -> TodayPick? {
        let ends = entry.text.featureWindow?.end(from: date, calendar: calendar)
        guard entry.text.window == nil || ends != nil else { return nil }
        let isNew = news.isNew(entry, on: date, calendar: calendar)
        let reason: TodayPick.Reason = ends != nil ? (entry.pack.isNews ? .news : .inSeason) : isNew ? .new : .unopened
        return TodayPick(entry: entry, reason: reason, isNew: isNew, ends: ends)
    }

    /// The texts that are new to this device and unopened. One with a window counts only inside it.
    public func newTexts(on date: Date = .now, news: PackNews, opened: Set<String>, calendar: Calendar = .current) -> Set<String> {
        Set(entries.filter { entry in
            !opened.contains(entry.id) && news.isNew(entry, on: date, calendar: calendar)
                && (entry.text.window == nil || entry.text.featureWindow?.contains(date, calendar: calendar) == true)
        }.map(\.id))
    }

    /// Unopened texts that best reinforce decaying lemmas, most reinforcing first. A text's
    /// refresh score is the number of running words whose lemma is decaying.
    /// - Parameters:
    ///   - decayingLemmas: lemmas whose knowledge strength is dropping
    ///   - opened: texts the learner has already opened
    ///   - limit: maximum texts to return
    public func refreshPicks(decayingLemmas: Set<String>, opened: Set<String>, limit: Int) -> [PackText] {
        guard !decayingLemmas.isEmpty, limit > 0 else { return [] }
        return entries
            .filter { !opened.contains($0.id) }
            .map { entry in
                let lemmas = entry.text.lemmas ?? [:]
                let score = lemmas.reduce(0) { total, pair in
                    total + (decayingLemmas.contains(pair.key) ? pair.value : 0)
                }
                return (entry, score)
            }
            .filter { $0.1 > 0 }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.id < $1.0.id }
            .prefix(limit)
            .map(\.0)
    }

    /// Refresh picks as `TodayPick` values with the `.refresh` reason, for texts inside their
    /// feature window (or without one).
    public func refreshTodayPicks(decayingLemmas: Set<String>, opened: Set<String>, limit: Int,
                                  on date: Date = .now, news: PackNews,
                                  calendar: Calendar = .current) -> [TodayPick] {
        refreshPicks(decayingLemmas: decayingLemmas, opened: opened, limit: limit)
            .compactMap { entry in
                guard let pick = pick(entry, on: date, news: news, calendar: calendar) else { return nil }
                return TodayPick(entry: entry, reason: .refresh, isNew: pick.isNew, ends: pick.ends)
            }
    }
}

private extension Level {
    /// How near another level is to the learner's: 0 for the same, 1 for the one above, then those below from the
    /// nearest. Nil for one further up, which is out of reach.
    func reach(to other: Level) -> Int? {
        var levels = [self]
        if let above = Level.allCases.first(where: { $0 > self }) { levels.append(above) }
        levels.append(contentsOf: Level.allCases.filter { $0 < self }.reversed())
        return levels.firstIndex(of: other)
    }
}
