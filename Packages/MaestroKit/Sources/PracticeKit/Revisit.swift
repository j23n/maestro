import Foundation
import LanguageCore
import PackKit

/// A Reference page that explains what a drill asked for (HANDOFF.md 3.3).
public enum ReferencePage: Sendable, Hashable {
    /// A grammar topic.
    case grammar(String)
    /// A tense of a verb, as mood.tense (`ind.pres`).
    case verb(lemmaID: String, tense: String)
    /// A communicative function, such as ordering.
    case function(String)

    /// Stable, for the learner's "Got it".
    public var key: String {
        switch self {
        case .grammar(let id): "grammar|\(id)"
        case .verb(let lemmaID, let tense): "verb|\(lemmaID)|\(tense)"
        case .function(let id): "function|\(id)"
        }
    }
}

/// Something from practice to come back to: a page, and the learner's own sentence that needed it.
public struct RevisitItem: Sendable, Hashable, Identifiable {
    public let page: ReferencePage
    /// The drill missed last, which Remember's review asks again.
    public let drill: Drill
    /// The sentence, with the part the drill asked about.
    public let example: TextExample
    /// The verb form the drill was about, for a verb page to mark.
    public let formTag: String?
    /// For a function, the line the sentence answers.
    public let lineBefore: Block?
    /// `afterHint` or `shown`.
    public let outcome: Outcome
    public let at: Date

    public var id: String { page.key }
    public var textID: String { example.textID }

    /// What a list shows of the drill without its answer.
    public enum Cue: Sendable, Hashable {
        /// The sentence with its gap.
        case gap(before: String, after: String)
        /// The whole sentence, with the word the drill points at.
        case sentence(marked: UTF16Range?)
        /// For something to say, the line to answer.
        case line(Block)
        /// The English to put into the language the learner reads.
        case english(String)
    }

    public var cue: Cue {
        switch drill.format {
        case .say:
            if let lineBefore { return .line(lineBefore) }
            return .english(drill.cue ?? example.sentence.translation)
        case .build:
            return .english(drill.translation ?? example.sentence.translation)
        default:
            if let before = drill.before, let after = drill.after { return .gap(before: before, after: after) }
            return .sentence(marked: drill.focus)
        }
    }

    /// Whether the page's name would give the drill's answer away, as in "Which form is it?".
    public func isAnswer(_ title: String) -> Bool {
        ["form-identify", "lemma-recall"].contains(drill.recipe) || (drill.answers ?? []).contains(title)
    }

    /// Whether Remember's review asks for it now. It comes back from the day after the miss, unless this version
    /// of the app doesn't know the drill's format.
    public func isDue(now: Date = .now, calendar: Calendar = .current) -> Bool {
        drill.format != nil && at < calendar.startOfDay(for: now)
    }

    /// "needed a hint on Tuesday", "saw the answer last week"; on the page itself, "needed a hint here …".
    public func reason(here: Bool = false, now: Date = .now, calendar: Calendar = .current) -> String {
        let day = (here ? "here " : "") + RelativeDay.phrase(for: at, now: now, calendar: calendar)
        return outcome == .shown ? "saw the answer \(day)" : "needed a hint \(day)"
    }
}

/// An item from practice that Remember's review asked for today.
public struct ReviewedItem: Sendable, Hashable, Identifiable {
    public let item: RevisitItem
    /// Right on the first try, so it left the list. The others come back tomorrow.
    public let gotIt: Bool
    public let at: Date

    public var id: String { item.id }
}

/// Remember's "From practice" list: what practice showed the learner still needs, worked out from
/// the drill outcomes. Pure, so it needs no store of its own but the dates of "Got it".
public enum RevisitList {
    /// A first try this long after a miss counts as a later session's. A session has several drills on one
    /// topic, and getting the next one right doesn't mean the page has nothing left to say.
    public static let laterSession: TimeInterval = 4 * 60 * 60

    /// The page that explains a drill, or nil for one that has none: words are for Remember, and matching
    /// functions and role-plays are about several at once. `sentence` is the drill's own.
    public static func page(for drill: Drill, sentence: Sentence) -> ReferencePage? {
        // An `id` may name another drill after a rebuild.
        guard drill.key != nil else { return nil }
        switch drill.strandKind {
        case .words:
            return nil
        case .grammar:
            return drill.topic.isEmpty ? nil : .grammar(drill.topic)
        case .verbs:
            // Finding a tense's verbs is about the tense, not one verb.
            guard let lemmaID = drill.lemma, let tag = formTag(of: drill, in: sentence).flatMap(FormTag.init) else {
                return drill.topic.isEmpty ? nil : .grammar(drill.topic)
            }
            return .verb(lemmaID: lemmaID, tense: tag.tenseKey)
        case .say:
            return drill.function.map { .function($0) }
        }
    }

    /// One item for each page a drill missed, with its most recent miss, newest first.
    ///
    /// A miss is settled when the page was marked "Got it" after it, when the same drill was then right on
    /// the first try, or when another drill of the page was in a later session.
    /// - Parameters:
    ///   - dismissed: when each page, by key, was last marked "Got it".
    ///   - text: a text by ID; drills of texts that are gone are left out.
    public static func items(_ records: [DrillRecord], dismissed: [String: Date],
                             text: (String) -> ReadingText?) -> [RevisitItem] {
        var found: [Source: Match?] = [:]
        var misses: [ReferencePage: [(DrillRecord, Match)]] = [:]
        var firstTries: [ReferencePage: [DrillRecord]] = [:]
        for record in records {
            let source = Source(textID: record.textID, drillKey: record.drillKey)
            let match = found[source] ?? Self.match(source, text: text)
            found[source] = .some(match)
            guard let match else { continue }
            if record.outcome == .firstTry {
                firstTries[match.page, default: []].append(record)
            } else if dismissed[match.page.key].map({ record.at > $0 }) ?? true {
                misses[match.page, default: []].append((record, match))
            }
        }
        return misses.compactMap { page, missed -> RevisitItem? in
            let open = missed.filter { miss, _ in
                !(firstTries[page] ?? []).contains { right in
                    let sameDrill = right.textID == miss.textID && right.drillKey == miss.drillKey
                    return right.at > miss.at.addingTimeInterval(sameDrill ? 0 : laterSession)
                }
            }
            guard let (miss, match) = open.max(by: { $0.0.at < $1.0.at }) else { return nil }
            return RevisitItem(page: page, drill: match.drill, example: match.example, formTag: match.formTag, lineBefore: match.lineBefore,
                               outcome: miss.outcome, at: miss.at)
        }
        .sorted { ($0.at, $0.id) > ($1.at, $1.id) }
    }

    /// The items due today whose drill was answered today, the latest first. An answer in Practise counts too.
    public static func reviewed(_ records: [DrillRecord], dismissed: [String: Date], now: Date = .now,
                                calendar: Calendar = .current, text: (String) -> ReadingText?) -> [ReviewedItem] {
        let today = calendar.startOfDay(for: now)
        let answers = records.filter { $0.at >= today }
        guard !answers.isEmpty else { return [] }
        return items(records.filter { $0.at < today }, dismissed: dismissed, text: text).compactMap { item in
            answers.filter { $0.textID == item.textID && $0.drillKey == item.drill.stableKey }.max { $0.at < $1.at }
                .map { ReviewedItem(item: item, gotIt: $0.outcome == .firstTry, at: $0.at) }
        }
        .sorted { ($0.at, $0.id) > ($1.at, $1.id) }
    }

    private struct Source: Hashable {
        let textID: String
        let drillKey: String
    }

    private struct Match {
        let page: ReferencePage
        let drill: Drill
        let example: TextExample
        let formTag: String?
        let lineBefore: Block?
    }

    private static func match(_ source: Source, text: (String) -> ReadingText?) -> Match? {
        guard let text = text(source.textID), let drill = text.drill(key: source.drillKey),
              let sentence = text.sentence(drill.sentence), let page = page(for: drill, sentence: sentence) else { return nil }
        let isFunction = drill.strandKind == .say
        return Match(page: page, drill: drill,
                     example: TextExample(textID: text.id, textTitle: text.title, sentence: sentence,
                                          ranges: isFunction ? [] : ranges(of: drill, in: sentence)),
                     formTag: drill.strandKind == .verbs ? formTag(of: drill, in: sentence) : nil,
                     lineBefore: isFunction ? text.lineBefore(sentence.id) : nil)
    }

    /// The part of the sentence a drill asks about: its gap, the word it points at, or the words to find.
    static func ranges(of drill: Drill, in sentence: Sentence) -> [UTF16Range] {
        if let range = drill.r ?? drill.focus { return [range] }
        return (drill.targets ?? []).filter { $0.s == sentence.id && sentence.tokens.indices.contains($0.t) }
            .map { sentence.tokens[$0.t].r }
    }

    private static func formTag(of drill: Drill, in sentence: Sentence) -> String? {
        (drill.r ?? drill.focus).flatMap(sentence.formTag(at:))
    }
}

/// A past day in words, as in "needed a hint on Tuesday".
public enum RelativeDay {
    public static func phrase(for date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ...0: return "today"
        case 1: return "yesterday"
        case 2...6:
            let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
            return "on \(names[(calendar.component(.weekday, from: date) - 1) % 7])"
        case 7...13: return "last week"
        case 14...59: return "\(days / 7) weeks ago"
        default: return "\(days / 30) months ago"
        }
    }
}
