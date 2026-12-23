import Foundation
import Testing
import LanguageCore
import PackKit
@testable import PracticeKit

@Suite struct RevisitListTests {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    let hour: TimeInterval = 3600
    let texts: [String: ReadingText]

    init() throws {
        let json = """
        {"id": "ID", "title": "Al bar", "level": "A2", "collection": "c", "questions": [], "blocks": [
          {"type": "dialogue", "speaker": "Barista", "text": "Desidera?", "sentences": [
            {"id": "s1", "r": [0, 9], "text": "Desidera?", "translation": "What would you like?", "tokens": []}]},
          {"type": "dialogue", "speaker": "Sara", "text": "Andavamo via.", "sentences": [
            {"id": "s2", "r": [0, 13], "text": "Andavamo via.", "translation": "We were leaving.",
             "tokens": [{"t": "Andavamo", "r": [0, 8], "form": "ind.impf.1p", "lemmaID": "it:andare:v"},
                        {"t": "via", "r": [9, 3]}]}]}],
         "drills": [
          {"id": "d1", "key": "gap", "kind": "gap", "recipe": "form", "topic": "imperfetto", "sentence": "s2", "prompt": "",
           "strand": "grammar", "r": [0, 8]},
          {"id": "d2", "key": "find", "kind": "find", "recipe": "find-forms", "topic": "imperfetto", "sentence": "s2",
           "prompt": "", "strand": "grammar", "targets": [{"s": "s2", "t": 0}, {"s": "s1", "t": 0}]},
          {"id": "d3", "key": "verb", "kind": "gap", "recipe": "person-switch", "topic": "imperfetto", "sentence": "s2",
           "prompt": "", "strand": "verbs", "focus": [0, 8], "lemma": "it:andare:v"},
          {"id": "d4", "key": "say", "kind": "say", "recipe": "function-say", "topic": "functions", "sentence": "s2",
           "prompt": "", "strand": "say", "function": "order"},
          {"id": "d5", "key": "word", "kind": "gap", "recipe": "word", "topic": "words", "sentence": "s2", "prompt": "",
           "strand": "words", "r": [9, 3]},
          {"id": "d6", "key": "roleplay", "kind": "roleplay", "recipe": "roleplay", "topic": "functions", "sentence": "s2",
           "prompt": "", "strand": "say"},
          {"id": "d7", "key": "tense", "kind": "find", "recipe": "find-forms", "topic": "imperfetto", "sentence": "s2",
           "prompt": "", "strand": "verbs", "targets": [{"s": "s2", "t": 0}]},
          {"id": "d8", "key": "cloze", "kind": "choice", "recipe": "form", "topic": "prep", "sentence": "s2", "prompt": "",
           "strand": "grammar", "r": [9, 3], "before": "Andavamo ", "after": ".", "answers": ["via"]},
          {"id": "d9", "key": "order", "kind": "build", "recipe": "order", "topic": "word-order", "sentence": "s2",
           "prompt": "", "strand": "grammar", "translation": "We were leaving."},
          {"id": "d10", "key": "new", "kind": "hologram", "recipe": "new", "topic": "new", "sentence": "s2", "prompt": "",
           "strand": "grammar"},
          {"id": "d11", "key": "pick", "kind": "choice", "recipe": "function-pick", "topic": "functions", "sentence": "s1",
           "prompt": "", "strand": "say", "function": "offer", "answers": ["Offering help"]}
         ]}
        """
        var out: [String: ReadingText] = [:]
        for id in ["a", "b"] {
            out[id] = try JSONDecoder().decode(ReadingText.self, from: Data(json.replacingOccurrences(of: "\"ID\"", with: "\"\(id)\"").utf8))
        }
        texts = out
    }

    func record(_ key: String, _ outcome: Outcome, after hours: Double = 0, text: String = "a") -> DrillRecord {
        DrillRecord(textID: text, drillKey: key, outcome: outcome, at: t0.addingTimeInterval(hours * hour))
    }

    func items(_ records: [DrillRecord], dismissed: [String: Date] = [:]) -> [RevisitItem] {
        RevisitList.items(records, dismissed: dismissed) { texts[$0] }
    }

    @Test func eachKindOfDrillNamesItsPage() throws {
        let found = items([record("gap", .afterHint), record("verb", .shown, after: 1), record("say", .afterHint, after: 2),
                           record("word", .shown, after: 3), record("roleplay", .shown, after: 3)])
        #expect(found.map(\.page) == [.function("order"), .verb(lemmaID: "it:andare:v", tense: "ind.impf"), .grammar("imperfetto")])
        #expect(found[0].lineBefore?.speaker == "Barista" && found[0].example.ranges.isEmpty)
        #expect(found[1].formTag == "ind.impf.1p" && found[1].outcome == .shown)
        #expect(found[2].drill.key == "gap" && found[2].textID == "a")
        #expect(found[2].example.ranges == [UTF16Range(start: 0, length: 8)] && found[2].example.textTitle == "Al bar")
        #expect(found[2].formTag == nil && found[2].lineBefore == nil)
    }

    @Test func findingATensesVerbsIsAboutTheTense() {
        #expect(items([record("tense", .shown)]).map(\.page) == [.grammar("imperfetto")])
    }

    @Test func theCueKeepsTheAnswerBack() {
        func cue(_ key: String) -> RevisitItem.Cue? { items([record(key, .shown)]).first?.cue }
        #expect(cue("cloze") == .gap(before: "Andavamo ", after: "."))
        #expect(cue("verb") == .sentence(marked: UTF16Range(start: 0, length: 8)))
        #expect(cue("find") == .sentence(marked: nil))
        #expect(cue("order") == .english("We were leaving."))
        #expect(cue("say") == texts["a"].map { .line($0.blocks[0]) })
        #expect(cue("pick") == .sentence(marked: nil))
        let pick = items([record("pick", .shown)]).first
        #expect(pick?.isAnswer("Offering help") == true && pick?.isAnswer("Ordering") == false)
    }

    @Test func aDrillComesBackTheNextDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let missed = try #require(items([record("gap", .shown)]).first)     // At 13:46.
        #expect(!missed.isDue(now: t0.addingTimeInterval(10 * hour), calendar: calendar))
        #expect(missed.isDue(now: t0.addingTimeInterval(11 * hour), calendar: calendar))
        let new = try #require(items([record("new", .shown)]).first)
        #expect(!new.isDue(now: t0.addingTimeInterval(48 * hour), calendar: calendar), "a format from a newer app")
    }

    @Test func whatWasReviewedTodayIsListed() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        func reviewed(_ records: [DrillRecord]) -> [ReviewedItem] {
            RevisitList.reviewed(records, dismissed: [:], now: t0.addingTimeInterval(24 * hour), calendar: calendar) { texts[$0] }
        }
        let misses = [record("gap", .afterHint), record("verb", .shown), record("say", .shown)]
        #expect(reviewed(misses).isEmpty)
        let found = reviewed(misses + [record("gap", .firstTry, after: 23), record("verb", .afterHint, after: 23.5)])
        #expect(found.map(\.item.drill.key) == ["verb", "gap"])
        #expect(found.map(\.gotIt) == [false, true])
        // Missed for the first time today, it wasn't due.
        #expect(reviewed([record("gap", .shown, after: 23), record("gap", .firstTry, after: 23.5)]).isEmpty)
    }

    @Test func aFirstTryAloneListsNothing() {
        #expect(items([record("gap", .firstTry)]).isEmpty)
    }

    @Test func aPageIsListedOnceWithItsLatestMiss() {
        let found = items([record("gap", .shown), record("find", .afterHint, after: 1)])
        #expect(found.count == 1 && found.first?.outcome == .afterHint)
        #expect(found.first?.example.ranges == [UTF16Range(start: 0, length: 8)])
    }

    @Test func anotherDrillRightInTheSameSessionSettlesNothing() {
        #expect(items([record("gap", .afterHint), record("find", .firstTry, after: 0.1)]).count == 1)
    }

    @Test func aFirstTryInALaterSessionSettlesThePage() {
        #expect(items([record("gap", .afterHint), record("find", .firstTry, after: 24, text: "b")]).isEmpty)
        #expect(items([record("gap", .afterHint), record("gap", .firstTry, after: 1)]).isEmpty)
        // A miss after it brings the page back.
        #expect(items([record("gap", .afterHint), record("find", .firstTry, after: 24), record("gap", .shown, after: 48)])
            .map(\.outcome) == [.shown])
        // Nor does it settle another page.
        #expect(items([record("verb", .afterHint), record("gap", .firstTry, after: 24)]).count == 1)
    }

    @Test func gotItDismissesUntilTheNextMiss() {
        let dismissed = ["grammar|imperfetto": t0.addingTimeInterval(hour)]
        #expect(items([record("gap", .afterHint)], dismissed: dismissed).isEmpty)
        #expect(items([record("gap", .afterHint), record("gap", .afterHint, after: 2)], dismissed: dismissed).count == 1)
        #expect(items([record("verb", .afterHint)], dismissed: dismissed).count == 1)
    }

    @Test func drillsThatAreGoneAreLeftOut() {
        #expect(items([record("gap", .shown, text: "gone"), record("old", .shown)]).isEmpty)
    }

    @Test func theReasonSaysWhatHappenedAndWhen() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let hint = items([record("gap", .afterHint)])[0]      // Monday, January 12, 1970, 13:46
        func now(_ days: Double) -> Date { t0.addingTimeInterval(days * 24 * hour) }
        #expect(hint.reason(now: now(0.1), calendar: calendar) == "needed a hint today")
        #expect(hint.reason(now: now(0.5), calendar: calendar) == "needed a hint yesterday")
        #expect(hint.reason(now: now(3), calendar: calendar) == "needed a hint on Monday")
        #expect(hint.reason(here: true, now: now(3), calendar: calendar) == "needed a hint here on Monday")
        #expect(items([record("gap", .shown)])[0].reason(now: now(8), calendar: calendar) == "saw the answer last week")
        #expect(RelativeDay.phrase(for: t0, now: now(15), calendar: calendar) == "2 weeks ago")
        #expect(RelativeDay.phrase(for: t0, now: now(70), calendar: calendar) == "2 months ago")
    }
}
