import Foundation
import LanguageCore

/// The one thing from the library that Today puts forward under Review (HANDOFF.md 3.10): a moment of the
/// year, a news story, or texts the learner hasn't met.
public struct TodayCard: Sendable, Identifiable {
    /// Why it shows today, which gives the card its heading.
    public enum Reason: Sendable, Hashable {
        /// A story from the news, inside its dates.
        case news
        /// Texts released since the learner started.
        case new
        /// Texts whose time of year it is.
        case inSeason
        /// A collection the learner hasn't opened yet.
        case unopened
    }

    public let reason: Reason
    public let pack: PackManifest
    /// In the target language: the feature's title, or the collection's.
    public let title: String
    /// What it's about, in English; nil when the pack says nothing about it.
    public let line: String?
    /// Its texts for today that the learner hasn't opened, in the library's order. Never empty.
    public let texts: [PackText]
    /// The start of the last day of the window that closes first, among the texts within the learner's reach;
    /// nil for texts without dates.
    public let ends: Date?

    public var id: String { "\(pack.id)/\(title)" }
}

extension PackLibrary {
    /// Today's card, or nil when there is nothing to put forward. It is the first of these there is:
    ///
    /// 1. texts whose window holds the day, whether of a season or from the news: the ones whose window
    ///    closes first, and among those that close together, new ones before the others;
    /// 2. new texts without a window, the newest release first;
    /// 3. a collection the learner hasn't opened, the one with a text nearest to their level: at it, then
    ///    one above, then below.
    ///
    /// A text with a window is only put forward inside it, even when it is new. A card needs a text that is
    /// at most one level above the learner's and isn't already Today's next lesson, and only such
    /// texts rank it. Its `texts` still hold the others, since they are part of what the card opens.
    ///
    /// - Parameters:
    ///   - opened: the texts the learner has opened.
    ///   - lesson: the text Today shows as the next lesson.
    public func todayCard(on date: Date = .now, news: PackNews, opened: Set<String>, lesson: String? = nil,
                          level: Level, calendar: Calendar = .current) -> TodayCard? {
        // The levels within reach, the nearest first.
        var reach: [Level] = [level]
        if let above = Level.allCases.first(where: { $0 > level }) { reach.append(above) }
        reach.append(contentsOf: Level.allCases.filter { $0 < level }.reversed())
        /// How near a text is to the learner's level, 0 for at it; nil when it can't carry a card.
        func distance(_ text: PackText) -> Int? {
            text.id == lesson ? nil : reach.firstIndex(of: Level(rawValue: text.level) ?? .b2)
        }

        var dated: [(card: TodayCard, ends: Date, isNew: Bool)] = []
        var fresh: [(card: TodayCard, released: String)] = []
        var unopened: [(card: TodayCard, distance: Int)] = []
        for pack in packs {
            let texts = entries.filter { $0.pack.id == pack.id }
            for group in Self.groups(of: texts, in: pack) {
                let waiting = group.texts.filter { !opened.contains($0.id) }

                let open = waiting.compactMap { text in
                    text.text.featureWindow?.end(from: date, calendar: calendar).map { (text: text, ends: $0) }
                }
                let carrying = open.filter { distance($0.text) != nil }
                if let ends = carrying.map(\.ends).min() {
                    let isNew = carrying.contains { news.isNew($0.text, on: date, calendar: calendar) }
                    let card = TodayCard(reason: pack.isNews ? .news : isNew ? .new : .inSeason, pack: pack, title: group.title,
                                         line: group.line, texts: open.map(\.text), ends: ends)
                    dated.append((card, ends, isNew))
                }

                let new = waiting.filter { $0.text.window == nil && news.isNew($0, on: date, calendar: calendar) }
                let carryingNew = new.filter { distance($0) != nil }
                if !carryingNew.isEmpty {
                    let release = pack.releases.first { release in carryingNew.contains { $0.text.since == release.version } }
                    let note = release.flatMap { $0.note.isEmpty ? nil : $0.note }
                    let card = TodayCard(reason: .new, pack: pack, title: group.title, line: group.line ?? note, texts: new, ends: nil)
                    fresh.append((card, release?.date ?? ""))
                }
            }

            let undated = texts.filter { $0.text.window == nil }
            if opened.isDisjoint(with: texts.map(\.id)), let nearest = undated.compactMap(distance).min() {
                let card = TodayCard(reason: .unopened, pack: pack, title: pack.title, line: nil, texts: undated, ends: nil)
                unopened.append((card, nearest))
            }
        }

        // Each list is in the packs' order, which decides ties: `min` keeps the first.
        return dated.min { ($0.ends, $0.isNew ? 0 : 1) < ($1.ends, $1.isNew ? 0 : 1) }?.card
            ?? fresh.min { $0.released > $1.released }?.card
            ?? unopened.min { $0.distance < $1.distance }?.card
    }

    /// A pack's texts by feature, then those in none under the pack's own title.
    private static func groups(of texts: [PackText], in pack: PackManifest) -> [(title: String, line: String?, texts: [PackText])] {
        var groups: [(title: String, line: String?, texts: [PackText])] = []
        var rest = texts
        for feature in pack.features ?? [] {
            groups.append((feature.title, feature.line, rest.filter { feature.texts.contains($0.id) }))
            rest.removeAll { feature.texts.contains($0.id) }
        }
        groups.append((pack.title, nil, rest))
        return groups
    }
}
