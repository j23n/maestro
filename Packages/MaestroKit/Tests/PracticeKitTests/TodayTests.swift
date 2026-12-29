import Foundation
import Testing
import LanguageCore
import PackKit
@testable import PracticeKit

private func day(_ n: Double) -> Date { Date(timeIntervalSince1970: n * 86_400) }

@Suite struct LessonPickerTests {
    func text(_ id: String, _ level: Level = .a2, season: Bool = false, outOfSeason: Bool = false, known: Double = 0.5, read: Bool = false,
              begun: Double? = nil, lastRead: Double? = nil, unmetPrerequisites: [String] = []) -> LessonCandidate {
        LessonCandidate(id: id, level: level, isInSeason: season, isOutOfSeason: outOfSeason, known: known, isRead: read,
                        begunAt: begun.map(day), lastRead: lastRead.map(day), unmetPrerequisites: unmetPrerequisites)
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

    @Test func aTextOutOfSeasonWaitsForTheOthers() {
        let easter = text("easter", outOfSeason: true, known: 0.95)
        #expect(pick([easter, text("harder", .b2, known: 0.1)])?.id == "harder")
        #expect(pick([easter, text("read", read: true)]) == NextLesson(id: "easter", kind: .start), "unread comes before read again")
    }

    @Test func onceAllAreReadTheLongestAgoComesBack() {
        let texts = [text("a", read: true, lastRead: 5), text("b", read: true, lastRead: 2), text("c", read: true, lastRead: 9)]
        #expect(pick(texts) == NextLesson(id: "b", kind: .readAgain))
        #expect(pick([]) == nil)
    }

    // MARK: Prerequisite-aware picking

    @Test func readyTextComesBeforeBlockedText() {
        let ready = text("ready", known: 0.90)
        let blocked = text("blocked", known: 0.95, unmetPrerequisites: ["presente-indicativo"])
        #expect(pick([blocked, ready])?.id == "ready", "a text with met prerequisites wins even at lower Known %")
    }

    @Test func blockedTextPickedWhenNothingReadierExists() {
        let blocked = text("blocked", known: 0.95, unmetPrerequisites: ["presente-indicativo"])
        #expect(pick([blocked])?.id == "blocked", "a blocked text is still picked when it's the only option")
    }

    @Test func blockedTextAtSameLevelLosesToReadyTextAtNextLevel() {
        let blocked = text("blocked", .a2, known: 0.95, unmetPrerequisites: ["presente-indicativo"])
        let ready = text("ready", .b1, known: 0.92)
        #expect(pick([blocked, ready])?.id == "ready")
    }

    @Test func resumeIgnoresPrerequisites() {
        let blocked = text("blocked", known: 0.95, begun: 1, unmetPrerequisites: ["presente-indicativo"])
        let ready = text("ready", known: 0.92)
        #expect(pick([ready, blocked]) == NextLesson(id: "blocked", kind: .resume),
                "a text already begun resumes regardless of prerequisites")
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
