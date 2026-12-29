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
        /// Holds words the learner knew and is forgetting.
        case refresh
        /// None of these: a text the learner hasn't opened.
        case unopened
    }

    public let entry: PackText
    public let reason: Reason
    public let isNew: Bool
    /// The start of its window's last day; nil for a text without dates.
    public let ends: Date?

    public var id: String { entry.id }
}

extension PackLibrary {
    /// Unopened texts to choose from beside the lesson. Up to two that hold words the learner is forgetting come
    /// first, then each has a reason of its own where there are enough: one from the news, one in season, one new and one other, then the next of each.
    ///
    /// Among texts with the same reason, one from a collection that isn't on the page yet comes first, then the one
    /// nearest to the learner's level, new ones, and the one whose window closes first. A text is only offered
    /// inside its window, and at most one level above the learner's.
    ///
    /// - Parameters:
    ///   - opened: the texts the learner has opened.
    ///   - lesson: the text Today shows as the next lesson.
    ///   - fading: lemmas the learner is forgetting.
    public func todayPicks(_ limit: Int, on date: Date = .now, news: PackNews, opened: Set<String>, lesson: String? = nil,
                           level: Level, fading: Set<String> = [], calendar: Calendar = .current) -> [TodayPick] {
        var waiting: [(pick: TodayPick, distance: Int)] = entries.compactMap { entry in
            guard entry.id != lesson, !opened.contains(entry.id),
                  let distance = level.reach(to: Level(rawValue: entry.level) ?? .b2),
                  let pick = pick(entry, on: date, news: news, calendar: calendar) else { return nil }
            return (pick, distance)
        }
        var shown = Set(lesson.flatMap { entry(for: $0)?.pack.id }.map { [$0] } ?? [])
        var picks = refreshPicks(limit, from: waiting.map(\.pick), fading: fading)
        shown.formUnion(picks.map(\.entry.pack.id))
        let refreshed = Set(picks.map(\.id))
        waiting.removeAll { refreshed.contains($0.pick.id) }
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

    /// The fewest different fading words a text needs to be put forward for them.
    static let minFadingWords = 3
    /// The most texts put forward for them at a time.
    static let maxRefreshPicks = 2

    /// The picks that hold the most running words the learner is forgetting, the most first.
    private func refreshPicks(_ limit: Int, from waiting: [TodayPick], fading: Set<String>) -> [TodayPick] {
        guard !fading.isEmpty else { return [] }
        var scored: [(pick: TodayPick, words: Int, place: Int)] = []
        for (place, pick) in waiting.enumerated() {
            let found = (pick.entry.text.lemmas ?? [:]).filter { fading.contains($0.key) }
            guard found.count >= Self.minFadingWords else { continue }
            scored.append((pick, found.values.reduce(0, +), place))
        }
        // The library's order decides ties.
        scored.sort { a, b in a.words == b.words ? a.place < b.place : a.words > b.words }
        return scored.prefix(min(limit, Self.maxRefreshPicks)).map { scored in
            TodayPick(entry: scored.pick.entry, reason: .refresh, isNew: scored.pick.isNew, ends: scored.pick.ends)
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
