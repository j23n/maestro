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

@Suite struct NextReviewTests {
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .gmt
        return c
    }()

    func next(_ cards: [Double], waiting: Int = 0, practice: Int = 0) -> NextReview? {
        NextReview(cards: cards.map(day), waiting: waiting, newLimit: 5, practice: practice, now: day(10.5), calendar: calendar)
    }

    @Test func theNearestDayCounts() {
        #expect(next([12.1, 12.9, 13]) == next([12, 12.5]))
        #expect(next([12.1, 12.9, 13])?.day == day(12))
        #expect(next([12.1, 12.9, 13])?.count == ReviewCount(cards: 2, practice: 0))
        #expect(next([]) == nil)
    }

    @Test func practiceAndNewCardsComeBackTomorrow() {
        #expect(next([11.2, 14], waiting: 9, practice: 1)?.count == ReviewCount(cards: 6, practice: 1))
        #expect(next([14], practice: 2)?.count == ReviewCount(cards: 0, practice: 2))
        #expect(next([14], practice: 2)?.day == day(11))
        // A card in its learning steps comes back first.
        #expect(next([10.6], practice: 2)?.count == ReviewCount(cards: 1, practice: 0))
    }

    @Test func theCountIsSaidInWords() {
        #expect(ReviewCount(cards: 6, practice: 3).phrase == "6 cards and 3 from practice")
        #expect(ReviewCount(cards: 1, practice: 0).phrase == "1 card")
        #expect(ReviewCount(cards: 0, practice: 1).phrase == "1 from practice")
        #expect(ReviewCount(cards: 6, practice: 3).minutes == 3 && ReviewCount(cards: 6, practice: 3).total == 9)
    }
}
