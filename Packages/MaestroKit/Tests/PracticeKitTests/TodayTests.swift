import Foundation
import Testing
import LanguageCore
import PackKit
@testable import PracticeKit

private func day(_ n: Double) -> Date { Date(timeIntervalSince1970: n * 86_400) }

@Suite struct LessonPickerTests {
    func text(_ id: String, _ level: Level = .a2, season: Bool = false, known: Double = 0.5, read: Bool = false,
              begun: Double? = nil, lastRead: Double? = nil) -> LessonCandidate {
        LessonCandidate(id: id, level: level, isInSeason: season, known: known, isRead: read,
                        begunAt: begun.map(day), lastRead: lastRead.map(day))
    }

    func pick(_ candidates: [LessonCandidate]) -> NextLesson? { LessonPicker.pick(candidates, level: .a2) }

    @Test func theLastTextLeftUnfinishedComesFirst() {
        let texts = [text("good", known: 0.95), text("old", .b2, begun: 1), text("new", .a1, begun: 2)]
        #expect(pick(texts) == NextLesson(id: "new", kind: .resume))
    }

    @Test func aFinishedTextIsNotContinued() {
        #expect(pick([text("done", read: true, begun: 3), text("next")]) == NextLesson(id: "next", kind: .start))
    }

    @Test func aGoodFitInSeasonComesBeforeTheOthers() {
        #expect(pick([text("a", known: 0.95), text("b", season: true, known: 0.91)])?.id == "b")
        #expect(pick([text("a", known: 0.95), text("b", season: true, known: 0.6)])?.id == "a")
        #expect(pick([text("a", known: 0.92), text("b", known: 0.96)])?.id == "a", "ties go by the library's order")
    }

    @Test func withoutAGoodFitTheMostKnownWordsWin() {
        #expect(pick([text("a", known: 0.4), text("b", known: 0.7), text("c", known: 0.7)])?.id == "b")
    }

    @Test func otherLevelsComeNearestFirstAndUpBeforeDown() {
        #expect(LessonPicker.levels(from: .a2) == [.a2, .b1, .b2, .a1])
        #expect(LessonPicker.levels(from: .b2) == [.b2, .b1, .a2, .a1])
        #expect(pick([text("a1", .a1, known: 0.95), text("b2", .b2, known: 0.95), text("b1", .b1, known: 0.1)])?.id == "b1")
        #expect(pick([text("a1", .a1), text("read", read: true)])?.id == "a1")
    }

    @Test func onceAllAreReadTheLongestAgoComesBack() {
        let texts = [text("a", read: true, lastRead: 5), text("b", read: true, lastRead: 2), text("c", read: true, lastRead: 9)]
        #expect(pick(texts) == NextLesson(id: "b", kind: .readAgain))
        #expect(pick([]) == nil)
    }
}

@Suite struct ComprehensionReviewTests {
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .gmt
        return c
    }()

    func text(_ id: String = "t", finished: Double = 0.8, answered: [String: Double] = [:]) -> ReadText {
        ReadText(id: id, finishedAt: day(finished), questions: ["q1", "q2"], answered: answered.mapValues(day))
    }

    func due(_ texts: [ReadText], on now: Double) -> ComprehensionReview.Due? {
        ComprehensionReview.due(texts, now: day(now), calendar: calendar)
    }

    @Test func questionsComeBackFiveDaysAfterTheReading() {
        #expect(due([text()], on: 4.9) == nil)
        #expect(due([text()], on: 5)?.questions == ["q1", "q2"])
        #expect(due([text(answered: ["q1": 1, "q2": 1])], on: 6)?.since == day(5), "the first answers don't settle it")
    }

    @Test func aReturnIsSettledOnceEveryQuestionIsAnswered() {
        #expect(due([text(answered: ["q1": 5.5])], on: 6)?.questions == ["q2"])
        #expect(due([text(answered: ["q1": 5.5, "q2": 6])], on: 30) == nil)
        #expect(due([text(answered: ["q1": 5.5, "q2": 6])], on: 35)?.questions == ["q1", "q2"])
        #expect(due([text(answered: ["q1": 36, "q2": 36])], on: 900) == nil)
    }

    @Test func aMissedReturnIsAskedOnce() {
        let missed = text(answered: ["q1": 7])
        #expect(due([missed], on: 40)?.since == day(35))
        #expect(due([missed], on: 40)?.questions == ["q1", "q2"])
    }

    @Test func theTextDueTheLongestComesFirst() {
        #expect(due([text("late", finished: 3), text("early", finished: 1)], on: 20)?.textID == "early")
        // One waits for its second return since day 36, the other for its first since day 15.
        let second = text("second", finished: 1, answered: ["q1": 7, "q2": 7])
        #expect(due([second, text("first", finished: 10)], on: 40)?.textID == "first")
        #expect(due([ReadText(id: "none", finishedAt: day(0), questions: [], answered: [:])], on: 50) == nil)
    }
}

@Suite struct GrammarReviewTests {
    func drill(_ key: String, topic: String = "imperfetto", strand: Strand = .grammar, kind: String = "gap",
               keyed: Bool = true) -> Drill {
        Drill(id: "d", kind: kind, recipe: "r", topic: topic, sentence: "s", prompt: "", strand: strand.rawValue,
              core: true, key: keyed ? key : nil)
    }

    func record(_ key: String, _ outcome: Outcome, _ at: Double) -> DrillRecord {
        DrillRecord(textID: "t", drillKey: key, outcome: outcome, at: day(at))
    }

    func due(_ records: [DrillRecord], _ drills: [Drill]) -> GrammarReview.Due? {
        GrammarReview.due(records) { record in drills.first { $0.key == record.drillKey } }
    }

    @Test func theTopicMissedLastComesBack() {
        let drills = [drill("a"), drill("b", topic: "articles"), drill("c", strand: .verbs)]
        let found = due([record("a", .afterHint, 1), record("b", .shown, 2), record("c", .afterHint, 3)], drills)
        #expect(found?.topic == "imperfetto")
        #expect(found?.items.map(\.drill.key) == ["c", "a"])
    }

    @Test func theLatestOutcomeDecides() {
        #expect(due([record("a", .firstTry, 2), record("a", .shown, 1)], [drill("a")]) == nil)
        #expect(due([record("a", .firstTry, 1), record("a", .shown, 2)], [drill("a")])?.items.count == 1)
    }

    @Test func aDrillComesBackTheNextDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        func due(on now: Double) -> GrammarReview.Due? {
            GrammarReview.due([record("a", .shown, 1.2)], now: day(now), calendar: calendar) { _ in drill("a") }
        }
        #expect(due(on: 1.9) == nil)
        #expect(due(on: 2.1)?.items.count == 1)
    }

    @Test func atMostThree() {
        let keys = ["a", "b", "c", "d"]
        let found = due(keys.enumerated().map { record($1, .shown, Double($0)) }, keys.map { drill($0) })
        #expect(found?.items.map(\.drill.key) == ["d", "c", "b"])
    }

    @Test func onlyGrammarThatStillExistsComesBack() {
        let drills = [drill("words", strand: .words), drill("say", strand: .say), drill("play", kind: "roleplay"),
                      drill("new", kind: "hologram")]
        #expect(due(["words", "say", "play", "new", "gone"].map { record($0, .shown, 1) }, drills) == nil)
    }
}
